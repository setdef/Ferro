// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Values whose destructor must run on the thread that made them
//! (`doc/contributors/design/gems/global_hotkey.md`, "Dropping a manager on the
//! thread that made it").
//!
//! Ruby's garbage collector frees an unreachable object on whichever thread
//! sweeps it (Ruby v4.0.9 `gc.c`, `gc/default/default.c`), and magnus's
//! `free_immediately` drops the wrapped value right there. global-hotkey's
//! macOS and Windows managers clean up through thread-affine system calls:
//! Carbon's `RemoveEventHandler` and `UnregisterEventHotKey`, which the
//! crate expects on the main thread (`src/lib.rs:15-18`), and Win32's
//! `DestroyWindow`, which "cannot ... destroy a window created by a
//! different thread" (Microsoft's `DestroyWindow` documentation). Dropped
//! elsewhere, the Windows window and every hotkey on it would stay
//! registered for as long as its thread lives.
//!
//! [`Owned`] records the thread that made its value. Dropped on that
//! thread, it drops the value; dropped on any other, it moves the value to
//! a graveyard instead, and the next native call on the owner thread
//! ([`exhume`]) drops it there. Until then the value's hotkeys stay
//! registered, as they would in Rust until the value went out of scope.
//!
//! What happens once the owner thread has ended depends on the [`Binding`].
//! A Windows window ends with its thread, so [`Binding::Thread`] leaves the
//! value in the graveyard for good, and a `ThreadId` is never reused (std
//! `thread::ThreadId`), so nothing calls into it. Carbon's handler and hot
//! keys belong to the process, not the thread, so a macOS value outlives its
//! owner and would keep the handler installed, which refuses every later
//! manager. [`Binding::ThreadOrEnded`] therefore has the next [`exhume`] on
//! any thread drop it. Apple marks `RemoveEventHandler` and
//! `UnregisterEventHotKey` "Not thread safe" and names no thread they must
//! run on (`HIToolbox`'s `CarbonEventsCore.h`, `CarbonEvents.h`), and the
//! callers hold one process-wide lock (`carbon.rs`). A thread's end is
//! known from a thread-local that flags it when the thread's storage is
//! destroyed. This follows Tokra's `ThreadBound` (Tokra
//! `ext/tokra/src/thread_bound.rs`), with a deferred drop where that one
//! forgets.

use std::panic::{self, AssertUnwindSafe};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, PoisonError};
use std::thread::{self, ThreadId};

/// Where a value may drop.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Binding {
    /// On any thread.
    Free,
    /// On the thread that made it, and never once that thread has ended.
    Thread,
    /// On the thread that made it, or on any thread once that has ended.
    ThreadOrEnded,
}

/// Flags its thread as ended when the thread's storage is destroyed.
struct Ended(Arc<AtomicBool>);

impl Drop for Ended {
    fn drop(&mut self) {
        self.0.store(true, Ordering::SeqCst);
    }
}

thread_local! {
    static ENDED: Ended = Ended(Arc::new(AtomicBool::new(false)));
}

/// A value dropped off its owner thread.
struct Buried {
    owner: ThreadId,
    owner_ended: Option<Arc<AtomicBool>>,
    value: Box<dyn Send>,
}

impl Buried {
    /// Whether `current` may drop it: the owner, or anyone once the owner
    /// has ended where the value allows that.
    fn due(&self, current: ThreadId) -> bool {
        self.owner == current
            || self
                .owner_ended
                .as_ref()
                .is_some_and(|ended| ended.load(Ordering::SeqCst))
    }
}

/// Values dropped off their owner thread, waiting.
static GRAVEYARD: Mutex<Vec<Buried>> = Mutex::new(Vec::new());

/// A value dropped on its owner thread, or deferred to it.
pub struct Owned<T: Send + 'static> {
    owner: ThreadId,
    binding: Binding,
    owner_ended: Option<Arc<AtomicBool>>,
    value: Option<T>,
}

impl<T: Send + 'static> Owned<T> {
    /// Binds `value` to the calling thread as `binding` says; a free value
    /// drops wherever it is dropped.
    pub fn new(value: T, binding: Binding) -> Self {
        let owner_ended =
            (binding == Binding::ThreadOrEnded).then(|| ENDED.with(|ended| Arc::clone(&ended.0)));
        Self {
            owner: thread::current().id(),
            binding,
            owner_ended,
            value: Some(value),
        }
    }

    /// The value, on any thread. Calls through it reach the platform from
    /// the calling thread, which global-hotkey's own error paths cover
    /// (`doc/contributors/design/gems/global_hotkey.md`, "The Windows manager and
    /// Send").
    pub const fn get(&self) -> Option<&T> {
        self.value.as_ref()
    }
}

impl<T: Send + 'static> Drop for Owned<T> {
    fn drop(&mut self) {
        let Some(value) = self.value.take() else {
            return;
        };
        if self.binding != Binding::Free && thread::current().id() != self.owner {
            GRAVEYARD
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .push(Buried {
                    owner: self.owner,
                    owner_ended: self.owner_ended.take(),
                    value: Box::new(value),
                });
        } else {
            let _ = panic::catch_unwind(AssertUnwindSafe(|| drop(value)));
        }
    }
}

/// Drops every value that was dropped off its owner thread and is due on the
/// calling thread: its owner's, or any whose owner has ended where the
/// [`Binding`] allows that. The graveyard's lock decides which are due, so
/// no two threads drop one value; each drop runs outside it, under
/// `catch_unwind`.
pub fn exhume() {
    let current = thread::current().id();
    let mut graveyard = GRAVEYARD.lock().unwrap_or_else(PoisonError::into_inner);
    let (due, rest): (Vec<_>, Vec<_>) = graveyard.drain(..).partition(|buried| buried.due(current));
    *graveyard = rest;
    drop(graveyard);
    for buried in due {
        let value = buried.value;
        let _ = panic::catch_unwind(AssertUnwindSafe(|| drop(value)));
    }
}

#[cfg(test)]
mod tests {
    use super::{exhume, Binding, Owned};
    use std::sync::atomic::{AtomicUsize, Ordering};
    use std::sync::Arc;

    /// Counts its drops.
    struct Probe(Arc<AtomicUsize>);

    impl Drop for Probe {
        fn drop(&mut self) {
            self.0.fetch_add(1, Ordering::SeqCst);
        }
    }

    fn probe() -> (Probe, Arc<AtomicUsize>) {
        let drops = Arc::new(AtomicUsize::new(0));
        (Probe(Arc::clone(&drops)), drops)
    }

    #[test]
    fn on_its_owner_thread_a_value_drops_at_once() {
        let (value, drops) = probe();
        drop(Owned::new(value, Binding::Thread));
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn off_its_owner_thread_a_value_waits_for_the_owner() {
        let (value, drops) = probe();
        let owned = Owned::new(value, Binding::Thread);
        std::thread::spawn(move || {
            drop(owned);
            exhume();
        })
        .join()
        .expect("the other thread ran");
        assert_eq!(drops.load(Ordering::SeqCst), 0, "dropped off its owner");
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1, "the owner dropped it");
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }

    /// Makes an `Owned` of `binding` on a thread that then ends.
    fn made_on_an_ended_thread(binding: Binding) -> (Owned<Probe>, Arc<AtomicUsize>) {
        let (value, drops) = probe();
        let owned = std::thread::spawn(move || Owned::new(value, binding))
            .join()
            .expect("the owner thread ran");
        (owned, drops)
    }

    #[test]
    fn a_value_whose_owner_ended_drops_at_the_next_exhume_on_any_thread() {
        let (owned, drops) = made_on_an_ended_thread(Binding::ThreadOrEnded);
        drop(owned);
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn a_value_whose_owner_lives_is_not_dropped_by_another_thread() {
        let (value, drops) = probe();
        let (made_tx, made_rx) = std::sync::mpsc::channel();
        let (done_tx, done_rx) = std::sync::mpsc::channel::<()>();
        let lives = std::thread::spawn(move || {
            made_tx
                .send(Owned::new(value, Binding::ThreadOrEnded))
                .expect("sent");
            done_rx.recv().expect("told to end");
            exhume();
        });
        let owned = made_rx.recv().expect("made");
        drop(owned);
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 0, "dropped off a live owner");
        done_tx.send(()).expect("sent");
        lives.join().expect("the owner ran");
        assert_eq!(drops.load(Ordering::SeqCst), 1, "the owner dropped it");
    }

    #[test]
    fn a_thread_bound_value_whose_owner_ended_is_never_dropped() {
        let (owned, drops) = made_on_an_ended_thread(Binding::Thread);
        drop(owned);
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 0);
    }

    #[test]
    fn an_unbound_value_drops_on_any_thread() {
        let (value, drops) = probe();
        let owned = Owned::new(value, Binding::Free);
        std::thread::spawn(move || drop(owned))
            .join()
            .expect("the other thread ran");
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }
}
