// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Linux `NotificationHandle` of a build with `d` or `d_vendored`, whose
//! notify-rust handle lives on a thread of its own (`home.rs`;
//! `docs/contributors/design/gems/notify_rust.md`, "The Linux handle with
//! dbus-rs"), and the calls that show a notification and make one.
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

use std::future::Future;
use std::pin::Pin;
use std::sync::{Mutex, PoisonError};
use std::task::Poll;

use futures_channel::oneshot;
use magnus::rb_sys::{AsRawValue, FromRawValue};
#[cfg(feature = "z")]
use magnus::RString;
use magnus::{
    method, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, Symbol, TypedData, Value,
};
use notify_rust::NotificationResponse;

#[cfg(feature = "z")]
use super::home::Shared;
use super::home::{Failure, Home, Made};
use crate::lock::{Lock, Owner, ReadGuard, Retired};
use crate::notification::Holds;
use crate::slot::Slot;
use crate::{descriptors, error, gvl, panic_of, values, Panic};

/// What notify-rust's async methods panic with on a dbus-rs handle
/// (`src/xdg/mod.rs:190`, `:233`), as Rust's `unimplemented!` words it,
/// which the gem raises as `NotImplementedError` instead.
#[cfg(feature = "z")]
pub const DBUS_ASYNC: &str =
    "not implemented: async methods are not supported with the `dbus` backend";

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the response-to-string mapping of
//   notify-rust 4.19.0 src/xdg/mod.rs:119-124

/// The string `wait_for_action` passes its closure for `response`, or
/// `None` for a reply, which XDG never sends (`src/xdg/mod.rs:119-124`).
fn action_of(response: &NotificationResponse) -> Option<String> {
    match response {
        NotificationResponse::Default => Some("default".to_owned()),
        NotificationResponse::Action(action) => Some(action.clone()),
        NotificationResponse::Reply(_) => None,
        NotificationResponse::Closed(_) => Some("__closed".to_owned()),
    }
}

// SPDX-SnippetEnd

/// What a setter or `update` raises on the thread whose own wait or close
/// holds the handle.
const BORROWED: &str =
    "already borrowed: this thread's own wait or close is using this NotificationHandle";

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on Linux, with `d`
/// built (`src/xdg/mod.rs:67-73`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle {
    lock: Lock<notify_rust::Notification>,
    spent: Mutex<Slot<()>>,
    home: Home,
    dbus: bool,
}

/// The current Ruby thread, as the lock records who holds a turn.
fn owner(ruby: &Ruby) -> Result<Owner, Error> {
    let thread = ruby.thread_current();
    // SAFETY: `rb_obj_id` (`gc.c:2233-2240` at Ruby v4.0.9) takes any
    // object's `VALUE` and returns an Integer `VALUE`; `thread` is a live
    // Thread, and this runs with the GVL held. Unlike `funcall("__id__")`,
    // no Ruby method that code could redefine is dispatched.
    #[allow(unsafe_code)]
    let id = unsafe { Value::from_raw(rb_sys::rb_obj_id(thread.as_raw())) };
    Owner::try_convert(id)
}

/// Waits for `answer` with the GVL released, which an interrupt ends by
/// dropping it. A thread that dropped its sender answers `None`.
fn answered<T>(ruby: &Ruby, mut answer: oneshot::Receiver<T>) -> Result<Option<T>, Error> {
    gvl::wait(ruby, |context| match Pin::new(&mut answer).poll(context) {
        Poll::Ready(value) => Poll::Ready(value.ok()),
        Poll::Pending => Poll::Pending,
    })?
    .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}

/// The `IOError` of a handle whose thread no longer holds it, which only
/// a consuming call makes so; `by` names it.
fn gone(ruby: &Ruby) -> Error {
    error::consumed(ruby, "a call that took the handle")
}

impl Handle {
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
        gvl::wait_until(ruby, &waiter, || waiter.read(), |turn| turn)?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
            .map_err(|Retired(by)| error::consumed(ruby, by))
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
            if let Some(handle) = slot.as_mut().and_then(std::rc::Rc::get_mut) {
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
        gvl::wait_until(
            ruby,
            &waiter,
            || waiter.write(),
            |turn| {
                turn.map(|mut turn| {
                    let value = operation(&mut turn);
                    (value, turn.clone())
                })
            },
        )?
        .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
        .map_err(|Retired(by)| error::consumed(ruby, by))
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
                .and_then(|shared| std::rc::Rc::try_unwrap(shared).ok())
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

    fn wait_for_action(ruby: &Ruby, rb_self: &Self) -> Result<Option<String>, Error> {
        Ok(rb_self
            .response(ruby, Some("NotificationHandle#wait_for_action"))?
            .as_ref()
            .and_then(action_of))
    }

    fn wait_for_response(ruby: &Ruby, rb_self: &Self) -> Result<Option<RArray>, Error> {
        Ok(rb_self
            .response(ruby, Some("NotificationHandle#wait_for_response"))?
            .map(|response| values::response_to_ruby(ruby, &response)))
    }

    #[cfg(feature = "z")]
    fn wait_for_action_async(ruby: &Ruby, rb_self: &Self) -> Result<Option<RArray>, Error> {
        Ok(rb_self
            .response(ruby, None)?
            .map(|response| values::response_to_ruby(ruby, &response)))
    }

    fn on_close(ruby: &Ruby, rb_self: &Self) -> Result<Option<Value>, Error> {
        Ok(
            match rb_self.response(ruby, Some("NotificationHandle#on_close"))? {
                Some(NotificationResponse::Closed(reason)) => {
                    Some(values::close_reason_to_ruby(ruby, reason))
                }
                _ => None,
            },
        )
    }

    /// `#native_close`: `close` (`src/xdg/mod.rs:214-221`), which takes the
    /// handle: notify-rust's blocking close on a dbus-rs handle, its
    /// `close_async` on a zbus one.
    fn close(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        let _turn = rb_self.consuming_turn(ruby, "NotificationHandle#close")?;
        rb_self.closed(ruby)?;
        // `close` takes the handle, so Rust drops it, and its connection,
        // when the call returns. A dbus-rs close has taken it already.
        drop(rb_self.home.alone(|slot| drop(slot.take())));
        Ok(())
    }

    /// `#native_close_async`: `close_async` (`src/xdg/mod.rs:223-238`),
    /// which borrows the handle, and which dbus-rs refuses.
    #[cfg(feature = "z")]
    fn close_async(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        if rb_self.dbus {
            return Err(Error::new(ruby.exception_not_imp_error(), DBUS_ASYNC));
        }
        let _turn = rb_self.shared(ruby)?;
        rb_self.closed(ruby)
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
            if let Some(handle) = slot
                .take()
                .and_then(|shared| std::rc::Rc::try_unwrap(shared).ok())
            {
                handle.close();
            }
        });
        answered(ruby, answer)?;
        Ok(())
    }

    fn release(ruby: &Ruby, rb_self: &Self, by: Symbol) -> Result<(), Error> {
        let by = error::scope_of(ruby, by)?;
        if rb_self.slot().release(by).is_some() {
            rb_self.lock.retire(by);
            drop(rb_self.home.alone(|slot| drop(slot.take())));
        }
        Ok(())
    }

    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        let _turn = rb_self.shared(ruby)?;
        answered(ruby, rb_self.home.call(|handle| format!("{handle:?}")))?
            .flatten()
            .ok_or_else(|| gone(ruby))
    }

    fn update(ruby: &Ruby, rb_self: Obj<Self>) -> Result<(), Error> {
        rb_self.check_frozen()?;
        rb_self.exclusive(ruby, false, |_| ())?;
        let answer = rb_self.home.alone(|slot| {
            slot.as_mut()
                .and_then(std::rc::Rc::get_mut)
                .map(notify_rust::NotificationHandle::update)
        });
        answered(ruby, answer)?
            .flatten()
            .ok_or_else(|| gone(ruby))?
            .map_err(|failure| error::notify_error(ruby, &failure))
    }

    fn id(ruby: &Ruby, rb_self: &Self) -> Result<u32, Error> {
        let _turn = rb_self.shared(ruby)?;
        answered(ruby, rb_self.home.call(notify_rust::NotificationHandle::id))?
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
        self.exclusive(ruby, true, operation)
    }

    fn with_released<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.exclusive(ruby, false, operation)
    }

    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        let notification = self.shared(ruby)?;
        Ok(operation(&notification))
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
) -> Result<Obj<Handle>, Error> {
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
) -> Result<Obj<Handle>, Error> {
    let mut make: Make = Box::new(first);
    let mut again: Option<Make> = Some(Box::new(again));
    loop {
        let attempt = mirror.clone();
        let answer = Home::show(move || make(attempt))
            .map_err(|failure| error::base(ruby, failure.to_string()))?;
        let failure = match answered(ruby, answer)? {
            Some(Ok(Made { home, dbus })) => {
                return Ok(ruby.obj_wrap(Handle {
                    lock: Lock::new(mirror),
                    spent: Mutex::new(Slot::Live(())),
                    home,
                    dbus,
                }))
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

/// `#native_show` (`src/notification.rs:539-545`): notify-rust's `show`
/// through dbus-rs while `DBUSRS` is set, as notify-rust chooses
/// (`src/xdg/mod.rs:410-418`), and otherwise the `show_async` future
/// that `show` blocks on, polled on the handle's thread, as the default
/// build polls it: zbus's `block_on` would run it as a task of zbus's
/// runtime, inside which the image hint's lazy `SPEC_VERSION` blocks
/// again and panics (`src/lib.rs:237-244`).
#[cfg(feature = "z")]
pub fn show<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, copy, |copy| match notify_rust::dbus_stack() {
        Some(notify_rust::DbusStack::Dbus) => copy.show(),
        _ => futures_lite::future::block_on(copy.show_async()),
    })
}

/// `#native_show` (`src/notification.rs:539-545`) in a build without `z`:
/// notify-rust's `show`, which always goes through dbus-rs there
/// (`src/xdg/mod.rs:437-440`).
#[cfg(not(feature = "z"))]
pub fn show<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, copy, |copy| copy.show())
}

/// `#native_show_async` (`src/notification.rs:547-554`), which zbus sends.
#[cfg(feature = "z")]
pub fn show_async<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, copy, |copy| {
        futures_lite::future::block_on(copy.show_async())
    })
}

/// `#native_show_debug` (`src/notification.rs:588-601`), deprecated. It
/// takes `&mut self`, so a frozen holder refuses it.
pub fn show_debug<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
) -> Result<Obj<Handle>, Error> {
    rb_self.check_frozen()?;
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    #[allow(deprecated)]
    shown_then(ruby, copy, |mut copy| copy.show_debug(), |copy| copy.show())
}

/// `#native_show_async_at_bus` (`src/notification.rs:556-565`).
#[cfg(feature = "z")]
pub fn show_async_at_bus<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    sub_bus: RString,
) -> Result<Obj<Handle>, Error> {
    let sub_bus = sub_bus.to_string()?;
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, copy, move |copy| {
        futures_lite::future::block_on(copy.show_async_at_bus(&sub_bus))
    })
}

/// Defines the Linux handle.
pub fn define(ruby: &Ruby, notify_rust: RModule) -> Result<(), Error> {
    let handle = notify_rust.define_class("NotificationHandle", ruby.class_object())?;
    handle.undef_default_alloc_func();
    let _ = <Handle as TypedData>::class(ruby);
    crate::notification::define_builder!(handle, Handle);
    handle.define_private_method(
        "native_wait_for_action",
        method!(Handle::wait_for_action, 0),
    )?;
    handle.define_private_method(
        "native_wait_for_response",
        method!(Handle::wait_for_response, 0),
    )?;
    handle.define_private_method("native_on_close", method!(Handle::on_close, 0))?;
    #[cfg(feature = "z")]
    {
        handle.define_private_method(
            "native_wait_for_action_async",
            method!(Handle::wait_for_action_async, 0),
        )?;
        handle.define_private_method("native_close_async", method!(Handle::close_async, 0))?;
    }
    handle.define_private_method("native_close", method!(Handle::close, 0))?;
    handle.define_private_method("native_release", method!(Handle::release, 1))?;
    handle.define_private_method("native_debug", method!(Handle::debug, 0))?;
    handle.define_private_method("native_update", method!(Handle::update, 0))?;
    handle.define_private_method("native_handle_id", method!(Handle::id, 0))?;
    Ok(())
}

#[cfg(all(test, feature = "z"))]
mod tests {
    use super::DBUS_ASYNC;

    /// The text the gem raises is the panic notify-rust's async methods
    /// raise on a dbus-rs handle, as `unimplemented!` words it.
    #[test]
    fn the_refusal_is_notify_rusts_panic_text() {
        let panic = std::panic::catch_unwind(|| {
            unimplemented!("async methods are not supported with the `dbus` backend")
        })
        .expect_err("unimplemented! panics");
        assert_eq!(crate::panic_of(&panic).0, DBUS_ASYNC);
    }
}
