// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for macOS with `preview-macos-un`: the
//! `UNUserNotificationCenter` handle, `show_async`, scheduling, the
//! interruption level, the authorization and settings functions, and
//! mac-notification-sys's two application functions, which notify-rust
//! deprecates there (`gems/notify_rust/docs/contributors/design.md`, "Deprecated
//! items" and "The bundle swap with preview-macos-un").
//!
//! notify-rust's `show`, `update`, and the waits block in
//! mac-usernotifications's `block_on_current`, which on the main thread
//! runs the main run loop and elsewhere waits for it to run
//! (mac-usernotifications 0.3.1 `src/lib.rs:211-225`); nothing outside it
//! can end that, so they run with the GVL released and no unblocking
//! function. The async functions wait on channels the notification
//! center's queue answers, from any thread, so the gem polls them as it
//! polls Linux's futures, and an interrupt ends the wait.

use std::future::Future;
use std::pin::pin;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError, TryLockError};

use magnus::rb_sys::{AsRawValue, FromRawValue};
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby, Symbol,
    TryConvert, TypedData, Value,
};
use notify_rust::error::MacOsError;
use notify_rust::{InterruptionLevel, NotificationResponse, Urgency};

use crate::notification::{plain_set, Holds, Notification};
use crate::slot::Slot;
use crate::{error, gvl, panic_of, values};

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "macos";

// The bundle check that mac-notification-sys's set_application defeats

/// Whether the process had no bundle identifier when it first called
/// `set_application`, recorded before that call. mac-notification-sys's
/// `set_application` swaps `NSBundle`'s `bundleIdentifier` for the main
/// bundle's, even when it fails (mac-notification-sys 0.6.15
/// `objc/notify.m:17-30`, `objc/notify.h:26-45`), so afterwards notify-rust's
/// `check_bundle` passes in a process with no bundle, and
/// `UNUserNotificationCenter` then throws an Objective-C exception that aborts
/// the process. Once this is `true`, every call that would reach the center is
/// refused with `NoBundleIdentifier`, what `check_bundle` reported before the
/// swap (`gems/notify_rust/docs/contributors/design.md`, "The bundle swap with
/// preview-macos-un").
static UNBUNDLED_BEFORE_SWAP: OnceLock<bool> = OnceLock::new();

/// Whether a call that reaches `UNUserNotificationCenter` must be refused.
fn swapped_outside_bundle() -> bool {
    UNBUNDLED_BEFORE_SWAP.get().copied().unwrap_or(false)
}

/// `MacOsError::NoBundleIdentifier`, as notify-rust's `check_bundle`
/// returns it (mac-usernotifications `src/lib.rs:236-244`), when
/// [`swapped_outside_bundle`] refuses a call.
fn refusal() -> Result<(), MacOsError> {
    if swapped_outside_bundle() {
        Err(MacOsError::NoBundleIdentifier)
    } else {
        Ok(())
    }
}

/// [`refusal`] as notify-rust's own error, as its `show` returns
/// `ErrorKind::MacUserNotifications` (`src/error.rs:37-38`).
fn refused_show() -> notify_rust::error::Result<()> {
    refusal().map_err(|failure| {
        notify_rust::error::Error::from(notify_rust::error::ErrorKind::MacUserNotifications(
            failure,
        ))
    })
}

// The handle

/// What a call raises on the thread whose own `update`, `update_async`, or
/// `close_async` holds the handle, as from a signal trap that runs during
/// it: waiting would wait for itself.
const BORROWED: &str =
    "already borrowed: this thread's own update or close is using this NotificationHandle";

/// The Ruby `Ferro::NotifyRust::NotificationHandle` with `preview-macos-un`
/// (`src/macos/unusernotifications.rs:12-23`). A wait takes notify-rust's
/// handle out, as its waits take `self` (`:112`, `:139`, `:155`), and so
/// does the end of `show`'s block, where Rust drops it; afterwards every
/// call raises `IOError` naming the call that took it. Every other call
/// borrows it under a mutex, waited for with the GVL released.
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle {
    slot: Mutex<Slot<notify_rust::NotificationHandle>>,
    /// The Ruby thread (`object_id`) holding the mutex across a release of
    /// the GVL, or 0.
    holder: AtomicU64,
}

/// The current Ruby thread's `object_id`.
fn owner(ruby: &Ruby) -> Result<u64, Error> {
    let thread = ruby.thread_current();
    // SAFETY: `rb_obj_id` (`gc.c:2233-2240` at Ruby v4.0.9) takes any
    // object's `VALUE` and returns an Integer `VALUE`; `thread` is a live
    // Thread, and this runs with the GVL held. Unlike `funcall("__id__")`,
    // no Ruby method that code could redefine is dispatched.
    #[allow(unsafe_code)]
    let id = unsafe { Value::from_raw(rb_sys::rb_obj_id(thread.as_raw())) };
    u64::try_convert(id)
}

/// Clears the handle's holder when the turn that set it ends.
struct Held<'a>(&'a AtomicU64);

impl Drop for Held<'_> {
    fn drop(&mut self) {
        self.0.store(0, Ordering::Release);
    }
}

impl Handle {
    const fn new(handle: notify_rust::NotificationHandle) -> Self {
        Self {
            slot: Mutex::new(Slot::Live(handle)),
            holder: AtomicU64::new(0),
        }
    }

    /// The mutex: at once when it is free, else waited for with the GVL
    /// released, so the thread holding it, which may need the GVL back to
    /// finish, can; `ThreadError` when this thread holds it already.
    fn lock(
        &self,
        ruby: &Ruby,
    ) -> Result<MutexGuard<'_, Slot<notify_rust::NotificationHandle>>, Error> {
        match self.slot.try_lock() {
            Ok(guard) => return Ok(guard),
            Err(TryLockError::Poisoned(poisoned)) => return Ok(poisoned.into_inner()),
            Err(TryLockError::WouldBlock) => {}
        }
        if self.holder.load(Ordering::Acquire) == owner(ruby)? {
            return Err(Error::new(ruby.exception_thread_error(), BORROWED));
        }
        gvl::without_gvl(ruby, || {
            self.slot.lock().unwrap_or_else(PoisonError::into_inner)
        })?
        .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// Runs `work` on the handle with the GVL released, holding the mutex
    /// and recording this thread as its holder meanwhile.
    fn borrowed<T>(
        &self,
        ruby: &Ruby,
        work: impl FnOnce(&mut notify_rust::NotificationHandle) -> T,
    ) -> Result<T, Error> {
        let mut guard = self.lock(ruby)?;
        let handle = guard.get_mut().map_err(|by| error::consumed(ruby, by))?;
        let held = self.hold(ruby)?;
        let outcome = gvl::without_gvl(ruby, || work(handle));
        drop(held);
        drop(guard);
        outcome?.map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// Records this thread as the holder of the mutex until the guard it
    /// returns drops, for a call that holds the mutex across a release of
    /// the GVL.
    fn hold(&self, ruby: &Ruby) -> Result<Held<'_>, Error> {
        self.holder.store(owner(ruby)?, Ordering::Release);
        Ok(Held(&self.holder))
    }

    /// Takes notify-rust's handle out for the consuming call `by` and runs
    /// `work` on it with the GVL released; raises `IOError` if a consuming
    /// call already took it.
    fn consume<T>(
        ruby: &Ruby,
        rb_self: &Self,
        by: &'static str,
        work: impl FnOnce(notify_rust::NotificationHandle) -> T,
    ) -> Result<T, Error> {
        let taken = rb_self.lock(ruby)?.take(by);
        let handle = taken.map_err(|earlier| error::consumed(ruby, earlier))?;
        gvl::without_gvl(ruby, || work(handle))?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// `#native_release`: the end of the scope `by` names drops
    /// notify-rust's handle, which stops observing the notification and
    /// leaves it shown (`unusernotifications.rs:12-18`), unless a wait has
    /// taken it.
    fn release(ruby: &Ruby, rb_self: &Self, by: Symbol) -> Result<(), Error> {
        let handle = rb_self.lock(ruby)?.release(error::scope_of(ruby, by)?);
        drop(handle);
        Ok(())
    }

    /// `#native_debug`: notify-rust's derived `Debug`
    /// (`unusernotifications.rs:19`), which shows the notification and
    /// mac-usernotifications's handle.
    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        let text = rb_self
            .lock(ruby)?
            .get_mut()
            .map(|handle| format!("{handle:?}"));
        text.map_err(|by| error::consumed(ruby, by))
    }

    /// `#native_un_handle_id`: `id` (`unusernotifications.rs:61-64`), as
    /// its tag, `[:Mac, identifier]`.
    fn id(ruby: &Ruby, rb_self: &Self) -> Result<RArray, Error> {
        let id = rb_self.lock(ruby)?.get_mut().map(|handle| handle.id());
        let id = id.map_err(|by| error::consumed(ruby, by))?;
        Ok(values::notification_id_to_ruby(ruby, &id))
    }

    /// `#native_update`: `update` (`unusernotifications.rs:79-88`), which
    /// sends the notification again under its identifier, blocking on the
    /// main run loop. It takes `&mut self`, as the setters do, so a frozen
    /// handle refuses it.
    fn update(ruby: &Ruby, rb_self: Obj<Self>) -> Result<(), Error> {
        rb_self.check_frozen()?;
        rb_self
            .borrowed(ruby, |handle| refused_show().and_then(|()| handle.update()))?
            .map_err(|failure| error::notify_error(ruby, &failure))
    }

    /// `#native_update_async`: `update_async` (`unusernotifications.rs:90-96`),
    /// polled until it is sent.
    fn update_async(ruby: &Ruby, rb_self: Obj<Self>) -> Result<(), Error> {
        rb_self.check_frozen()?;
        refused_show().map_err(|failure| error::notify_error(ruby, &failure))?;
        let mut guard = rb_self.lock(ruby)?;
        let handle = guard.get_mut().map_err(|by| error::consumed(ruby, by))?;
        let held = rb_self.hold(ruby)?;
        let outcome = {
            let mut future = pin!(handle.update_async());
            gvl::wait(ruby, |context| future.as_mut().poll(context))
        };
        drop(held);
        drop(guard);
        outcome?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
            .map_err(|failure| error::notify_error(ruby, &failure))
    }

    /// `#native_close`: `close` (`unusernotifications.rs:98-101`), which
    /// asks the notification center to remove the notification and returns
    /// at once.
    fn close(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        rb_self.borrowed(ruby, |handle| handle.close())
    }

    /// `#native_close_async`: `close_async` (`unusernotifications.rs:103-107`),
    /// polled until the notification center has removed it.
    fn close_async(ruby: &Ruby, rb_self: &Self) -> Result<(), Error> {
        let mut guard = rb_self.lock(ruby)?;
        let handle = guard.get_mut().map_err(|by| error::consumed(ruby, by))?;
        let held = rb_self.hold(ruby)?;
        let outcome = {
            let mut future = pin!(handle.close_async());
            gvl::wait(ruby, |context| future.as_mut().poll(context))
        };
        drop(held);
        drop(guard);
        outcome?.map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// `#native_wait_for_action` (`unusernotifications.rs:109-132`).
    fn wait_for_action(ruby: &Ruby, rb_self: &Self) -> Result<Option<String>, Error> {
        Self::consume(
            ruby,
            rb_self,
            "NotificationHandle#wait_for_action",
            |handle| {
                let mut seen = None;
                handle.wait_for_action(|action| seen = Some(action.to_owned()));
                seen
            },
        )
    }

    /// `#native_wait_for_response` (`unusernotifications.rs:134-152`).
    fn wait_for_response(ruby: &Ruby, rb_self: &Self) -> Result<Option<RArray>, Error> {
        let outcome = Self::consume(
            ruby,
            rb_self,
            "NotificationHandle#wait_for_response",
            |handle| {
                let mut seen = None;
                handle
                    .wait_for_response(|response: &NotificationResponse| {
                        seen = Some(response.clone());
                    })
                    .map(|()| seen)
            },
        )?;
        match outcome {
            Ok(seen) => Ok(seen.map(|response| values::response_to_ruby(ruby, &response))),
            Err(failure) => Err(error::notify_error(ruby, &failure)),
        }
    }

    /// `#native_on_close` (`unusernotifications.rs:154-169`).
    fn on_close(ruby: &Ruby, rb_self: &Self) -> Result<Option<Value>, Error> {
        Ok(
            Self::consume(ruby, rb_self, "NotificationHandle#on_close", |handle| {
                // A close handler is `Fn` (`src/response.rs:145-166`), so
                // it records the reason through a `Cell`.
                let seen = std::cell::Cell::new(None);
                handle.on_close(|reason: notify_rust::CloseReason| seen.set(Some(reason)));
                seen.get()
            })?
            .map(|reason| values::close_reason_to_ruby(ruby, reason)),
        )
    }
}

impl Holds for Handle {
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        let mut guard = self.lock(ruby)?;
        // The handle dereferences to its notification, as notify-rust's
        // does (`unusernotifications.rs:211-223`); the call coerces it.
        let outcome = guard.get_mut().map(|handle| operation(handle));
        drop(guard);
        outcome.map_err(|by| error::consumed(ruby, by))
    }

    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.with(ruby, |notification| operation(&*notification))
    }
}

/// A handle-returning call that blocks, with the GVL released, or the
/// error refusing it.
fn shown(
    ruby: &Ruby,
    operation: impl FnOnce() -> notify_rust::error::Result<notify_rust::NotificationHandle>,
) -> Result<Obj<Handle>, Error> {
    match gvl::without_gvl(ruby, || refused_show().and_then(|()| operation()))? {
        Ok(Ok(handle)) => Ok(ruby.obj_wrap(Handle::new(handle))),
        Ok(Err(failure)) => Err(error::notify_error(ruby, &failure)),
        Err(payload) => Err(error::panicked(ruby, &panic_of(&payload))),
    }
}

/// `#native_show` (`src/notification.rs:567-572`;
/// `unusernotifications.rs:273-283`): sends a copy and returns its handle.
pub fn show<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, || copy.show())
}

/// `#native_show_async` (`src/notification.rs:574-580`), polled until the
/// notification center has the request.
pub fn show_async<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    refused_show().map_err(|failure| error::notify_error(ruby, &failure))?;
    let mut future = pin!(copy.show_async());
    match gvl::wait(ruby, |context| future.as_mut().poll(context))? {
        Ok(Ok(handle)) => Ok(ruby.obj_wrap(Handle::new(handle))),
        Ok(Err(failure)) => Err(error::notify_error(ruby, &failure)),
        Err(payload) => Err(error::panicked(ruby, &panic_of(&payload))),
    }
}

/// `Native.notification_handle_new` (`unusernotifications.rs:25-40`): sends
/// a copy at once; notify-rust panics when the center refuses it, which
/// raises `Error` with the panic's message. The handle is an instance of
/// `class`, as `Class#new` makes one (`Ruby::obj_wrap_as`).
fn notification_handle_new(
    ruby: &Ruby,
    class: RClass,
    notification: Obj<Notification>,
) -> Result<Obj<Handle>, Error> {
    crate::require_class::<Handle>(ruby, class)?;
    let copy = notification.copy(ruby)?;
    refused_show().map_err(|failure| error::notify_error(ruby, &failure))?;
    let handle = gvl::without_gvl(ruby, move || notify_rust::NotificationHandle::new(copy))?
        .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?;
    Ok(ruby.obj_wrap_as(Handle::new(handle), class))
}

/// `#native_schedule_raw` (`src/notification.rs:530-537`;
/// `unusernotifications.rs:293-307`). The handle reaches it through
/// `Deref`, as it reaches every `&self` method of the notification.
pub fn schedule_raw<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    timestamp: f64,
) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    // notify-rust gives `Duration::from_secs_f64` the seconds to wait,
    // which panics for one it cannot hold: refused first, with the panic's
    // text (`docs/contributors/design/translation.md`, "The error rule").
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs_f64();
    values::schedule_delay(timestamp, now)
        .map_err(|message| Error::new(ruby.exception_arg_error(), message))?;
    shown(ruby, || copy.schedule_raw(timestamp))
}

/// `#native_schedule` (`src/notification.rs:521-528`), given the time's
/// seconds since the epoch, which is what notify-rust reads of a chrono
/// `DateTime` (`gems/notify_rust/docs/contributors/design.md`, "Conversions").
pub fn schedule<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    seconds: i64,
) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    let Some(time) = chrono::DateTime::from_timestamp(seconds, 0) else {
        return Err(Error::new(
            ruby.exception_range_error(),
            "time out of range for a chrono DateTime",
        ));
    };
    shown(ruby, || copy.schedule(time))
}

// The builder

/// `Native.interruption_level_from_urgency`: `From<Urgency> for
/// InterruptionLevel` (`unusernotifications.rs:195-203`), given the
/// `Urgency`'s name, answering the level's name.
fn interruption_level_from_urgency(ruby: &Ruby, name: Value) -> Result<Symbol, Error> {
    let level = InterruptionLevel::from(values::urgency_from_ruby(ruby, name)?);
    Ok(ruby.to_symbol(format!("{level:?}")))
}

/// `InterruptionLevel` from its name (mac-usernotifications
/// `src/interrupt.rs:7-20`).
fn interruption_level_from_ruby(ruby: &Ruby, name: Symbol) -> Result<InterruptionLevel, Error> {
    match name.name()?.as_ref() {
        "Passive" => Ok(InterruptionLevel::Passive),
        "Active" => Ok(InterruptionLevel::Active),
        "TimeSensitive" => Ok(InterruptionLevel::TimeSensitive),
        "Critical" => Ok(InterruptionLevel::Critical),
        other => Err(Error::new(
            ruby.exception_type_error(),
            format!("{other} is not an InterruptionLevel"),
        )),
    }
}

/// `#native_interruption_level` (`src/notification.rs:256-268`).
pub fn interruption_level<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    name: Symbol,
) -> Result<(), Error> {
    let level = interruption_level_from_ruby(ruby, name)?;
    plain_set(ruby, rb_self, |notification| {
        notification.interruption_level(level);
    })
}

/// `#native_urgency`: `urgency(impl Into<InterruptionLevel>)`
/// (`src/notification.rs:445-459`), given `:Urgency` or
/// `:InterruptionLevel` and the variant's name, since both enums name a
/// `Critical`. An `Urgency` converts through notify-rust's `From`
/// (`unusernotifications.rs:195-203`).
pub fn urgency<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    kind: Symbol,
    name: Value,
) -> Result<(), Error> {
    if kind.name()? == "Urgency" {
        let urgency: Urgency = values::urgency_from_ruby(ruby, name)?;
        plain_set(ruby, rb_self, |notification| {
            notification.urgency(urgency);
        })
    } else {
        let level = interruption_level_from_ruby(ruby, Symbol::try_convert(name)?)?;
        plain_set(ruby, rb_self, |notification| {
            notification.urgency(level);
        })
    }
}

/// `#native_id`: `id(impl Into<NotificationId>)` (`src/notification.rs:502-512`),
/// given a `NotificationId`'s tag.
pub fn id<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, tag: RArray) -> Result<(), Error> {
    let id = values::notification_id_from_ruby(ruby, tag)?;
    plain_set(ruby, rb_self, |notification| {
        notification.id(id);
    })
}

/// The builder methods UN gives every holder of a notification, since the
/// handle dereferences to its notification: `show`, `show_async`, the
/// interruption level, `urgency`, `id`, which replaces `id(u32)`
/// (`src/notification.rs:489-512`), and the macOS methods `schedule`,
/// `schedule_raw`, `reply`, and `NsNotificationExt`'s two.
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {{
        let class: magnus::RClass = $class;
        class.define_private_method(
            "native_show",
            magnus::method!($crate::platform::show::<$holder>, 0),
        )?;
        class.define_private_method(
            "native_show_async",
            magnus::method!($crate::platform::show_async::<$holder>, 0),
        )?;
        class.define_private_method(
            "native_interruption_level",
            magnus::method!($crate::platform::interruption_level::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_urgency",
            magnus::method!($crate::platform::urgency::<$holder>, 2),
        )?;
        class.define_private_method(
            "native_id",
            magnus::method!($crate::platform::id::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_schedule_raw",
            magnus::method!($crate::platform::schedule_raw::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_schedule",
            magnus::method!($crate::platform::schedule::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_reply",
            magnus::method!($crate::platform::reply::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_close_button",
            magnus::method!($crate::platform::close_button::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_actions_label",
            magnus::method!($crate::platform::actions_label::<$holder>, 1),
        )?;
    }};
}
pub(crate) use define_builder;

/// `#native_reply` (`src/notification.rs:239-254`).
pub fn reply<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    placeholder: String,
) -> Result<(), Error> {
    plain_set(ruby, rb_self, move |notification| {
        notification.reply(&placeholder);
    })
}

/// `#native_close_button`: `NsNotificationExt::close_button`
/// (`src/macos/ns_ext.rs:22-25`, `:34-37`), whose field UN never reads.
pub fn close_button<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    label: String,
) -> Result<(), Error> {
    use notify_rust::NsNotificationExt;

    plain_set(ruby, rb_self, move |notification| {
        notification.close_button(&label);
    })
}

/// `#native_actions_label`: `NsNotificationExt::actions_label`
/// (`src/macos/ns_ext.rs:27-30`, `:39-42`), whose field UN never reads.
pub fn actions_label<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    label: String,
) -> Result<(), Error> {
    use notify_rust::NsNotificationExt;

    plain_set(ruby, rb_self, move |notification| {
        notification.actions_label(&label);
    })
}

// The module functions

/// The variants of mac-usernotifications's `Error` at 0.3.1
/// (`src/error.rs:1-20`), each a class under Ruby's `MacOsError`.
const MAC_OS_ERRORS: &[&str] = &[
    "NoBundleIdentifier",
    "NotificationRejected",
    "ResponseDeliveryInterupted",
    "MainThreadNotRunning",
];

/// The `MacOsError` Ruby raises for `failure`: the class of its variant,
/// named in its derived `Debug` text, or the base class for a variant a
/// later release adds, since the enum is `#[non_exhaustive]`; its
/// `Display` text; and its `Debug` text.
fn mac_os_error(ruby: &Ruby, failure: &MacOsError) -> Error {
    let debug = format!("{failure:?}");
    let name: String = debug
        .chars()
        .take_while(|character| character.is_alphanumeric() || *character == '_')
        .collect();
    let path = MAC_OS_ERRORS
        .iter()
        .find(|known| **known == name)
        .map_or_else(|| vec!["MacOsError"], |known| vec!["MacOsError", known]);
    error::raise(ruby, &path, &[failure.to_string()], Some(debug))
}

/// `Native.check_bundle` (`src/macos/mod.rs:41`; mac-usernotifications
/// `src/lib.rs:236-244`): `nil`, or raises the error.
fn check_bundle(ruby: &Ruby) -> Result<(), Error> {
    let outcome = crate::capture(notify_rust::check_bundle);
    crate::settle(ruby, outcome)?.map_err(|failure| mac_os_error(ruby, &failure))
}

/// The six names of `NotificationSettings`'s fields' values, in order
/// (mac-usernotifications `src/settings.rs:70-84`).
fn settings_names(settings: mac_usernotifications::NotificationSettings) -> [String; 6] {
    [
        format!("{:?}", settings.authorization_status),
        format!("{:?}", settings.alert_enabled),
        format!("{:?}", settings.badge_enabled),
        format!("{:?}", settings.sound_enabled),
        format!("{:?}", settings.lock_screen_enabled),
        format!("{:?}", settings.notification_center_enabled),
    ]
}

/// [`settings_names`] as the Symbols a settings tag holds.
fn settings_tag(ruby: &Ruby, settings: mac_usernotifications::NotificationSettings) -> RArray {
    let names = settings_names(settings);
    ruby.ary_from_iter(names.iter().map(|name| ruby.to_symbol(name)))
}

/// Runs `work`, refused first as [`refusal`] says, with the GVL released,
/// and raises the error it returned.
fn blocking<T>(ruby: &Ruby, work: impl FnOnce() -> Result<T, MacOsError>) -> Result<T, Error> {
    gvl::without_gvl(ruby, || refusal().and_then(|()| work()))?
        .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
        .map_err(|failure| mac_os_error(ruby, &failure))
}

/// Polls `future`, refused first as [`refusal`] says, until it is ready,
/// with the GVL released and Ruby able to interrupt, and raises the error
/// it returned.
fn awaited<T>(
    ruby: &Ruby,
    future: impl Future<Output = Result<T, MacOsError>>,
) -> Result<T, Error> {
    refusal().map_err(|failure| mac_os_error(ruby, &failure))?;
    let mut future = pin!(future);
    gvl::wait(ruby, |context| future.as_mut().poll(context))?
        .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?
        .map_err(|failure| mac_os_error(ruby, &failure))
}

/// `Native.request_auth_blocking` (`src/macos/mod.rs:35-39`;
/// mac-usernotifications `src/auth.rs:58-69`).
fn request_auth_blocking(ruby: &Ruby) -> Result<bool, Error> {
    blocking(ruby, notify_rust::request_auth_blocking)
}

/// `Native.request_auth` (`src/macos/mod.rs:41`; mac-usernotifications
/// `src/auth.rs:49-56`), polled.
fn request_auth(ruby: &Ruby) -> Result<bool, Error> {
    awaited(ruby, notify_rust::request_auth())
}

/// `Native.get_notification_settings_blocking` (mac-usernotifications
/// `src/auth.rs:108-115`).
fn get_notification_settings_blocking(ruby: &Ruby) -> Result<RArray, Error> {
    let settings = blocking(ruby, notify_rust::get_notification_settings_blocking)?;
    Ok(settings_tag(ruby, settings))
}

/// `Native.get_notification_settings` (mac-usernotifications
/// `src/auth.rs:99-106`), polled.
fn get_notification_settings(ruby: &Ruby) -> Result<RArray, Error> {
    let settings = awaited(ruby, notify_rust::get_notification_settings())?;
    Ok(settings_tag(ruby, settings))
}

/// `Native.set_application` (mac-notification-sys `src/lib.rs:146-158`), which
/// notify-rust deprecates here: `nil`, or the mac-notification-sys error's
/// `Display` and `Debug` texts, which Ruby raises as
/// `Error::MacNotificationSys`, since notify-rust exports no name for that
/// error in this build (`gems/notify_rust/docs/contributors/design.md`, "macOS
/// errors"). Before the process's first call, it records whether `check_bundle`
/// failed.
fn set_application(ruby: &Ruby, bundle_ident: String) -> Result<Option<(String, String)>, Error> {
    let outcome = crate::capture(move || {
        UNBUNDLED_BEFORE_SWAP.get_or_init(|| notify_rust::check_bundle().is_err());
        #[allow(deprecated)]
        notify_rust::set_application(&bundle_ident)
    });
    Ok(crate::settle(ruby, outcome)?
        .err()
        .map(|failure| (failure.to_string(), format!("{failure:?}"))))
}

/// `Native.get_bundle_identifier_or_default` (mac-notification-sys
/// `src/lib.rs:119-123`), deprecated here. It runs `AppleScript`, so the
/// GVL is released.
fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: String) -> Result<String, Error> {
    gvl::without_gvl(ruby, move || {
        #[allow(deprecated)]
        notify_rust::get_bundle_identifier_or_default(&app_name)
    })?
    .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}

// Debug texts of the values Ruby holds

/// `Native.interruption_level_debug`.
fn interruption_level_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    Ok(format!("{:?}", interruption_level_from_ruby(ruby, name)?))
}

/// mac-usernotifications's `AuthorizationStatus` from its name
/// (`src/settings.rs:11-25`).
fn authorization_status(
    ruby: &Ruby,
    name: &str,
) -> Result<mac_usernotifications::AuthorizationStatus, Error> {
    use mac_usernotifications::AuthorizationStatus;

    Ok(match name {
        "NotDetermined" => AuthorizationStatus::NotDetermined,
        "Denied" => AuthorizationStatus::Denied,
        "Authorized" => AuthorizationStatus::Authorized,
        "Provisional" => AuthorizationStatus::Provisional,
        "Ephemeral" => AuthorizationStatus::Ephemeral,
        "Unknown" => AuthorizationStatus::Unknown,
        other => {
            return Err(Error::new(
                ruby.exception_type_error(),
                format!("{other} is not an AuthorizationStatus"),
            ))
        }
    })
}

/// mac-usernotifications's `NotificationSettingStatus` from its name
/// (`src/settings.rs:40-51`).
fn setting_status(
    ruby: &Ruby,
    name: &str,
) -> Result<mac_usernotifications::NotificationSettingStatus, Error> {
    use mac_usernotifications::NotificationSettingStatus;

    Ok(match name {
        "NotSupported" => NotificationSettingStatus::NotSupported,
        "Disabled" => NotificationSettingStatus::Disabled,
        "Enabled" => NotificationSettingStatus::Enabled,
        "Unknown" => NotificationSettingStatus::Unknown,
        other => {
            return Err(Error::new(
                ruby.exception_type_error(),
                format!("{other} is not a NotificationSettingStatus"),
            ))
        }
    })
}

/// `Native.authorization_status_debug`.
fn authorization_status_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    Ok(format!("{:?}", authorization_status(ruby, &name.name()?)?))
}

/// `Native.notification_setting_status_debug`.
fn notification_setting_status_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    Ok(format!("{:?}", setting_status(ruby, &name.name()?)?))
}

/// `Native.notification_settings_debug`: the derived `Debug` of
/// `NotificationSettings` (mac-usernotifications `src/settings.rs:70`),
/// built from the six names a settings tag holds.
fn notification_settings_debug(ruby: &Ruby, tag: RArray) -> Result<String, Error> {
    if tag.len() != 6 {
        return Err(Error::new(
            ruby.exception_arg_error(),
            "NotificationSettings has six fields",
        ));
    }
    let name = |index: isize| -> Result<String, Error> {
        Ok(tag.entry::<Symbol>(index)?.name()?.into_owned())
    };
    let setting = |index: isize| setting_status(ruby, &name(index)?);
    Ok(format!(
        "{:?}",
        mac_usernotifications::NotificationSettings {
            authorization_status: authorization_status(ruby, &name(0)?)?,
            alert_enabled: setting(1)?,
            badge_enabled: setting(2)?,
            sound_enabled: setting(3)?,
            lock_screen_enabled: setting(4)?,
            notification_center_enabled: setting(5)?,
        }
    ))
}

/// mac-usernotifications's error of variant `name`, as a Ruby-made
/// `MacOsError` stands for it: each variant holds nothing a Ruby value
/// stands for, `ResponseDeliveryInterupted` futures-channel's `Canceled`,
/// a unit struct (mac-usernotifications `src/error.rs:1-20`). `None` for a
/// name that is no variant, such as the base class's.
fn mac_os_error_named(name: &str) -> Option<MacOsError> {
    Some(match name {
        "NoBundleIdentifier" => MacOsError::NoBundleIdentifier,
        "NotificationRejected" => MacOsError::NotificationRejected,
        "ResponseDeliveryInterupted" => {
            // A receiver whose sender is gone reports `Canceled`, the unit
            // struct this variant holds.
            let (sender, mut receiver) = futures_channel::oneshot::channel::<()>();
            drop(sender);
            MacOsError::from(receiver.try_recv().err()?)
        }
        "MainThreadNotRunning" => MacOsError::MainThreadNotRunning,
        _ => return None,
    })
}

/// `Native.mac_os_error_debug`: the `Debug` text of the error a Ruby-made
/// `MacOsError` stands for, or `nil`.
fn mac_os_error_debug(name: Symbol) -> Result<Option<String>, Error> {
    Ok(mac_os_error_named(&name.name()?).map(|failure| format!("{failure:?}")))
}

/// `Native.mac_os_error_message`: the `Display` text of the error variant
/// `name`, or `nil`, for a Ruby-made `MacOsError`'s default message.
fn mac_os_error_message(name: Symbol) -> Result<Option<String>, Error> {
    Ok(mac_os_error_named(&name.name()?).map(|failure| failure.to_string()))
}

/// Defines the macOS classes and functions of a `preview-macos-un` build.
pub fn define(ruby: &Ruby, notify_rust: RModule, native: RModule) -> Result<(), Error> {
    let handle = notify_rust.define_class("NotificationHandle", ruby.class_object())?;
    handle.undef_default_alloc_func();
    let _ = <Handle as TypedData>::class(ruby);
    crate::notification::define_builder!(handle, Handle);
    handle.define_private_method("native_release", method!(Handle::release, 1))?;
    handle.define_private_method("native_debug", method!(Handle::debug, 0))?;
    handle.define_private_method("native_un_handle_id", method!(Handle::id, 0))?;
    handle.define_private_method("native_update", method!(Handle::update, 0))?;
    handle.define_private_method("native_update_async", method!(Handle::update_async, 0))?;
    handle.define_private_method("native_close", method!(Handle::close, 0))?;
    handle.define_private_method("native_close_async", method!(Handle::close_async, 0))?;
    handle.define_private_method(
        "native_wait_for_action",
        method!(Handle::wait_for_action, 0),
    )?;
    handle.define_private_method(
        "native_wait_for_response",
        method!(Handle::wait_for_response, 0),
    )?;
    handle.define_private_method("native_on_close", method!(Handle::on_close, 0))?;

    native.define_singleton_method(
        "notification_handle_new",
        function!(notification_handle_new, 2),
    )?;
    native.define_singleton_method("check_bundle", function!(check_bundle, 0))?;
    native.define_singleton_method("request_auth", function!(request_auth, 0))?;
    native.define_singleton_method("request_auth_blocking", function!(request_auth_blocking, 0))?;
    native.define_singleton_method(
        "get_notification_settings",
        function!(get_notification_settings, 0),
    )?;
    native.define_singleton_method(
        "get_notification_settings_blocking",
        function!(get_notification_settings_blocking, 0),
    )?;
    native.define_singleton_method("un_set_application", function!(set_application, 1))?;
    native.define_singleton_method(
        "get_bundle_identifier_or_default",
        function!(get_bundle_identifier_or_default, 1),
    )?;
    native.define_singleton_method(
        "interruption_level_from_urgency",
        function!(interruption_level_from_urgency, 1),
    )?;
    native.define_singleton_method(
        "interruption_level_debug",
        function!(interruption_level_debug, 1),
    )?;
    native.define_singleton_method(
        "authorization_status_debug",
        function!(authorization_status_debug, 1),
    )?;
    native.define_singleton_method(
        "notification_setting_status_debug",
        function!(notification_setting_status_debug, 1),
    )?;
    native.define_singleton_method(
        "notification_settings_debug",
        function!(notification_settings_debug, 1),
    )?;
    native.define_singleton_method("un_error_debug", function!(mac_os_error_debug, 1))?;
    native.define_singleton_method("un_error_message", function!(mac_os_error_message, 1))?;
    Ok(())
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2017 Hendrik Sollich
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: mac-usernotifications 0.3.1's error and settings
//   variants and their Display and derived Debug texts (src/error.rs:1-20,
//   src/settings.rs:1-84, src/interrupt.rs:7-20), which these tests pin

#[cfg(test)]
mod tests {
    use super::{mac_os_error_named, settings_names, swapped_outside_bundle};
    use notify_rust::error::MacOsError;

    #[test]
    fn each_error_variant_keeps_its_display_and_debug_text() {
        let cases = [
            (
                "NoBundleIdentifier",
                "No bundle identifier found. UNUserNotificationCenter requires a valid .app bundle.",
                "NoBundleIdentifier",
            ),
            (
                "NotificationRejected",
                "macOS rejected the notification request",
                "NotificationRejected",
            ),
            (
                "ResponseDeliveryInterupted",
                "Response delivery was interrupted",
                "ResponseDeliveryInterupted(Canceled)",
            ),
            (
                "MainThreadNotRunning",
                "Mainthread not running",
                "MainThreadNotRunning",
            ),
        ];
        for (name, display, debug) in cases {
            let failure = mac_os_error_named(name).expect(name);
            assert_eq!(failure.to_string(), display);
            assert_eq!(format!("{failure:?}"), debug);
        }
        assert!(mac_os_error_named("MacOsError").is_none());
        assert_eq!(
            mac_os_error_named("MainThreadNotRunning"),
            Some(MacOsError::MainThreadNotRunning)
        );
    }

    #[test]
    fn nothing_is_refused_before_set_application() {
        assert!(!swapped_outside_bundle());
    }

    #[test]
    fn settings_debug_as_mac_usernotifications_derives() {
        use mac_usernotifications::{
            AuthorizationStatus, NotificationSettingStatus, NotificationSettings,
        };

        let settings = NotificationSettings {
            authorization_status: AuthorizationStatus::Denied,
            alert_enabled: NotificationSettingStatus::Enabled,
            badge_enabled: NotificationSettingStatus::NotSupported,
            sound_enabled: NotificationSettingStatus::Enabled,
            lock_screen_enabled: NotificationSettingStatus::Disabled,
            notification_center_enabled: NotificationSettingStatus::Unknown,
        };
        assert_eq!(
            settings_names(settings),
            [
                "Denied",
                "Enabled",
                "NotSupported",
                "Enabled",
                "Disabled",
                "Unknown"
            ]
        );
        assert_eq!(
            format!("{settings:?}"),
            "NotificationSettings { authorization_status: Denied, alert_enabled: Enabled, \
             badge_enabled: NotSupported, sound_enabled: Enabled, lock_screen_enabled: Disabled, \
             notification_center_enabled: Unknown }"
        );
    }
}

// SPDX-SnippetEnd
