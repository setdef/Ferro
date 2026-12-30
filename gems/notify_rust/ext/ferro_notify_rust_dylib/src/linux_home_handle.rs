// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Linux `NotificationHandle` of a build with `d` or `d_vendored`, whose
//! notify-rust handle lives on a thread of its own (`linux_home.rs`), and the calls that show a notification and make one.
//!
//! The Ruby object keeps the handle's notification, which Ruby's setters
//! change, under the same reader-writer lock the default build keeps the
//! handle under (`lock.rs`), so the turns are the same: a wait, a close,
//! `id`, `debug`, and the field readers take a shared turn, and a setter
//! or `update` the exclusive one. A setter changes the notification here
//! and then sends the change to the handle's thread, as Rust's `DerefMut`
//! changes the handle's own notification, so `update` and `debug` see it.
//!
//! notify-rust's handle answers through zbus or dbus-rs, as the
//! `DBUSRS` variable chose when it was shown (`src/xdg/mod.rs:410-475`),
//! and through dbus-rs alone in a build without `z`, which has no zbus and
//! no async API (`src/xdg/mod.rs:437-440`, `src/notification.rs:547-565`).
//! A zbus handle's waits and closes run as futures on its thread, which an
//! interrupt drops, as in the default build. A dbus-rs handle's run as
//! notify-rust's blocking calls, which nothing outside dbus-rs can end: an
//! interrupt ends the Ruby wait, and dbus-rs's wait ends on that thread
//! when the notification closes. Its async methods panic
//! (`src/xdg/mod.rs:182-195`, `:228-238`), so the gem refuses them first.

use std::pin::Pin;
use std::rc::Rc;
use std::sync::{Arc, Mutex, PoisonError};

#[cfg(feature = "z")]
use ferro_notify_rust_core::linux_home::Shared;
use ferro_notify_rust_core::linux_home::{Failure, Home, Made};
use ferro_notify_rust_core::lock::{Lock, ReadGuard, Retired};
use ferro_notify_rust_core::response::action_of;
#[cfg(feature = "z")]
use ferro_notify_rust_core::response::DBUS_ASYNC;
use ferro_notify_rust_core::slot::Slot;
use ferro_notify_rust_core::Panic;
use futures_channel::oneshot;
use magnus::{Error, Ruby};
use notify_rust::{CloseReason, NotificationResponse};

use super::{owner, BORROWED};
use crate::notification::Holds;
use crate::{descriptors, error, finish, gvl};

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on Linux, with `d`
/// built (`src/xdg/mod.rs:67-73`).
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
    lock: Lock<notify_rust::Notification>,
    spent: Mutex<Slot<()>>,
    home: Home,
    dbus: bool,
}

/// Waits for `answer` with the GVL released, which an interrupt ends by
/// dropping it. A thread that dropped its sender answers `None`.
fn answered<T: Send>(ruby: &Ruby, mut answer: oneshot::Receiver<T>) -> Result<Option<T>, Error> {
    let answer = gvl::wait(ruby, Pin::new(&mut answer))?;
    Ok(finish(ruby, answer)?.ok())
}

/// The `IOError` of a handle whose thread no longer holds it, which only
/// a consuming call makes so; `by` names it.
fn gone(ruby: &Ruby) -> Error {
    error::consumed(ruby, "a call that took the handle")
}

impl Held {
    fn slot(&self) -> std::sync::MutexGuard<'_, Slot<()>> {
        self.spent.lock().unwrap_or_else(PoisonError::into_inner)
    }

    fn live(&self, ruby: &Ruby) -> Result<(), Error> {
        let spent = self.slot().get_mut().err();
        spent.map_or(Ok(()), |by| Err(error::consumed(ruby, by)))
    }

    fn consume(&self, ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let taken = self.slot().take(by);
        taken.map_err(|earlier| error::consumed(ruby, earlier))
    }

    fn shared(&self, ruby: &Ruby) -> Result<ReadGuard<'_, notify_rust::Notification>, Error> {
        self.live(ruby)?;
        self.turn(ruby)
    }

    fn turn(&self, ruby: &Ruby) -> Result<ReadGuard<'_, notify_rust::Notification>, Error> {
        let owner = owner(ruby)?;
        if let Some(turn) = self.lock.try_read(owner) {
            return turn.map_err(|Retired(by)| error::consumed(ruby, by));
        }
        let waiter = self.lock.waiter(owner);
        let turn = gvl::wait_until(ruby, &waiter, || waiter.read(), |turn| turn)?;
        finish(ruby, turn)?.map_err(|Retired(by)| error::consumed(ruby, by))
    }

    fn consuming_turn(
        &self,
        ruby: &Ruby,
        by: &'static str,
    ) -> Result<ReadGuard<'_, notify_rust::Notification>, Error> {
        self.consume(ruby, by)?;
        let turn = self.turn(ruby);
        self.lock.retire(by);
        turn
    }

    /// Runs `operation` in the exclusive turn, with the GVL held when the
    /// turn is free and `short` says it may, else with it released, then
    /// sends the changed
    /// notification to the handle's thread, as Rust's `DerefMut` changes
    /// the handle's own.
    fn exclusive<R>(
        &self,
        ruby: &Ruby,
        short: bool,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.live(ruby)?;
        let free = if short { self.lock.try_write() } else { None };
        let (value, copy) = match free {
            Some(turn) => {
                let mut turn = turn.map_err(|Retired(by)| error::consumed(ruby, by))?;
                let value = operation(&mut turn);
                (value, turn.clone())
            }
            None => self.exclusive_waited(ruby, operation)?,
        };
        let synced = self.home.alone(move |slot| {
            if let Some(handle) = slot.as_mut().and_then(Rc::get_mut) {
                **handle = copy;
            }
        });
        answered(ruby, synced)?;
        Ok(value)
    }

    /// The exclusive turn waited for with the GVL released, running
    /// `operation` in it, or `ThreadError` when this thread holds a shared
    /// turn, which it would wait for forever.
    fn exclusive_waited<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<(R, notify_rust::Notification), Error> {
        let owner = owner(ruby)?;
        if self.lock.holds(owner) {
            return Err(Error::new(ruby.exception_thread_error(), BORROWED));
        }
        let waiter = self.lock.waiter(owner);
        let outcome = gvl::wait_until(
            ruby,
            &waiter,
            || waiter.write(),
            |turn| {
                turn.map(|mut turn| {
                    let value = operation(&mut turn);
                    (value, turn.clone())
                })
            },
        )?;
        finish(ruby, outcome)?.map_err(|Retired(by)| error::consumed(ruby, by))
    }

    /// The response a wait passed its closure, through notify-rust's
    /// `wait_for_action_async` on a zbus handle, as a future the
    /// handle's thread runs, or through its blocking `wait_for_response`
    /// on a dbus-rs one, which takes the handle (`src/xdg/mod.rs:130-195`).
    /// `by` names the consuming wait, or is `None` for
    /// `wait_for_action_async`, which borrows it and which dbus-rs refuses.
    fn response(
        &self,
        ruby: &Ruby,
        by: Option<&'static str>,
    ) -> Result<Option<NotificationResponse>, Error> {
        #[cfg(feature = "z")]
        if by.is_none() && self.dbus {
            return Err(Error::new(ruby.exception_not_imp_error(), DBUS_ASYNC));
        }
        let _turn = by.map_or_else(|| self.shared(ruby), |by| self.consuming_turn(ruby, by))?;
        #[cfg(feature = "z")]
        let seen = if self.dbus {
            self.dbus_seen(ruby)?
        } else {
            self.zbus_seen(ruby)?
        };
        #[cfg(not(feature = "z"))]
        let seen = self.dbus_seen(ruby)?;
        if by.is_some() && !self.dbus {
            // A consuming wait takes the handle, so Rust drops it, and its
            // connection, when the call returns.
            drop(self.home.alone(|slot| drop(slot.take())));
        }
        Ok(seen)
    }

    /// The response notify-rust's blocking `wait_for_response` passed its
    /// closure on a dbus-rs handle, which takes the handle.
    fn dbus_seen(&self, ruby: &Ruby) -> Result<Option<NotificationResponse>, Error> {
        let (reply, answer) = oneshot::channel();
        drop(self.home.alone(move |slot| {
            let seen = slot
                .take()
                .and_then(|shared| Rc::try_unwrap(shared).ok())
                .and_then(|handle| {
                    let mut seen = None;
                    let _ = handle.wait_for_response(|response: &NotificationResponse| {
                        seen = Some(response.clone());
                    });
                    seen
                });
            let _ = reply.send(seen);
        }));
        Ok(answered(ruby, answer)?.flatten())
    }

    /// The response notify-rust's `wait_for_action_async` passed its
    /// closure on a zbus handle, as a future the handle's thread runs,
    /// which borrows the handle.
    #[cfg(feature = "z")]
    fn zbus_seen(&self, ruby: &Ruby) -> Result<Option<NotificationResponse>, Error> {
        let answer = self.home.task(|handle: Shared| async move {
            let mut seen = None;
            handle
                .wait_for_action_async(|response: &NotificationResponse| {
                    seen = Some(response.clone());
                })
                .await;
            seen
        });
        Ok(answered(ruby, answer)?.flatten().flatten())
    }

    /// Closes the notification on the handle's thread: notify-rust's
    /// blocking `close` on a dbus-rs handle, which takes it, or its
    /// `close_async` future on a zbus one, which borrows it.
    fn closed(&self, ruby: &Ruby) -> Result<(), Error> {
        #[cfg(feature = "z")]
        if !self.dbus {
            let answer = self
                .home
                .task(|handle: Shared| async move { handle.close_async().await });
            answered(ruby, answer)?;
            return Ok(());
        }
        let answer = self.home.alone(|slot| {
            if let Some(handle) = slot.take().and_then(|shared| Rc::try_unwrap(shared).ok()) {
                handle.close();
            }
        });
        answered(ruby, answer)?;
        Ok(())
    }
}

impl Handle {
    /// Shows `notification`, and answers its handle
    /// (`src/notification.rs:539-545`): notify-rust's `show` through dbus-rs
    /// while `DBUSRS` is set, as notify-rust chooses
    /// (`src/xdg/mod.rs:410-418`), and otherwise the `show_async` future
    /// that `show` blocks on, polled on the handle's thread, as the default
    /// build polls it: zbus's `block_on` would run it as a task of zbus's
    /// runtime, inside which the image hint's lazy `SPEC_VERSION` blocks
    /// again and panics (`src/lib.rs:237-244`).
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which ends the wait for the server's answer.
    #[cfg(feature = "z")]
    pub fn show(ruby: &Ruby, notification: &notify_rust::Notification) -> Result<Self, Error> {
        shown(
            ruby,
            notification.clone(),
            |copy| match notify_rust::dbus_stack() {
                Some(notify_rust::DbusStack::Dbus) => copy.show(),
                _ => futures_lite::future::block_on(copy.show_async()),
            },
        )
    }

    /// Shows `notification`, and answers its handle
    /// (`src/notification.rs:539-545`), in a build without `z`: notify-rust's
    /// `show`, which always goes through dbus-rs there
    /// (`src/xdg/mod.rs:437-440`).
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which ends the wait for the server's answer.
    #[cfg(not(feature = "z"))]
    pub fn show(ruby: &Ruby, notification: &notify_rust::Notification) -> Result<Self, Error> {
        shown(ruby, notification.clone(), |copy| copy.show())
    }

    /// Shows `notification` as `show_async` does (`src/notification.rs:547-554`),
    /// which zbus sends.
    ///
    /// # Errors
    ///
    /// As [`Handle::show`].
    #[cfg(feature = "z")]
    pub fn show_async(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
    ) -> Result<Self, Error> {
        shown(ruby, notification.clone(), |copy| {
            futures_lite::future::block_on(copy.show_async())
        })
    }

    /// Shows `notification` as the deprecated `show_debug` does
    /// (`src/notification.rs:588-601`), which prints it first.
    ///
    /// # Errors
    ///
    /// As [`Handle::show`].
    pub fn show_debug(ruby: &Ruby, notification: notify_rust::Notification) -> Result<Self, Error> {
        #[allow(deprecated)]
        shown_then(
            ruby,
            notification,
            |mut copy| copy.show_debug(),
            |copy| copy.show(),
        )
    }

    /// Shows `notification` as `show_async_at_bus` does
    /// (`src/notification.rs:556-565`).
    ///
    /// # Errors
    ///
    /// As [`Handle::show`].
    #[cfg(feature = "z")]
    pub fn show_async_at_bus(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
        sub_bus: &str,
    ) -> Result<Self, Error> {
        let sub_bus = sub_bus.to_owned();
        shown(ruby, notification.clone(), move |copy| {
            futures_lite::future::block_on(copy.show_async_at_bus(&sub_bus))
        })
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
    /// `NotImplementedError` for a dbus-rs handle, whose async methods panic,
    /// `IOError` for one already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    #[cfg(feature = "z")]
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

    /// Closes the notification: `close` (`src/xdg/mod.rs:214-221`), which takes
    /// the handle: notify-rust's blocking close on a dbus-rs handle, its
    /// `close_async` on a zbus one.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn close(&self, ruby: &Ruby) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        let _turn = held.consuming_turn(ruby, "NotificationHandle#close")?;
        held.closed(ruby)?;
        // `close` takes the handle, so Rust drops it, and its connection,
        // when the call returns. A dbus-rs close has taken it already.
        drop(held.home.alone(|slot| drop(slot.take())));
        Ok(())
    }

    /// Closes the notification as `close_async` does (`src/xdg/mod.rs:223-238`),
    /// which borrows the handle.
    ///
    /// # Errors
    ///
    /// `NotImplementedError` for a dbus-rs handle, whose async methods panic,
    /// `IOError` for one already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    #[cfg(feature = "z")]
    pub fn close_async(&self, ruby: &Ruby) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        if held.dbus {
            return Err(Error::new(ruby.exception_not_imp_error(), DBUS_ASYNC));
        }
        let _turn = held.shared(ruby)?;
        held.closed(ruby)
    }

    /// Ends the handle's scope, which `by` names, where Rust drops a handle no
    /// consuming call has moved away.
    ///
    /// # Errors
    ///
    /// None on Linux.
    pub fn release(&self, _ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let released = self.0.slot().release(by);
        if released.is_some() {
            self.0.lock.retire(by);
            drop(self.0.home.alone(|slot| drop(slot.take())));
        }
        Ok(())
    }

    /// notify-rust's derived `Debug` (`src/xdg/mod.rs:70`), which shows the
    /// connection the handle keeps.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let held = Arc::clone(&self.0);
        let _turn = held.shared(ruby)?;
        answered(ruby, held.home.call(|handle| format!("{handle:?}")))?
            .flatten()
            .ok_or_else(|| gone(ruby))
    }

    /// Sends the changed notification again: `update` (`src/xdg/mod.rs:290-317`),
    /// on the handle's thread.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own wait or close holds it, the exception for notify-rust's
    /// error or panic, and the one an interrupt raised.
    pub fn update(&self, ruby: &Ruby) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        held.exclusive(ruby, false, |_| ())?;
        let answer = held.home.alone(|slot| {
            slot.as_mut()
                .and_then(Rc::get_mut)
                .map(notify_rust::NotificationHandle::update)
        });
        answered(ruby, answer)?
            .flatten()
            .ok_or_else(|| gone(ruby))?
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
        let _turn = held.shared(ruby)?;
        answered(ruby, held.home.call(notify_rust::NotificationHandle::id))?
            .flatten()
            .ok_or_else(|| gone(ruby))
    }
}

impl Holds for Handle {
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        Arc::clone(&self.0).exclusive(ruby, true, operation)
    }

    fn with_released<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        Arc::clone(&self.0).exclusive(ruby, false, operation)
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

/// What a show call does on the handle's thread, given a copy of the
/// notification.
type Make = Box<
    dyn FnOnce(
            notify_rust::Notification,
        ) -> notify_rust::error::Result<notify_rust::NotificationHandle>
        + Send,
>;

/// How a show call makes the handle, on the handle's thread, with the same
/// `make` for every try.
fn shown(
    ruby: &Ruby,
    copy: notify_rust::Notification,
    make: impl Fn(notify_rust::Notification) -> notify_rust::error::Result<notify_rust::NotificationHandle>
        + Clone
        + Send
        + 'static,
) -> Result<Handle, Error> {
    shown_then(ruby, copy, make.clone(), make)
}

/// How a show call makes the handle, on the handle's thread: `first` for
/// the first try, and `again` for the one a failure to open the connection
/// with no descriptor left earns, after a garbage collection
/// (`descriptors.rs`). That failure comes before the notification reaches
/// the server, so the server shows it once.
fn shown_then(
    ruby: &Ruby,
    mirror: notify_rust::Notification,
    first: impl FnOnce(
            notify_rust::Notification,
        ) -> notify_rust::error::Result<notify_rust::NotificationHandle>
        + Send
        + 'static,
    again: impl FnOnce(
            notify_rust::Notification,
        ) -> notify_rust::error::Result<notify_rust::NotificationHandle>
        + Send
        + 'static,
) -> Result<Handle, Error> {
    let mut make: Make = Box::new(first);
    let mut again: Option<Make> = Some(Box::new(again));
    loop {
        let attempt = mirror.clone();
        let answer = Home::show(move || make(attempt))
            .map_err(|failure| error::base(ruby, failure.to_string()))?;
        let failure = match answered(ruby, answer)? {
            Some(Ok(Made { home, dbus })) => {
                return Ok(Handle(Arc::new(Held {
                    lock: Lock::new(mirror),
                    spent: Mutex::new(Slot::Live(())),
                    home,
                    dbus,
                })))
            }
            Some(Err(Failure::Notify(failure))) => failure,
            Some(Err(Failure::Panicked(panic))) => return Err(error::panicked(ruby, &panic)),
            None => {
                return Err(error::panicked(
                    ruby,
                    &Panic("the handle's thread ended".to_owned()),
                ))
            }
        };
        let mut retried = false;
        match again.take() {
            Some(next) if descriptors::run_again(ruby, &failure, &mut retried) => make = next,
            _ => return Err(error::notify_error(ruby, &failure)),
        }
    }
}
