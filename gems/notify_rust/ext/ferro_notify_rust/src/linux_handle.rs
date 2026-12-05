// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The Linux `NotificationHandle`, and the calls that show a notification and
//! make one (`gems/notify_rust/docs/contributors/design.md`, "Showing and
//! handles").

use std::future::Future;
use std::pin::pin;
use std::sync::{Mutex, PoisonError};

use magnus::rb_sys::{AsRawValue, FromRawValue};
use magnus::{
    method, prelude::*, typed_data::Obj, Error, RArray, RModule, RString, Ruby, Symbol, TypedData,
    Value,
};
use notify_rust::NotificationResponse;

use super::blocking;
use crate::lock::{Lock, Owner, ReadGuard, Retired};
use crate::notification::Holds;
use crate::slot::Slot;
use crate::{descriptors, error, gvl, panic_of, values};

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on Linux
/// (`src/xdg/mod.rs:67-73`).
///
/// It takes the turns Rust's borrow checker hands out, at run time, as a
/// reader-writer lock does (`lock.rs`;
/// `gems/notify_rust/docs/contributors/design.md`, "The Linux handle's lock"). A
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
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle {
    lock: Lock<notify_rust::NotificationHandle>,
    spent: Mutex<Slot<()>>,
}

/// What a setter or `update` raises on the thread whose own wait or close
/// holds the handle.
const BORROWED: &str =
    "already borrowed: this thread's own wait or close is using this NotificationHandle";

/// `value`, which the compiler checks is `Send`: a future polled across
/// `gvl::wait`'s tries may be polled on another native thread, as a Ruby
/// thread can move under the M:N scheduler.
const fn sendable<T: Send>(value: T) -> T {
    value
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

impl Handle {
    fn new(handle: notify_rust::NotificationHandle) -> Self {
        Self {
            lock: Lock::new(handle),
            spent: Mutex::new(Slot::Live(())),
        }
    }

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
        gvl::wait_until(ruby, &waiter, || waiter.read(), |turn| turn)?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
            .map_err(|Retired(by)| error::consumed(ruby, by))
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
        gvl::wait_until(
            ruby,
            &waiter,
            || waiter.write(),
            |turn| turn.map(|mut turn| operation(&mut turn)),
        )?
        .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
        .map_err(|Retired(by)| error::consumed(ruby, by))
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
            let mut future = pin!(sendable(handle.wait_for_action_async(
                |response: &NotificationResponse| {
                    seen = Some(response.clone());
                }
            )));
            gvl::wait(ruby, |context| future.as_mut().poll(context))?
        };
        outcome.map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?;
        Ok(seen)
    }

    /// `#native_wait_for_action`: the string `wait_for_action` passes its
    /// closure, or `nil` when it calls none. It uses the handle up.
    fn wait_for_action(ruby: &Ruby, rb_self: &Self) -> Result<Option<String>, Error> {
        Ok(rb_self
            .response(ruby, Some("NotificationHandle#wait_for_action"))?
            .as_ref()
            .and_then(action_of))
    }

    /// `#native_wait_for_response`: the response, as its tag, or `nil`. It
    /// uses the handle up.
    fn wait_for_response(ruby: &Ruby, rb_self: &Self) -> Result<Option<RArray>, Error> {
        Ok(rb_self
            .response(ruby, Some("NotificationHandle#wait_for_response"))?
            .map(|response| values::response_to_ruby(ruby, &response)))
    }

    /// `#native_wait_for_action_async`: the response, as its tag, or `nil`,
    /// waited for through a borrow of the handle, as
    /// `wait_for_action_async` borrows it (`src/xdg/mod.rs:183`).
    fn wait_for_action_async(ruby: &Ruby, rb_self: &Self) -> Result<Option<RArray>, Error> {
        Ok(rb_self
            .response(ruby, None)?
            .map(|response| values::response_to_ruby(ruby, &response)))
    }

    /// `#native_on_close`: the reason `on_close` passes its handler, or
    /// `nil` when the wait ended otherwise (`src/xdg/mod.rs:269-288`). It
    /// uses the handle up.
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

    /// `#native_close`: `close` (`src/xdg/mod.rs:214-221`), which uses the
    /// handle up and blocks on `close_async`.
    fn close(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        let handle = rb_self.consuming_turn(ruby, "NotificationHandle#close")?;
        Self::closed(ruby, &handle)
    }

    /// `#native_close_async`: `close_async` (`src/xdg/mod.rs:223-238`),
    /// which borrows the handle.
    fn close_async(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        let handle = rb_self.shared(ruby)?;
        Self::closed(ruby, &handle)
    }

    /// `#native_release`: the end of `show`'s block, where Rust drops a
    /// handle no consuming call has moved away, uses it up and retires the
    /// lock, so notify-rust's handle drops now, or when a borrowing call
    /// on another thread ends.
    fn release(ruby: &Ruby, rb_self: &Self, by: Symbol) -> Result<(), Error> {
        let by = error::scope_of(ruby, by)?;
        let released = rb_self.slot().release(by);
        if released.is_some() {
            rb_self.lock.retire(by);
        }
        Ok(())
    }

    /// `#native_debug`: notify-rust's derived `Debug` (`src/xdg/mod.rs:70`),
    /// which shows the zbus connection the handle keeps.
    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        Ok(format!("{:?}", *rb_self.shared(ruby)?))
    }

    /// Polls `close_async` on `handle`, which a shared turn holds, until
    /// the server has the call, ignoring its error as `close` does.
    fn closed(ruby: &Ruby, handle: &notify_rust::NotificationHandle) -> Result<(), Error> {
        let outcome = {
            let mut future = pin!(sendable(handle.close_async()));
            gvl::wait(ruby, |context| future.as_mut().poll(context))?
        };
        outcome.map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// `#native_update`: `update` (`src/xdg/mod.rs:290-317`), which
    /// notify-rust runs only through `block_on`, so nothing can cancel it
    /// once it starts; the wait for its turn can be. Its turn is taken and
    /// given back with the GVL released, so no Ruby code runs while it
    /// holds the handle. It takes `&mut self`, as the setters do, so a
    /// frozen handle refuses it.
    fn update(ruby: &Ruby, rb_self: Obj<Self>) -> Result<(), Error> {
        rb_self.check_frozen()?;
        rb_self
            .exclusive(ruby, false, notify_rust::NotificationHandle::update)?
            .map_err(|failure| error::notify_error(ruby, &failure))
    }

    /// `#native_handle_id`: `id` (`src/xdg/mod.rs:319-327`).
    fn id(ruby: &Ruby, rb_self: &Self) -> Result<u32, Error> {
        Ok(rb_self.shared(ruby)?.id())
    }
}

impl Holds for Handle {
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.exclusive(ruby, true, |handle| operation(handle))
    }

    fn with_released<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.exclusive(ruby, false, |handle| operation(handle))
    }

    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        let handle = self.shared(ruby)?;
        Ok(operation(&handle))
    }
}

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

/// Polls the future `make` builds, which shows a notification, and wraps
/// its handle. A show that failed because the process had no descriptor
/// left to open its connection builds and polls the future once more after
/// a garbage collection (`descriptors.rs`): the failure comes before the
/// notification reaches the server, so the server shows it once.
fn shown<F>(ruby: &Ruby, mut make: impl FnMut() -> F) -> Result<Obj<Handle>, Error>
where
    F: Future<Output = notify_rust::error::Result<notify_rust::NotificationHandle>> + Send,
{
    let mut retried = false;
    loop {
        let mut future = pin!(sendable(make()));
        match gvl::wait(ruby, |context| future.as_mut().poll(context))? {
            Ok(Ok(handle)) => return Ok(ruby.obj_wrap(Handle::new(handle))),
            Ok(Err(failure)) => {
                if !descriptors::run_again(ruby, &failure, &mut retried) {
                    return Err(error::notify_error(ruby, &failure));
                }
            }
            Err(payload) => return Err(error::panicked(ruby, &panic_of(&payload))),
        }
    }
}

/// `#native_show`: shows a copy of the notification through `show_async`
/// (`src/notification.rs:547-554`), which `show` blocks on.
pub fn show<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, || copy.show_async())
}

/// `#native_show_async` (`src/notification.rs:547-554`), the same
/// future `show` polls here.
pub fn show_async<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
) -> Result<Obj<Handle>, Error> {
    show(ruby, rb_self)
}

/// `#native_show_debug` (`src/notification.rs:588-601`), deprecated:
/// notify-rust prints the notification with `println!` and sends it with
/// its blocking `show`, which nothing can cancel, so it runs with the GVL
/// released. It takes `&mut self`, so a frozen holder refuses it as a
/// setter does. A try after a garbage collection (`descriptors.rs`) is
/// `show` alone, since the print has happened.
pub fn show_debug<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
) -> Result<Obj<Handle>, Error> {
    rb_self.check_frozen()?;
    let mut copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    let mut printed = false;
    #[allow(deprecated)]
    let handle = blocking(ruby, || {
        if std::mem::replace(&mut printed, true) {
            copy.show()
        } else {
            copy.show_debug()
        }
    })?;
    Ok(ruby.obj_wrap(Handle::new(handle)))
}

/// `#native_show_async_at_bus` (`src/notification.rs:556-565`).
pub fn show_async_at_bus<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    sub_bus: RString,
) -> Result<Obj<Handle>, Error> {
    let sub_bus = sub_bus.to_string()?;
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, || copy.show_async_at_bus(&sub_bus))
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
    handle.define_private_method(
        "native_wait_for_action_async",
        method!(Handle::wait_for_action_async, 0),
    )?;
    handle.define_private_method("native_close", method!(Handle::close, 0))?;
    handle.define_private_method("native_close_async", method!(Handle::close_async, 0))?;
    handle.define_private_method("native_release", method!(Handle::release, 1))?;
    handle.define_private_method("native_debug", method!(Handle::debug, 0))?;
    handle.define_private_method("native_update", method!(Handle::update, 0))?;
    handle.define_private_method("native_handle_id", method!(Handle::id, 0))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::action_of;
    use notify_rust::{CloseReason, NotificationResponse};

    #[test]
    fn wait_for_action_passes_the_strings_notify_rust_does() {
        assert_eq!(
            action_of(&NotificationResponse::Default).as_deref(),
            Some("default")
        );
        assert_eq!(
            action_of(&NotificationResponse::Action("ok".into())).as_deref(),
            Some("ok")
        );
        assert_eq!(action_of(&NotificationResponse::Reply("hi".into())), None);
        assert_eq!(
            action_of(&NotificationResponse::Closed(CloseReason::Expired)).as_deref(),
            Some("__closed")
        );
    }
}
