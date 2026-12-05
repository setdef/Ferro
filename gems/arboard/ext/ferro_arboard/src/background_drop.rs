// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Drops a value on a thread of its own, and waits at exit for every such
//! drop to end (`gems/arboard/docs/contributors/design.md`, "A clipboard's
//! lifetime").
//!
//! Ruby frees a clipboard during a GC sweep, holding the GVL, and a free
//! function cannot release it. On X11, dropping the last clipboard of a
//! process offers its contents to a clipboard manager and waits up to
//! 100 ms for it (arboard `src/platform/linux/x11.rs:770-797`), then joins
//! the thread that serves the selections (`x11.rs:1105-1135`). Run in the
//! free function, that would stop every Ruby thread for as long. So the
//! Linux clipboard drops on a thread of its own, which takes the whole
//! clipboard, contents and all, so they stay served until the manager has
//! them, as arboard's drop keeps them.
//!
//! A process that exits while such a drop runs would end it, and the
//! contents would not reach the manager, which a drop in the free function
//! always gave them the chance to at exit. So Ruby's VM, as it is
//! destroyed, after it has freed every object, waits for each drop still
//! running (`DROPS.finish`, which `lib.rs` registers with
//! `ruby_vm_at_exit`).

use std::sync::{Condvar, Mutex, OnceLock, PoisonError};

/// A count of the drops running in the background.
pub struct Drops {
    pending: Mutex<usize>,
    finished: Condvar,
}

/// The drops of this process.
pub static DROPS: Drops = Drops::new();

/// The process that loaded the extension, which `loaded` records.
static PROCESS: OnceLock<u32> = OnceLock::new();

/// A value that drops on a thread of its own.
pub struct BackgroundDrop<T: Send + 'static> {
    value: Option<T>,
    drops: &'static Drops,
}

/// Counts a drop as running while it lives.
struct Running(&'static Drops);

impl Drops {
    const fn new() -> Self {
        Self {
            pending: Mutex::new(0),
            finished: Condvar::new(),
        }
    }

    /// Drops `value` on a new thread. If no thread can start, `value`
    /// drops here, as it would have without one.
    fn drop_in_background<T: Send + 'static>(&'static self, value: T) {
        *self.pending.lock().unwrap_or_else(PoisonError::into_inner) += 1;
        let running = Running(self);
        // On an error, `spawn` drops the closure, and with it `value` and
        // the count, on this thread.
        let _ = std::thread::Builder::new()
            .name("ferro-arboard drop".to_owned())
            .spawn(move || {
                drop(value);
                drop(running);
            });
    }

    /// Waits until every drop counted here has ended.
    pub fn finish(&self) {
        let mut pending = self.pending.lock().unwrap_or_else(PoisonError::into_inner);
        while *pending > 0 {
            pending = self
                .finished
                .wait(pending)
                .unwrap_or_else(PoisonError::into_inner);
        }
        drop(pending);
    }
}

impl Drop for Running {
    fn drop(&mut self) {
        *self
            .0
            .pending
            .lock()
            .unwrap_or_else(PoisonError::into_inner) -= 1;
        self.0.finished.notify_all();
    }
}

/// Records this process as the one that loaded the extension.
pub fn loaded() {
    let _ = PROCESS.set(std::process::id());
}

/// Whether this process loaded the extension. A child that `fork` made
/// inherits the parent's count, but none of its threads, so it has no
/// drop to wait for.
pub fn in_loading_process() -> bool {
    PROCESS.get() == Some(&std::process::id())
}

impl<T: Send + 'static> BackgroundDrop<T> {
    pub const fn new(value: T) -> Self {
        Self::counted_in(&DROPS, value)
    }

    const fn counted_in(drops: &'static Drops, value: T) -> Self {
        Self {
            value: Some(value),
            drops,
        }
    }
}

impl<T: Send + 'static> std::ops::Deref for BackgroundDrop<T> {
    type Target = T;

    fn deref(&self) -> &T {
        // `value` is `None` only once `drop` has run, and nothing reads it
        // after that.
        self.value.as_ref().unwrap_or_else(|| unreachable!())
    }
}

impl<T: Send + 'static> std::ops::DerefMut for BackgroundDrop<T> {
    fn deref_mut(&mut self) -> &mut T {
        self.value.as_mut().unwrap_or_else(|| unreachable!())
    }
}

impl<T: Send + 'static> Drop for BackgroundDrop<T> {
    fn drop(&mut self) {
        if let Some(value) = self.value.take() {
            self.drops.drop_in_background(value);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{in_loading_process, loaded, BackgroundDrop, Drops};
    use std::sync::mpsc;
    use std::thread::{self, ThreadId};
    use std::time::Duration;

    /// Reports the thread it drops on, after a pause.
    struct Slow(mpsc::Sender<ThreadId>, Duration);

    impl Drop for Slow {
        fn drop(&mut self) {
            thread::sleep(self.1);
            let _ = self.0.send(thread::current().id());
        }
    }

    #[test]
    fn the_value_drops_on_another_thread() {
        static COUNTED: Drops = Drops::new();
        let (dropped, drops_on) = mpsc::channel();
        drop(BackgroundDrop::counted_in(
            &COUNTED,
            Slow(dropped, Duration::ZERO),
        ));
        let on = drops_on
            .recv_timeout(Duration::from_secs(30))
            .expect("the value dropped");
        assert_ne!(on, thread::current().id());
    }

    #[test]
    fn the_value_is_reachable_until_it_drops() {
        static COUNTED: Drops = Drops::new();
        let mut value = BackgroundDrop::counted_in(&COUNTED, vec![1]);
        value.push(2);
        assert_eq!(*value, [1, 2]);
    }

    #[test]
    fn finish_waits_for_every_drop_still_running() {
        static COUNTED: Drops = Drops::new();
        let (dropped, drops_on) = mpsc::channel();
        drop(BackgroundDrop::counted_in(
            &COUNTED,
            Slow(dropped.clone(), Duration::from_millis(200)),
        ));
        drop(BackgroundDrop::counted_in(
            &COUNTED,
            Slow(dropped, Duration::from_millis(100)),
        ));
        COUNTED.finish();
        assert_eq!(drops_on.try_iter().count(), 2);
    }

    #[test]
    fn finish_returns_at_once_with_nothing_running() {
        static COUNTED: Drops = Drops::new();
        COUNTED.finish();
    }

    #[test]
    fn the_loading_process_is_this_one() {
        loaded();
        assert!(in_loading_process());
    }
}
