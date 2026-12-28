// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! Values whose destructor must not run in the garbage collector, and on
//! Windows must run on the thread that made them
//! (`gems/global_hotkey/docs/contributors/design.md`, "Dropping a manager").
//!
//! Ruby's garbage collector frees an unreachable object on whichever thread
//! sweeps it (Ruby v4.0.9 `gc.c`, `gc/default/default.c`), and magnus's
//! `free_immediately` drops the wrapped value right there. global-hotkey's
//! macOS and Windows managers clean up through system calls that a sweep
//! should not make, and Windows' also needs its own thread.
//!
//! On macOS the drop takes Carbon's process-wide lock (`carbon.rs`) and
//! calls `RemoveEventHandler` and `UnregisterEventHotKey`, which Apple marks
//! "Not thread safe" and names no thread for (`HIToolbox`'s
//! `CarbonEventsCore.h`, `CarbonEvents.h`). Another Ractor's call may hold
//! that lock for as long as Carbon takes, and a sweep that waited for it
//! would wait with the GVL held and stop every other thread in its Ractor
//! (`gvl.rs`); the native calls wait for the lock with the GVL released. So
//! [`Binding::Deferred`] moves the value to a graveyard whenever it is
//! dropped, and the next [`exhume`] on any thread, which the native calls
//! make inside that released region, drops it. Carbon's handler and hot keys
//! belong to the process, not to the thread that made them, so no thread
//! need be the one, whether it still runs or not. Until then the value's hot
//! keys stay registered, as they would in Rust until the value went out of
//! scope.
//!
//! Win32's `DestroyWindow` "cannot ... destroy a window created by a
//! different thread" (Microsoft's `DestroyWindow` documentation), and
//! dropped elsewhere the window and every hotkey on it would stay
//! registered for as long as its thread lives. [`Binding::Thread`] records
//! the thread that made the value. Dropped there, it drops the value; dropped
//! on any other, it moves the value to the graveyard, and the next
//! [`exhume`] on the owner thread drops it. A Windows window ends with its
//! thread, so a value whose owner has ended stays in the graveyard for good,
//! and a `ThreadId` is never reused (std `thread::ThreadId`), so nothing
//! calls into it.
//!
//! This follows Tokra's `ThreadBound` (Tokra `ext/tokra/src/thread_bound.rs`),
//! with a deferred drop where that one forgets.

use std::panic::{self, AssertUnwindSafe};
use std::sync::{Mutex, PoisonError};
use std::thread::{self, ThreadId};

/// Where a value may drop.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Binding {
    /// On any thread, at once.
    Free,
    /// On the thread that made it, and never once that thread has ended.
    Thread,
    /// At the next [`exhume`] on any thread, never in the dropper.
    Deferred,
}

/// A value dropped where it may not yet drop.
struct Buried {
    /// The only thread that may drop it, or none in particular.
    owner: Option<ThreadId>,
    value: Box<dyn Send>,
}

impl Buried {
    /// Whether `current` may drop it.
    fn due(&self, current: ThreadId) -> bool {
        self.owner.is_none_or(|owner| owner == current)
    }
}

/// Values waiting to drop.
static GRAVEYARD: Mutex<Vec<Buried>> = Mutex::new(Vec::new());

/// A value dropped where its [`Binding`] allows, or deferred.
pub struct Owned<T: Send + 'static> {
    owner: ThreadId,
    binding: Binding,
    value: Option<T>,
}

impl<T: Send + 'static> Owned<T> {
    /// Binds `value` as `binding` says, to the calling thread where that
    /// matters.
    pub fn new(value: T, binding: Binding) -> Self {
        Self {
            owner: thread::current().id(),
            binding,
            value: Some(value),
        }
    }

    /// The value, on any thread. Calls through it reach the platform from
    /// the calling thread, which global-hotkey's own error paths cover
    /// (`gems/global_hotkey/docs/contributors/design.md`, "The Windows manager and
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
        let defer = match self.binding {
            Binding::Free => false,
            Binding::Thread => thread::current().id() != self.owner,
            Binding::Deferred => true,
        };
        if defer {
            GRAVEYARD
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .push(Buried {
                    owner: (self.binding == Binding::Thread).then_some(self.owner),
                    value: Box::new(value),
                });
        } else {
            let _ = panic::catch_unwind(AssertUnwindSafe(|| drop(value)));
        }
    }
}

/// Drops every value in the graveyard that is due on the calling thread:
///
/// the deferred ones, and those of a thread-bound owner that is the caller.
/// The graveyard's lock decides which are due, so no two threads drop one
/// value; each drop runs outside it, under `catch_unwind`.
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
    use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

    /// Keeps the tests that use the graveyard from running at once, since
    /// it is the process's, and one test's `exhume()` would take another's
    /// deferred value.
    fn graveyard_turn() -> MutexGuard<'static, ()> {
        static TURN: Mutex<()> = Mutex::new(());
        TURN.lock().unwrap_or_else(PoisonError::into_inner)
    }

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
        let _turn = graveyard_turn();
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
    fn a_deferred_value_waits_for_the_next_exhume_even_on_its_owner_thread() {
        let _turn = graveyard_turn();
        let (value, drops) = probe();
        drop(Owned::new(value, Binding::Deferred));
        assert_eq!(drops.load(Ordering::SeqCst), 0, "dropped in the dropper");
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn a_deferred_value_is_dropped_by_an_exhume_on_any_thread_while_its_owner_lives() {
        let _turn = graveyard_turn();
        let (value, drops) = probe();
        let (made_tx, made_rx) = std::sync::mpsc::channel();
        let (done_tx, done_rx) = std::sync::mpsc::channel::<()>();
        let lives = std::thread::spawn(move || {
            made_tx
                .send(Owned::new(value, Binding::Deferred))
                .expect("sent");
            done_rx.recv().expect("told to end");
        });
        drop(made_rx.recv().expect("made"));
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1, "dropped by a stranger");
        done_tx.send(()).expect("sent");
        lives.join().expect("the owner ran");
    }

    #[test]
    fn a_deferred_value_whose_owner_ended_drops_at_the_next_exhume() {
        let _turn = graveyard_turn();
        let (owned, drops) = made_on_an_ended_thread(Binding::Deferred);
        drop(owned);
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }

    #[test]
    fn a_thread_bound_value_whose_owner_lives_is_not_dropped_by_another_thread() {
        let _turn = graveyard_turn();
        let (value, drops) = probe();
        let (made_tx, made_rx) = std::sync::mpsc::channel();
        let (done_tx, done_rx) = std::sync::mpsc::channel::<()>();
        let lives = std::thread::spawn(move || {
            made_tx
                .send(Owned::new(value, Binding::Thread))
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
        let _turn = graveyard_turn();
        let (owned, drops) = made_on_an_ended_thread(Binding::Thread);
        drop(owned);
        exhume();
        assert_eq!(drops.load(Ordering::SeqCst), 0);
    }

    #[test]
    fn a_free_value_drops_on_any_thread() {
        let (value, drops) = probe();
        let owned = Owned::new(value, Binding::Free);
        std::thread::spawn(move || drop(owned))
            .join()
            .expect("the other thread ran");
        assert_eq!(drops.load(Ordering::SeqCst), 1);
    }
}
