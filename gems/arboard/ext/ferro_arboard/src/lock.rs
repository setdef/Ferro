// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The clipboard's lock: a mutex whose wait Ruby can cut short
//! (`docs/contributors/design/gems/arboard.md`, "The clipboard's lock").
//!
//! arboard's methods take `&mut self`, and any Ruby thread, or any Ractor
//! given a frozen clipboard, may call them, so one call at a time holds
//! the clipboard. On Linux a call can hold it for long: a write that waits
//! serves the clipboard until another program takes it. A thread waiting
//! its turn waits with Ruby's global VM lock released, and Ruby asks for it
//! back when the thread is interrupted (`Thread#raise`, `Thread#kill`, a
//! signal, process exit). `std::sync::Mutex::lock` cannot be cut short, so
//! the turn is a flag under a mutex and a condition variable, and a
//! [`Waiter`] is woken either when the flag clears or when Ruby's
//! unblocking function asks. Contended waiters wake together and are not
//! served in FIFO order, as with std's `Mutex`.
//!
//! The turn belongs to a [`Gate`]. A lock has a gate of its own, so calls on
//! two clipboards run at once, unless it is given one to share. On macOS and
//! Windows every clipboard's lock shares the one gate of the process, so one
//! call at a time reaches the system's clipboard, whichever clipboard it
//! comes through (`docs/contributors/design/gems/arboard.md`, "The system's
//! lock").
//!
//! A lock lives in an `Arc`, so a turn can outlive the caller that took it:
//! a write that waits runs on a thread of its own, which holds the turn as
//! a [`Held`] until arboard returns, after the Ruby call may have ended
//! (`wait_thread.rs`).

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};

use crate::gvl::Unblock;

/// Whose turn it is: a flag under a mutex, and the condition variable that
/// wakes the callers waiting for it to clear.
///
/// `busy` marks a turn in progress. Neither it nor a lock's `value` is held
/// while a caller waits for anything else, and a panic is caught before it
/// could poison them (`capture` in `lib.rs`); a poisoned one is still used.
pub struct Gate {
    busy: Mutex<bool>,
    freed: Condvar,
}

/// A value one caller at a time may use.
///
/// `value` is locked only by the caller whose turn it is, so it is never
/// contended. A turn is taken from `shared` when the lock has one, and from
/// `own` otherwise.
pub struct Lock<T> {
    value: Mutex<T>,
    own: Gate,
    shared: Option<&'static Gate>,
}

/// One caller's turn with the value, ended when dropped.
pub struct Guard<'a, T> {
    // Fields drop in order: the value's lock is released before the turn
    // ends, so the next caller finds it free.
    value: MutexGuard<'a, T>,
    _turn: Turn<'a>,
}

/// Ends a turn: clears the flag and wakes every waiter.
struct Turn<'a> {
    gate: &'a Gate,
}

/// A turn that owns its lock, so whatever holds it can keep it after the
/// caller that took it has returned. It ends when dropped. Only Linux has
/// a write that waits, which holds one.
#[cfg(any(
    test,
    all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    )
))]
pub struct Held<T> {
    lock: Arc<Lock<T>>,
}

/// One caller waiting for its turn, which Ruby's unblocking function can
/// wake ([`Unblock`]).
pub struct Waiter<'a, T> {
    lock: &'a Arc<Lock<T>>,
    unblocked: AtomicBool,
}

fn recover<G>(result: Result<G, PoisonError<G>>) -> G {
    result.unwrap_or_else(PoisonError::into_inner)
}

impl Gate {
    pub const fn new() -> Self {
        Self {
            busy: Mutex::new(false),
            freed: Condvar::new(),
        }
    }

    /// Ends the turn in progress: clears the flag and wakes every waiter.
    fn end_turn(&self) {
        *recover(self.busy.lock()) = false;
        self.freed.notify_all();
    }
}

impl Default for Gate {
    fn default() -> Self {
        Self::new()
    }
}

impl<T> Lock<T> {
    /// A lock for `value`. With `shared`, its turns come from that gate, as
    /// every lock given the same gate takes them: one caller at a time among
    /// them all. Without it, the lock's turns are its own.
    pub const fn new(value: T, shared: Option<&'static Gate>) -> Self {
        Self {
            value: Mutex::new(value),
            own: Gate::new(),
            shared,
        }
    }

    /// The gate this lock's turns come from.
    fn gate(&self) -> &Gate {
        self.shared.unwrap_or(&self.own)
    }

    /// A turn, if no other caller has one. Every call into arboard waits for
    /// its turn with the GVL released, through a [`Waiter`], so only the
    /// tests take one this way, to hold the lock or to look at it.
    #[cfg(test)]
    pub fn try_lock(&self) -> Option<Guard<'_, T>> {
        let mut busy = recover(self.gate().busy.lock());
        if *busy {
            return None;
        }
        *busy = true;
        drop(busy);
        Some(self.turn())
    }

    /// A waiter for a turn, to pass to [`crate::gvl::without_gvl`].
    pub const fn waiter(self: &Arc<Self>) -> Waiter<'_, T> {
        Waiter {
            lock: self,
            unblocked: AtomicBool::new(false),
        }
    }

    /// The guard for a turn this caller has just marked busy.
    fn turn(&self) -> Guard<'_, T> {
        let turn = Turn { gate: self.gate() };
        Guard {
            value: recover(self.value.lock()),
            _turn: turn,
        }
    }
}

impl<T> std::ops::Deref for Guard<'_, T> {
    type Target = T;

    fn deref(&self) -> &T {
        &self.value
    }
}

impl<T> std::ops::DerefMut for Guard<'_, T> {
    fn deref_mut(&mut self) -> &mut T {
        &mut self.value
    }
}

impl Drop for Turn<'_> {
    fn drop(&mut self) {
        self.gate.end_turn();
    }
}

#[cfg(any(
    test,
    all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    )
))]
impl<T> Held<T> {
    /// Runs `operation` on the value, which this turn alone may use.
    pub fn with<R>(&self, operation: impl FnOnce(&mut T) -> R) -> R {
        let mut value = recover(self.lock.value.lock());
        operation(&mut value)
    }
}

#[cfg(any(
    test,
    all(
        unix,
        not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
    )
))]
impl<T> Drop for Held<T> {
    fn drop(&mut self) {
        self.lock.gate().end_turn();
    }
}

impl<T> Waiter<'_, T> {
    /// Waits for a turn. Returns `None`, without one, once the unblocking
    /// function has run since the last time this returned `None`: Ruby
    /// then handles the interrupt and, unless it raises, waits again. An
    /// interrupt wins over a free lock, so an interrupted call does not
    /// start its work, as the (a) case of `thread.c:1685-1699` at Ruby
    /// v4.0.9 describes: an interrupt before the work cancels it.
    pub fn lock(&self) -> Option<Guard<'_, T>> {
        self.take_turn().then(|| self.lock.turn())
    }

    /// Waits for a turn, as [`Waiter::lock`] does, and returns it as one
    /// that owns the lock, to hand to another thread.
    #[cfg(any(
        test,
        all(
            unix,
            not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
        )
    ))]
    pub fn hold(&self) -> Option<Held<T>> {
        self.take_turn().then(|| Held {
            lock: Arc::clone(self.lock),
        })
    }

    /// Whether the unblocking function has run since this last answered
    /// `true`, or [`Waiter::lock`] or [`Waiter::hold`] last gave up: a
    /// caller that waits for something else after its turn asks this,
    /// under the mutex of what it waits for, which the unblocking function
    /// of the call takes after it sets the flag (`wait_thread.rs`).
    pub fn interrupted(&self) -> bool {
        self.unblocked.swap(false, Ordering::Relaxed)
    }

    /// Waits until the flag is clear and sets it, or until the unblocking
    /// function runs. Returns whether this caller took the turn.
    fn take_turn(&self) -> bool {
        let gate = self.lock.gate();
        let mut busy = recover(gate.busy.lock());
        loop {
            if self.interrupted() {
                return false;
            }
            if !*busy {
                *busy = true;
                return true;
            }
            busy = recover(gate.freed.wait(busy));
        }
    }
}

impl<T: Send> Unblock for Waiter<'_, T> {
    /// Wakes the waiter. It sets the flag under the turn's mutex, so the
    /// waiter either sees it before it waits or is waiting and wakes.
    /// Every waiter wakes; the others find the flag unchanged and wait on.
    fn unblock(&self) {
        let gate = self.lock.gate();
        let _busy = recover(gate.busy.lock());
        self.unblocked.store(true, Ordering::Relaxed);
        gate.freed.notify_all();
    }
}

#[cfg(test)]
mod tests {
    use super::{Gate, Lock};
    use crate::gvl::Unblock;
    use std::sync::{mpsc, Arc};
    use std::thread;
    use std::time::Duration;

    #[test]
    fn a_free_lock_gives_a_turn_and_a_busy_one_does_not() {
        let lock = Lock::new(5, None);
        let mut turn = lock.try_lock().expect("free");
        *turn += 1;
        assert!(lock.try_lock().is_none());
        drop(turn);
        assert_eq!(lock.try_lock().map(|turn| *turn), Some(6));
    }

    #[test]
    fn a_waiter_takes_its_turn_when_the_holder_ends_its_own() {
        let lock = Arc::new(Lock::new(Vec::new(), None));
        let mut holding = lock.try_lock().expect("free");
        let (waiting, waits) = mpsc::channel();
        thread::scope(|scope| {
            let waiter = scope.spawn(|| {
                let waiter = lock.waiter();
                waiting.send(()).expect("the test listens");
                let mut turn = waiter.lock().expect("not unblocked");
                turn.push("waiter");
            });
            waits.recv().expect("the waiter starts");
            holding.push("holder");
            drop(holding);
            waiter.join().expect("no panic");
        });
        assert_eq!(*lock.try_lock().expect("free"), ["holder", "waiter"]);
    }

    #[test]
    fn unblocking_ends_a_wait_without_a_turn() {
        let lock = Arc::new(Lock::new(5, None));
        let holding = lock.try_lock().expect("free");
        let waiter = lock.waiter();
        let (waiting, waits) = mpsc::channel();
        let (ended, ends) = mpsc::channel();
        thread::scope(|scope| {
            scope.spawn(|| {
                waiting.send(()).expect("the test listens");
                ended
                    .send(waiter.lock().is_none())
                    .expect("the test listens");
            });
            waits.recv().expect("the waiter starts");
            waiter.unblock();
            // The timeout only turns a lost wake into a failure rather than
            // a hang: no run passes by it.
            let outcome = ends.recv_timeout(Duration::from_secs(30));
            let kept = lock.try_lock().is_none();
            // Frees a waiter whose wake was lost, so the scope can end.
            drop(holding);
            assert_eq!(outcome, Ok(true), "the unblock woke the waiter");
            assert!(kept, "the holder keeps its turn");
        });
        assert!(lock.try_lock().is_some());
    }

    #[test]
    fn an_unblock_wins_over_a_free_lock_once() {
        let lock = Arc::new(Lock::new(5, None));
        let waiter = lock.waiter();
        waiter.unblock();
        assert!(waiter.lock().is_none());
        assert_eq!(waiter.lock().map(|turn| *turn), Some(5));
    }

    #[test]
    fn an_unblock_ends_a_wait_for_a_held_turn_too() {
        let lock = Arc::new(Lock::new(5, None));
        let waiter = lock.waiter();
        waiter.unblock();
        assert!(waiter.hold().is_none());
        assert!(!waiter.interrupted(), "giving up cleared the flag");
        waiter.unblock();
        assert!(waiter.interrupted());
        assert!(!waiter.interrupted(), "asking cleared the flag");
    }

    /// A held turn owns its lock, so it keeps the turn on another thread,
    /// after the waiter and every other handle the caller had are gone,
    /// and it ends the turn when it drops there.
    #[test]
    fn a_held_turn_keeps_the_lock_on_another_thread_until_it_drops() {
        let lock = Arc::new(Lock::new(vec!["caller"], None));
        let held = lock.waiter().hold().expect("free");
        let (go, goes) = mpsc::channel::<()>();
        let (ended, ends) = mpsc::channel();
        let holder = thread::spawn(move || {
            goes.recv().expect("the test says when");
            held.with(|value| value.push("holder"));
            drop(held);
            ended.send(()).expect("the test listens");
        });
        assert!(lock.try_lock().is_none(), "the holder has the turn");
        go.send(()).expect("the holder listens");
        ends.recv().expect("the holder finishes");
        holder.join().expect("no panic");
        assert_eq!(
            *lock.try_lock().expect("the turn ended"),
            ["caller", "holder"]
        );
    }

    #[test]
    fn a_poisoned_lock_is_recovered() {
        let lock = Arc::new(Lock::new(5, None));
        let _ = std::panic::catch_unwind(|| {
            let _turn = lock.try_lock().expect("free");
            panic!("poison it");
        });
        assert_eq!(lock.try_lock().map(|turn| *turn), Some(5));
        assert_eq!(lock.waiter().lock().map(|turn| *turn), Some(5));
    }

    #[test]
    fn locks_sharing_a_gate_take_turns_among_them_all() {
        static GATE: Gate = Gate::new();
        let first = Lock::new(1, Some(&GATE));
        let second = Arc::new(Lock::new(2, Some(&GATE)));
        let apart = Lock::new(3, None);
        let holding = first.try_lock().expect("free");
        assert!(second.try_lock().is_none(), "the gate is taken");
        assert!(apart.try_lock().is_some(), "a lock of its own is free");
        let waiter = second.waiter();
        let (waiting, waits) = mpsc::channel();
        thread::scope(|scope| {
            let waiting_for_turn = scope.spawn(|| {
                waiting.send(()).expect("the test listens");
                waiter.lock().map(|turn| *turn)
            });
            waits.recv().expect("the waiter starts");
            drop(holding);
            assert_eq!(waiting_for_turn.join().expect("no panic"), Some(2));
        });
        assert!(first.try_lock().is_some(), "the turn ended with the guard");
    }
}
