// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Linux `NotificationHandle`, and the calls that show a notification and
//! make one.

use std::future::Future;
use std::pin::pin;
use std::sync::{Arc, Mutex, PoisonError};

use ferro_notify_rust_core::lock::{Lock, ReadGuard, Retired};
use ferro_notify_rust_core::response::action_of;
use ferro_notify_rust_core::slot::Slot;
use magnus::{Error, Ruby};
use notify_rust::{CloseReason, NotificationResponse};

use super::{blocking, owner, BORROWED};
use crate::notification::Holds;
use crate::{descriptors, error, finish, gvl};

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on Linux
/// (`src/xdg/mod.rs:67-73`).
///
/// It takes the turns Rust's borrow checker hands out, at run time, as a
/// reader-writer lock does (`lock.rs`). A
/// wait, `close`, their async forms, `id`, and the field readers take a shared
/// turn, as notify-rust's `&self` methods borrow the handle, so
/// `wait_for_action_async` and `close_async` run together, as notify-rust's own
/// `close_async` example does (`src/xdg/mod.rs:155-178`). A setter or `update`
/// takes the exclusive turn, as `&mut self` does, and waits for the shared ones
/// to end, with the GVL released, as Ruby's `Mutex` makes a second thread wait;
/// while `update` runs, every other call waits for it. `Thread#raise`,
/// `Thread#kill`, and Ctrl-C end such a wait. A thread that asks for the
/// exclusive turn while its own wait holds a shared one (from a signal trap
/// that runs during the wait) would wait for itself forever, so it raises
/// `ThreadError` instead, as Ruby's `Mutex#lock` does.
///
/// notify-rust's `wait_for_action`, `wait_for_response`, `on_close`, and
/// `close` take `self` (`src/xdg/mod.rs:101`, `:134`, `:214`, `:269`), and
/// Rust drops the handle at the end of its scope, so each of those, and
/// the end of `show`'s block, uses the handle up (`spent`): every later
/// call raises `IOError` (`docs/contributors/design/translation.md`).
/// `wait_for_action_async` and `close_async` borrow it (`:183`, `:229`),
/// so they do not. A call already under way on another thread when the
/// handle is used up finishes.
///
/// A consuming call frees notify-rust's handle, and the D-Bus connection
/// it keeps (a socket, and the reader task zbus runs for it,
/// `src/xdg/zbus_rs.rs:61`; zbus 6.5.0 `src/connection/mod.rs:86-88`,
/// `:1757-1760`), when it returns, as
/// Rust drops a moved handle at the end of the call, and the end of
/// `show`'s block frees it there: each retires the lock (`lock.rs`). A
/// borrowing call already under way on another thread keeps it until that
/// call ends, as no Rust borrow outlives a move, and a setter or `update`
/// waiting for its turn raises `IOError`. The drop runs where the last
/// turn ends, with the GVL held when that is a Ruby method's end. It never
/// waits: zbus's `ConnectionInner` drop only notifies its listeners
/// (`src/connection/mod.rs:134-141`), dropping the reader task's handle
/// cancels the task (`src/runtime/task.rs:12-13`), and the socket closes
/// without blocking. zruntime's helper thread, which runs the shared
/// runtime the connection's tasks are on, stops once nothing is left to
/// run (zruntime 0.2.4 `src/lib.rs:762-766`).
///
/// The type is this library's, so that a process has one type record for it,
/// and every Ferro gem's extension uses the handles another makes
/// (`docs/contributors/adr/010.md`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle(Arc<Held>);

/// What a [`Handle`] holds.
///
/// Another gem may keep a handle's Ruby object nowhere that Ruby's collector
/// looks, and Ruby collects while the GVL is released, so each call keeps this
/// until it returns.
struct Held {
    lock: Lock<notify_rust::NotificationHandle>,
    spent: Mutex<Slot<()>>,
}

impl Held {
    fn slot(&self) -> std::sync::MutexGuard<'_, Slot<()>> {
        self.spent.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Raises `IOError` once a consuming call has used the handle up.
    fn live(&self, ruby: &Ruby) -> Result<(), Error> {
        let spent = self.slot().get_mut().err();
        spent.map_or(Ok(()), |by| Err(error::consumed(ruby, by)))
    }

    /// Uses the handle up for the consuming call `by`, or raises `IOError`
    /// if one already did.
    fn consume(&self, ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let taken = self.slot().take(by);
        taken.map_err(|earlier| error::consumed(ruby, earlier))
    }

    /// A shared turn, for a call that borrows the handle: at once if no
    /// setter or `update` has the handle, else waited for with the GVL
    /// released. Raises `IOError` for a handle used up.
    fn shared(&self, ruby: &Ruby) -> Result<ReadGuard<'_, notify_rust::NotificationHandle>, Error> {
        self.live(ruby)?;
        self.turn(ruby)
    }

    /// A shared turn, for a consuming call that has already used the
    /// handle up, or a borrowing one that checked it is live. Raises
    /// `IOError` once a consuming call has retired the lock.
    fn turn(&self, ruby: &Ruby) -> Result<ReadGuard<'_, notify_rust::NotificationHandle>, Error> {
        let owner = owner(ruby)?;
        if let Some(turn) = self.lock.try_read(owner) {
            return turn.map_err(|Retired(by)| error::consumed(ruby, by));
        }
        let waiter = self.lock.waiter(owner);
        let turn = gvl::wait_until(ruby, &waiter, || waiter.read(), |turn| turn)?;
        finish(ruby, turn)?.map_err(|Retired(by)| error::consumed(ruby, by))
    }

    /// The shared turn of the consuming call `by`: uses the handle up, as
    /// Rust moves it into the call, takes a turn, and retires the lock, so
    /// notify-rust's handle drops when the turn ends, as Rust drops it when
    /// the call returns. An interrupted wait for the turn retires it too.
    fn consuming_turn(
        &self,
        ruby: &Ruby,
        by: &'static str,
    ) -> Result<ReadGuard<'_, notify_rust::NotificationHandle>, Error> {
        self.consume(ruby, by)?;
        let turn = self.turn(ruby);
        self.lock.retire(by);
        turn
    }

    /// Waits for the exclusive turn with the GVL released and runs
    /// `operation` in it, there, or raises `ThreadError` when this thread
    /// holds a shared turn. The first try for the turn is `try_write`'s,
    /// when `operation` is short enough to run with the GVL held.
    fn exclusive<R>(
        &self,
        ruby: &Ruby,
        short: bool,
        operation: impl FnOnce(&mut notify_rust::NotificationHandle) -> R,
    ) -> Result<R, Error> {
        self.live(ruby)?;
        if short {
            if let Some(turn) = self.lock.try_write() {
                let mut turn = turn.map_err(|Retired(by)| error::consumed(ruby, by))?;
                return Ok(operation(&mut turn));
            }
        }
        let owner = owner(ruby)?;
        if self.lock.holds(owner) {
            return Err(Error::new(ruby.exception_thread_error(), BORROWED));
        }
        let waiter = self.lock.waiter(owner);
        let outcome = gvl::wait_until(
            ruby,
            &waiter,
            || waiter.write(),
            |turn| turn.map(|mut turn| operation(&mut turn)),
        )?;
        finish(ruby, outcome)?.map_err(|Retired(by)| error::consumed(ruby, by))
    }

    /// Waits for the server's answer through `wait_for_action_async`
    /// (`src/xdg/mod.rs:146-195`), and returns the response it passed the
    /// closure, if any: the wait also ends when the connection does. An
    /// interrupt that raises just as the response arrives discards it
    /// (`gvl.rs`). `by` names the consuming wait that uses the handle up,
    /// or is `None` for `wait_for_action_async`, which borrows it.
    fn response(
        &self,
        ruby: &Ruby,
        by: Option<&'static str>,
    ) -> Result<Option<NotificationResponse>, Error> {
        let handle = by.map_or_else(|| self.shared(ruby), |by| self.consuming_turn(ruby, by))?;
        let mut seen = None;
        let outcome = {
            let future = pin!(
                handle.wait_for_action_async(|response: &NotificationResponse| {
                    seen = Some(response.clone());
                })
            );
            gvl::wait(ruby, future)?
        };
        finish(ruby, outcome)?;
        Ok(seen)
    }

    /// Polls `close_async` on `handle`, which a shared turn holds, until
    /// the server has the call, ignoring its error as `close` does.
    fn closed(ruby: &Ruby, handle: &notify_rust::NotificationHandle) -> Result<(), Error> {
        let outcome = gvl::wait(ruby, pin!(handle.close_async()))?;
        finish(ruby, outcome)
    }
}

impl Handle {
    fn new(handle: notify_rust::NotificationHandle) -> Self {
        Self(Arc::new(Held {
            lock: Lock::new(handle),
            spent: Mutex::new(Slot::Live(())),
        }))
    }

    /// Polls the future `make` builds, which shows a notification, and holds
    /// its handle. A show that failed because the process had no descriptor
    /// left to open its connection builds and polls the future once more after
    /// a garbage collection (`descriptors.rs`): the failure comes before the
    /// notification reaches the server, so the server shows it once.
    fn shown<F>(ruby: &Ruby, mut make: impl FnMut() -> F) -> Result<Self, Error>
    where
        F: Future<Output = notify_rust::error::Result<notify_rust::NotificationHandle>> + Send,
    {
        let mut retried = false;
        loop {
            match finish(ruby, gvl::wait(ruby, pin!(make()))?)? {
                Ok(handle) => return Ok(Self::new(handle)),
                Err(failure) => {
                    if !descriptors::run_again(ruby, &failure, &mut retried) {
                        return Err(error::notify_error(ruby, &failure));
                    }
                }
            }
        }
    }

    /// Shows `notification` through `show_async` (`src/notification.rs:547-554`),
    /// which notify-rust's `show` blocks on, and answers its handle.
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which ends the wait for the server's answer.
    pub fn show(ruby: &Ruby, notification: &notify_rust::Notification) -> Result<Self, Error> {
        Self::shown(ruby, || notification.show_async())
    }

    /// Shows `notification` as `show_async` does (`src/notification.rs:547-554`),
    /// the future that [`Handle::show`] polls here.
    ///
    /// # Errors
    ///
    /// As [`Handle::show`].
    pub fn show_async(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
    ) -> Result<Self, Error> {
        Self::show(ruby, notification)
    }

    /// Shows `notification` as the deprecated `show_debug` does
    /// (`src/notification.rs:588-601`): notify-rust prints it with `println!`
    /// and sends it with its blocking `show`, which nothing can cancel, so it
    /// runs with the GVL released. A try after a garbage collection
    /// (`descriptors.rs`) is `show` alone, since the print has happened.
    ///
    /// # Errors
    ///
    /// As [`Handle::show`], but an interrupt takes effect once the server
    /// answers.
    pub fn show_debug(
        ruby: &Ruby,
        mut notification: notify_rust::Notification,
    ) -> Result<Self, Error> {
        let mut printed = false;
        #[allow(deprecated)]
        let handle = blocking(ruby, || {
            if std::mem::replace(&mut printed, true) {
                notification.show()
            } else {
                notification.show_debug()
            }
        })?;
        Ok(Self::new(handle))
    }

    /// Shows `notification` as `show_async_at_bus` does
    /// (`src/notification.rs:556-565`).
    ///
    /// # Errors
    ///
    /// As [`Handle::show`].
    pub fn show_async_at_bus(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
        sub_bus: &str,
    ) -> Result<Self, Error> {
        Self::shown(ruby, || notification.show_async_at_bus(sub_bus))
    }

    /// Waits for the person, and answers the string `wait_for_action` passes
    /// its closure, or `None` when it calls none. It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn wait_for_action(&self, ruby: &Ruby) -> Result<Option<String>, Error> {
        Ok(Arc::clone(&self.0)
            .response(ruby, Some("NotificationHandle#wait_for_action"))?
            .as_ref()
            .and_then(action_of))
    }

    /// Waits for the person, and answers what they did, or `None` when the
    /// wait ended otherwise. It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn wait_for_response(&self, ruby: &Ruby) -> Result<Option<NotificationResponse>, Error> {
        Arc::clone(&self.0).response(ruby, Some("NotificationHandle#wait_for_response"))
    }

    /// Waits as `wait_for_action_async` does, through a borrow of the handle
    /// (`src/xdg/mod.rs:183`), which stays usable.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn wait_for_action_async(
        &self,
        ruby: &Ruby,
    ) -> Result<Option<NotificationResponse>, Error> {
        Arc::clone(&self.0).response(ruby, None)
    }

    /// Waits for the notification to close, and answers the reason `on_close`
    /// passes its handler, or `None` when the wait ended otherwise
    /// (`src/xdg/mod.rs:269-288`). It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn on_close(&self, ruby: &Ruby) -> Result<Option<CloseReason>, Error> {
        let response = Arc::clone(&self.0).response(ruby, Some("NotificationHandle#on_close"))?;
        Ok(match response {
            Some(NotificationResponse::Closed(reason)) => Some(reason),
            _ => None,
        })
    }

    /// Closes the notification as `close` does (`src/xdg/mod.rs:214-221`),
    /// which uses the handle up and blocks on `close_async`.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn close(&self, ruby: &Ruby) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        let handle = held.consuming_turn(ruby, "NotificationHandle#close")?;
        Held::closed(ruby, &handle)
    }

    /// Closes the notification as `close_async` does (`src/xdg/mod.rs:223-238`),
    /// which borrows the handle.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn close_async(&self, ruby: &Ruby) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        let handle = held.shared(ruby)?;
        Held::closed(ruby, &handle)
    }

    /// Ends the handle's scope, which `by` names, where Rust drops a handle no
    /// consuming call has moved away: uses it up and retires the lock, so
    /// notify-rust's handle drops now, or when a borrowing call on another
    /// thread ends.
    ///
    /// # Errors
    ///
    /// None on Linux.
    pub fn release(&self, _ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let released = self.0.slot().release(by);
        if released.is_some() {
            self.0.lock.retire(by);
        }
        Ok(())
    }

    /// notify-rust's derived `Debug` (`src/xdg/mod.rs:70`), which shows the zbus
    /// connection the handle keeps.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let held = Arc::clone(&self.0);
        let text = format!("{:?}", *held.shared(ruby)?);
        Ok(text)
    }

    /// Sends the changed notification again: `update` (`src/xdg/mod.rs:290-317`),
    /// which notify-rust runs only through `block_on`, so nothing can cancel it
    /// once it starts; the wait for its turn can be. Its turn is taken and
    /// given back with the GVL released, so no Ruby code runs while it holds
    /// the handle.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own wait or close holds it, the exception for notify-rust's
    /// error or panic, and the one an interrupt raised.
    pub fn update(&self, ruby: &Ruby) -> Result<(), Error> {
        Arc::clone(&self.0)
            .exclusive(ruby, false, notify_rust::NotificationHandle::update)?
            .map_err(|failure| error::notify_error(ruby, &failure))
    }

    /// The server's number for the notification: `id` (`src/xdg/mod.rs:319-327`).
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn id(&self, ruby: &Ruby) -> Result<u32, Error> {
        let held = Arc::clone(&self.0);
        let id = held.shared(ruby)?.id();
        Ok(id)
    }
}

impl Holds for Handle {
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        Arc::clone(&self.0).exclusive(ruby, true, |handle| operation(handle))
    }

    fn with_released<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        Arc::clone(&self.0).exclusive(ruby, false, |handle| operation(handle))
    }

    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        let held = Arc::clone(&self.0);
        let outcome = operation(&*held.shared(ruby)?);
        Ok(outcome)
    }
}
