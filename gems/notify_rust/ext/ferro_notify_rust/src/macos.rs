// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for macOS without `preview-macos-un`: the
//! `NSUserNotificationCenter` handle, scheduling, and mac-notification-sys's
//! two application functions (`gems/notify_rust/docs/contributors/design.md`,
//! "macOS sends when the handle drops" and "Why no other gem may link
//! notify-rust").
//!
//! mac-notification-sys waits on the main thread's run loop or a condition
//! variable that nothing outside it can signal (mac-notification-sys 0.6.15
//! `objc/notify.m:161-238`). A send that does not wait for the person runs
//! with the GVL released and no unblocking function, and lasts about two
//! seconds at most (`:5`, `:161-180`). The handle's waits for the person
//! run on a thread of the gem's, which an interrupt does not wait for
//! (`wait_thread.rs`; `gems/notify_rust/docs/contributors/design.md`, "A
//! wait for the person on macOS and Windows").

use std::sync::{Mutex, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RString, Ruby,
    Symbol, TypedData, Value,
};
use notify_rust::NotificationResponse;

use crate::notification::{Holds, Notification};
use crate::slot::Slot;
use crate::{error, gvl, panic_of, values, wait_thread};

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "macos";

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on macOS
/// (`src/macos/nsusernotifications.rs:5-12`). It holds notify-rust's handle
/// until a wait or the end of `show` takes it, as notify-rust's waits take
/// `self` (`:32`, `:73`, `:113`) and Rust drops a handle at the end of its
/// scope; then every call raises `IOError` naming the call that took it
/// (`gems/notify_rust/docs/contributors/design.md`, "Consumed handles";
/// `docs/contributors/design/translation.md`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle(Mutex<Slot<notify_rust::NotificationHandle>>);

impl Handle {
    const fn new(handle: notify_rust::NotificationHandle) -> Self {
        Self(Mutex::new(Slot::Live(handle)))
    }

    fn slot(&self) -> std::sync::MutexGuard<'_, Slot<notify_rust::NotificationHandle>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Takes notify-rust's handle out for the wait `by` and runs `work` on
    /// it on a thread of the gem's, waiting for it with the GVL released in
    /// a wait an interrupt ends (`wait_thread.rs`); raises `IOError` if a
    /// consuming call already took it.
    fn consume<T: Send + 'static>(
        ruby: &Ruby,
        rb_self: &Self,
        by: &'static str,
        work: impl FnOnce(notify_rust::NotificationHandle) -> T + Send + 'static,
    ) -> Result<T, Error> {
        let taken = rb_self.slot().take(by);
        let handle = taken.map_err(|earlier| error::consumed(ruby, earlier))?;
        wait_thread::run(ruby, move || work(handle))?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// `#native_release`: at the end of `show`, drops notify-rust's handle,
    /// which sends the notification (`nsusernotifications.rs:142-162`),
    /// unless a wait has taken it; a drop does nothing to a handle moved
    /// away before.
    fn release(ruby: &Ruby, rb_self: &Self, by: Symbol) -> Result<(), Error> {
        let Some(handle) = rb_self.slot().release(error::scope_of(ruby, by)?) else {
            return Ok(());
        };
        gvl::without_gvl(ruby, || drop(handle))?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
    }

    /// `#native_debug`: notify-rust's derived `Debug`
    /// (`nsusernotifications.rs:9`), which shows the notification the
    /// handle holds, `None` once one was sent.
    fn debug(ruby: &Ruby, rb_self: &Self) -> Result<String, Error> {
        let text = rb_self.slot().get_mut().map(|handle| format!("{handle:?}"));
        text.map_err(|by| error::consumed(ruby, by))
    }

    /// `#native_wait_for_action` (`nsusernotifications.rs:23-62`).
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

    /// `#native_wait_for_response` (`nsusernotifications.rs:64-106`).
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

    /// `#native_on_close` (`nsusernotifications.rs:108-139`).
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

/// A handle the garbage collector frees while it still holds a
/// notification (an interrupt between `show` and its block's `ensure` can
/// leave one) drops notify-rust's handle on a thread of its own: the drop
/// sends the notification (`nsusernotifications.rs:142-162`) and waits up
/// to about two seconds, which must not happen inside the collector with
/// the GVL held. A process that exits first may never send it.
impl Drop for Handle {
    fn drop(&mut self) {
        let held = self
            .0
            .get_mut()
            .unwrap_or_else(PoisonError::into_inner)
            .release("the garbage collector");
        if let Some(handle) = held {
            std::thread::spawn(move || drop(handle));
        }
    }
}

/// Sends `operation`'s handle-returning call with the GVL released.
fn shown(
    ruby: &Ruby,
    operation: impl FnOnce() -> notify_rust::error::Result<notify_rust::NotificationHandle>,
) -> Result<Obj<Handle>, Error> {
    match gvl::without_gvl(ruby, operation)? {
        Ok(Ok(handle)) => Ok(ruby.obj_wrap(Handle::new(handle))),
        Ok(Err(failure)) => Err(error::notify_error(ruby, &failure)),
        Err(payload) => Err(error::panicked(ruby, &panic_of(&payload))),
    }
}

/// `#native_show` (`src/notification.rs:567-572`): a handle holding a copy;
/// nothing is sent yet.
pub fn show<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    shown(ruby, || copy.show())
}

/// `Native.notification_handle_new` (`nsusernotifications.rs:14-20`): a
/// handle holding a copy of the notification, as `show` makes
/// (`:268-273`); nothing is sent yet. The handle is an instance of `class`,
/// as `Class#new` makes one (`Ruby::obj_wrap_as`).
fn notification_handle_new(
    ruby: &Ruby,
    class: RClass,
    notification: Obj<Notification>,
) -> Result<Obj<Handle>, Error> {
    crate::require_class::<Handle>(ruby, class)?;
    let copy = notification.copy(ruby)?;
    let outcome = crate::capture(move || notify_rust::NotificationHandle::new(copy));
    Ok(ruby.obj_wrap_as(Handle::new(crate::settle(ruby, outcome)?), class))
}

/// `#native_schedule_raw` (`src/notification.rs:530-537`).
fn schedule_raw(
    ruby: &Ruby,
    rb_self: Obj<Notification>,
    timestamp: f64,
) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.copy(ruby)?;
    shown(ruby, || copy.schedule_raw(timestamp))
}

/// `#native_schedule` (`src/notification.rs:521-528`), given the time's
/// seconds since the epoch, which is what notify-rust reads of a chrono
/// `DateTime` (`gems/notify_rust/docs/contributors/design.md`, "Conversions").
fn schedule(ruby: &Ruby, rb_self: Obj<Notification>, seconds: i64) -> Result<Obj<Handle>, Error> {
    let copy = rb_self.copy(ruby)?;
    let Some(time) = chrono::DateTime::from_timestamp(seconds, 0) else {
        return Err(Error::new(
            ruby.exception_range_error(),
            "time out of range for a chrono DateTime",
        ));
    };
    shown(ruby, || copy.schedule(time))
}

/// The macOS builder methods: only `show`; macOS has no `hint` or
/// `urgency` without `preview-macos-un` (`src/notification.rs:331`, `:415`,
/// `:455`).
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {{
        let class: magnus::RClass = $class;
        class.define_private_method(
            "native_show",
            magnus::method!($crate::platform::show::<$holder>, 0),
        )?;
    }};
}
pub(crate) use define_builder;

/// `#native_reply` (`src/notification.rs:239-254`).
fn reply(ruby: &Ruby, rb_self: Obj<Notification>, placeholder: String) -> Result<(), Error> {
    crate::notification::plain_set(ruby, rb_self, move |notification| {
        notification.reply(&placeholder);
    })
}

/// `#native_close_button`: `NsNotificationExt::close_button`
/// (`src/macos/ns_ext.rs:22-25`, `:34-37`).
fn close_button(ruby: &Ruby, rb_self: Obj<Notification>, label: String) -> Result<(), Error> {
    use notify_rust::NsNotificationExt;

    crate::notification::plain_set(ruby, rb_self, move |notification| {
        notification.close_button(&label);
    })
}

/// `#native_actions_label`: `NsNotificationExt::actions_label`
/// (`src/macos/ns_ext.rs:27-30`, `:39-42`).
fn actions_label(ruby: &Ruby, rb_self: Obj<Notification>, label: String) -> Result<(), Error> {
    use notify_rust::NsNotificationExt;

    crate::notification::plain_set(ruby, rb_self, move |notification| {
        notification.actions_label(&label);
    })
}

/// The methods only macOS's `Notification` has: `schedule` and
/// `schedule_raw`, `reply`, and `NsNotificationExt`'s two, which notify-rust
/// implements for `Notification` alone (`src/macos/ns_ext.rs:33`). The
/// macOS handle does not dereference to the notification.
pub fn define_notification(_ruby: &Ruby, class: RClass) -> Result<(), Error> {
    class.define_private_method("native_schedule_raw", method!(schedule_raw, 1))?;
    class.define_private_method("native_schedule", method!(schedule, 1))?;
    class.define_private_method("native_reply", method!(reply, 1))?;
    class.define_private_method("native_close_button", method!(close_button, 1))?;
    class.define_private_method("native_actions_label", method!(actions_label, 1))?;
    Ok(())
}

/// `Native.set_application` (mac-notification-sys `src/lib.rs:146-158`): `nil`,
/// or the tag of the mac-notification-sys error it returned, which Ruby raises
/// as `MacOsError` (`gems/notify_rust/docs/contributors/design.md`, "macOS
/// errors").
fn set_application(ruby: &Ruby, bundle_ident: String) -> Result<Option<RArray>, Error> {
    let outcome = crate::capture(move || notify_rust::set_application(&bundle_ident));
    Ok(crate::settle(ruby, outcome)?
        .err()
        .map(|failure| mac_os_error_tag(ruby, &failure)))
}

/// The tag Ruby builds a `MacOsError` from: the variant's name, the inner
/// error's, and the bundle identifier an `ApplicationError` holds
/// (mac-notification-sys 0.6.15 `src/error.rs:9-79`).
fn mac_os_error_tag(ruby: &Ruby, failure: &notify_rust::error::MacOsError) -> RArray {
    use notify_rust::error::MacOsError;

    let (outer, leaf, name) = match failure {
        MacOsError::Application(inner) => {
            let (leaf, name) = application_parts(inner);
            ("Application", leaf, Some(name))
        }
        MacOsError::Notification(inner) => ("Notification", notification_leaf(inner), None),
    };
    let name = name.map_or_else(
        || ruby.qnil().as_value(),
        |name| ruby.str_new(name).as_value(),
    );
    ruby.ary_new_from_values(&[
        ruby.to_symbol(outer).as_value(),
        ruby.to_symbol(leaf).as_value(),
        name,
    ])
}

/// An `ApplicationError`'s variant name and the bundle identifier it holds.
const fn application_parts(error: &notify_rust::error::ApplicationError) -> (&'static str, &str) {
    use notify_rust::error::ApplicationError;

    match error {
        ApplicationError::AlreadySet(name) => ("AlreadySet", name.as_str()),
        ApplicationError::CouldNotSet(name) => ("CouldNotSet", name.as_str()),
    }
}

/// A `NotificationError`'s variant name.
const fn notification_leaf(error: &notify_rust::error::NotificationError) -> &'static str {
    use notify_rust::error::NotificationError;

    match error {
        NotificationError::ScheduleInThePast => "ScheduleInThePast",
        NotificationError::UnableToSchedule => "UnableToSchedule",
        NotificationError::UnableToDeliver => "UnableToDeliver",
    }
}

/// The mac-notification-sys error a Ruby `MacOsError`, `ApplicationError`,
/// or `NotificationError` stands for, as its `Debug` text: `outer` names
/// the `MacOsError` variant, or is `None` for an inner error alone. `None`
/// for a name mac-notification-sys has no variant of, such as the base
/// classes'.
fn mac_os_error_text(outer: Option<&str>, leaf: &str, name: Option<&str>) -> Option<String> {
    use notify_rust::error::{ApplicationError, MacOsError, NotificationError};

    let application = || match leaf {
        "AlreadySet" => Some(ApplicationError::AlreadySet(
            name.unwrap_or_default().to_owned(),
        )),
        "CouldNotSet" => Some(ApplicationError::CouldNotSet(
            name.unwrap_or_default().to_owned(),
        )),
        _ => None,
    };
    let notification = || match leaf {
        "ScheduleInThePast" => Some(NotificationError::ScheduleInThePast),
        "UnableToSchedule" => Some(NotificationError::UnableToSchedule),
        "UnableToDeliver" => Some(NotificationError::UnableToDeliver),
        _ => None,
    };
    match outer {
        Some("Application") => application().map(|inner| format!("{:?}", MacOsError::from(inner))),
        Some("Notification") => {
            notification().map(|inner| format!("{:?}", MacOsError::from(inner)))
        }
        Some(_) => None,
        None => application()
            .map(|inner| format!("{inner:?}"))
            .or_else(|| notification().map(|inner| format!("{inner:?}"))),
    }
}

/// `Native.mac_os_error_debug`: the `Debug` text `mac_os_error_text`
/// builds, from the tag Ruby's `MacOsError.tag_of` makes.
fn mac_os_error_debug(
    outer: Option<Symbol>,
    leaf: Symbol,
    name: Option<RString>,
) -> Result<Option<String>, Error> {
    let outer = outer.map(Symbol::name).transpose()?;
    let name = name.map(RString::to_string).transpose()?;
    Ok(mac_os_error_text(
        outer.as_deref(),
        &leaf.name()?,
        name.as_deref(),
    ))
}

/// `Native.get_bundle_identifier_or_default` (mac-notification-sys
/// `src/lib.rs:119-123`). It runs `AppleScript`, so the GVL is released.
fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: String) -> Result<String, Error> {
    gvl::without_gvl(ruby, move || {
        notify_rust::get_bundle_identifier_or_default(&app_name)
    })?
    .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}

/// Defines the macOS classes and functions.
pub fn define(ruby: &Ruby, notify_rust: RModule, native: RModule) -> Result<(), Error> {
    let handle = notify_rust.define_class("NotificationHandle", ruby.class_object())?;
    handle.undef_default_alloc_func();
    let _ = <Handle as TypedData>::class(ruby);
    handle.define_private_method("native_release", method!(Handle::release, 1))?;
    handle.define_private_method("native_debug", method!(Handle::debug, 0))?;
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
    native.define_singleton_method("set_application", function!(set_application, 1))?;
    native.define_singleton_method("mac_os_error_debug", function!(mac_os_error_debug, 3))?;
    native.define_singleton_method(
        "get_bundle_identifier_or_default",
        function!(get_bundle_identifier_or_default, 1),
    )?;
    Ok(())
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Felix Döring <development@felixdoering.com>, Hendrik Sollich <hendrik@hoodie.de>
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: mac-notification-sys 0.6.15's error variants and
//   their derived Debug texts (src/error.rs:9-79), which these tests pin

#[cfg(test)]
mod tests {
    use super::{application_parts, mac_os_error_text, notification_leaf};
    use notify_rust::error::{ApplicationError, NotificationError};

    #[test]
    fn set_applications_errors_keep_their_name_as_it_is() {
        let quoted = ApplicationError::CouldNotSet("it's".into());
        assert_eq!(application_parts(&quoted), ("CouldNotSet", "it's"));
        assert_eq!(
            application_parts(&ApplicationError::AlreadySet("a.b".into())),
            ("AlreadySet", "a.b")
        );
    }

    #[test]
    fn each_notification_error_keeps_its_own_name() {
        assert_eq!(
            notification_leaf(&NotificationError::ScheduleInThePast),
            "ScheduleInThePast"
        );
        assert_eq!(
            notification_leaf(&NotificationError::UnableToSchedule),
            "UnableToSchedule"
        );
        assert_eq!(
            notification_leaf(&NotificationError::UnableToDeliver),
            "UnableToDeliver"
        );
    }

    #[test]
    fn each_error_debugs_as_mac_notification_sys_derives() {
        let text = mac_os_error_text;
        assert_eq!(
            text(Some("Application"), "AlreadySet", Some("a.b")).as_deref(),
            Some(r#"Application(AlreadySet("a.b"))"#)
        );
        assert_eq!(
            text(Some("Notification"), "ScheduleInThePast", None).as_deref(),
            Some("Notification(ScheduleInThePast)")
        );
        assert_eq!(
            text(None, "CouldNotSet", Some("it's")).as_deref(),
            Some(r#"CouldNotSet("it's")"#)
        );
        assert_eq!(
            text(None, "UnableToSchedule", None).as_deref(),
            Some("UnableToSchedule")
        );
        assert_eq!(
            text(None, "UnableToDeliver", None).as_deref(),
            Some("UnableToDeliver")
        );
        assert_eq!(text(Some("MacOsError"), "NilClass", None), None);
        assert_eq!(text(None, "ApplicationError", Some("x")), None);
        assert_eq!(text(Some("Application"), "UnableToDeliver", None), None);
    }
}

// SPDX-SnippetEnd
