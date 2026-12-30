// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What only macOS without `preview-macos-un` has: `NotificationHandle.new`,
//! scheduling, `reply`, `NsNotificationExt`'s setters, and
//! mac-notification-sys's two application functions.

use ferro_notify_rust_dylib::ferro_notify_rust_core::mac_os_error::mac_os_error_text;
use ferro_notify_rust_dylib::notification::change;
use ferro_notify_rust_dylib::notify_rust::NsNotificationExt;
use ferro_notify_rust_dylib::schedule::time_at;
use ferro_notify_rust_dylib::{platform, Handle, Notification};
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RClass, RModule, RString, Ruby, Symbol,
};

/// `Native.notification_handle_new`: a handle that holds a copy of the
/// notification, an instance of `class`, as `Class#new` makes one
/// (`Ruby::obj_wrap_as`).
fn notification_handle_new(
    ruby: &Ruby,
    class: RClass,
    notification: &Notification,
) -> Result<Obj<Handle>, Error> {
    crate::require_class::<Handle>(ruby, class)?;
    let handle = Handle::of(ruby, notification.copy(ruby)?)?;
    Ok(ruby.obj_wrap_as(handle, class))
}

/// `#native_schedule_raw`.
fn schedule_raw(ruby: &Ruby, rb_self: &Notification, timestamp: f64) -> Result<Handle, Error> {
    Handle::schedule_raw(ruby, &rb_self.copy(ruby)?, timestamp)
}

/// `#native_schedule`, given the time's seconds since the epoch, which is what
/// notify-rust reads of a chrono `DateTime`.
fn schedule(ruby: &Ruby, rb_self: &Notification, seconds: i64) -> Result<Handle, Error> {
    let copy = rb_self.copy(ruby)?;
    Handle::schedule(ruby, &copy, time_at(ruby, seconds)?)
}

/// The builder methods this build adds: none, since macOS has no `hint` or
/// `urgency` without `preview-macos-un` (`src/notification.rs:331`, `:415`,
/// `:455`).
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {};
}
pub(crate) use define_builder;

/// `#native_reply` (`src/notification.rs:239-254`).
fn reply(ruby: &Ruby, rb_self: Obj<Notification>, placeholder: String) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.reply(&placeholder);
    })
}

/// `#native_close_button`: `NsNotificationExt::close_button`
/// (`src/macos/ns_ext.rs:22-25`, `:34-37`).
fn close_button(ruby: &Ruby, rb_self: Obj<Notification>, label: String) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.close_button(&label);
    })
}

/// `#native_actions_label`: `NsNotificationExt::actions_label`
/// (`src/macos/ns_ext.rs:27-30`, `:39-42`).
fn actions_label(ruby: &Ruby, rb_self: Obj<Notification>, label: String) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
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

/// `Native.set_application`.
fn set_application(ruby: &Ruby, bundle_ident: RString) -> Result<(), Error> {
    platform::set_application(ruby, &bundle_ident.to_string()?)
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

/// `Native.get_bundle_identifier_or_default`.
fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: RString) -> Result<String, Error> {
    platform::get_bundle_identifier_or_default(ruby, &app_name.to_string()?)
}

/// Defines the macOS classes and functions.
pub fn define(ruby: &Ruby, notify_rust: RModule, native: RModule) -> Result<(), Error> {
    crate::handle::define(ruby, notify_rust)?;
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
