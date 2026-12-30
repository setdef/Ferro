// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What macOS has with `preview-macos-un`, as Ruby reaches it: the
//! `UNUserNotificationCenter` handle's methods, the setters and schedules of
//! the builder, the authorization and settings functions, and
//! mac-notification-sys's two application functions, which notify-rust
//! deprecates there.

use ferro_notify_rust_dylib::ferro_notify_rust_core::un_values::{
    mac_os_error_named, settings_names,
};
use ferro_notify_rust_dylib::notification::change;
use ferro_notify_rust_dylib::notify_rust::{self, InterruptionLevel, NsNotificationExt, Urgency};
use ferro_notify_rust_dylib::schedule::time_at;
use ferro_notify_rust_dylib::{
    mac_usernotifications, parts, platform, Handle, Holds, Notification,
};
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RString, Ruby,
    Symbol, TryConvert, TypedData, Value,
};

/// `Native.notification_handle_new`: sends a copy of the notification at once.
/// The handle is an instance of `class`, as `Class#new` makes one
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

/// `#native_show_async`.
pub fn show_async<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Handle, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::show_async(ruby, &copy)
}

/// `#native_schedule_raw`. The handle reaches it through `Deref`, as it reaches
/// every `&self` method of the notification.
pub fn schedule_raw<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    timestamp: f64,
) -> Result<Handle, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::schedule_raw(ruby, &copy, timestamp)
}

/// `#native_schedule`, given the time's seconds since the epoch, which is what
/// notify-rust reads of a chrono `DateTime`.
pub fn schedule<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    seconds: i64,
) -> Result<Handle, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::schedule(ruby, &copy, time_at(ruby, seconds)?)
}

/// `Native.interruption_level_from_urgency`: `From<Urgency> for
/// InterruptionLevel` (`unusernotifications.rs:195-203`), given the
/// `Urgency`'s name, answering the level's name.
fn interruption_level_from_urgency(ruby: &Ruby, name: Value) -> Result<Symbol, Error> {
    let level = InterruptionLevel::from(parts::urgency_from_ruby(ruby, name)?);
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
    change(ruby, rb_self, |notification| {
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
        let urgency: Urgency = parts::urgency_from_ruby(ruby, name)?;
        change(ruby, rb_self, |notification| {
            notification.urgency(urgency);
        })
    } else {
        let level = interruption_level_from_ruby(ruby, Symbol::try_convert(name)?)?;
        change(ruby, rb_self, |notification| {
            notification.urgency(level);
        })
    }
}

/// `#native_id`: `id(impl Into<NotificationId>)` (`src/notification.rs:502-512`),
/// given a `NotificationId`'s tag.
pub fn id<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, tag: RArray) -> Result<(), Error> {
    let id = parts::notification_id_from_ruby(ruby, tag)?;
    change(ruby, rb_self, |notification| {
        notification.id(id);
    })
}

/// The builder methods UN gives every holder of a notification, since the
/// handle dereferences to its notification: `show_async`, the
/// interruption level, `urgency`, `id`, which replaces `id(u32)`
/// (`src/notification.rs:489-512`), and the macOS methods `schedule`,
/// `schedule_raw`, `reply`, and `NsNotificationExt`'s two.
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {{
        let class: magnus::RClass = $class;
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
    change(ruby, rb_self, move |notification| {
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
    change(ruby, rb_self, move |notification| {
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
    change(ruby, rb_self, move |notification| {
        notification.actions_label(&label);
    })
}

// The handle's methods

/// `#native_un_handle_id`, as its tag, `[:Mac, identifier]`.
fn handle_id(ruby: &Ruby, rb_self: &Handle) -> Result<RArray, Error> {
    Ok(parts::notification_id_to_ruby(ruby, &rb_self.id(ruby)?))
}

/// `#native_update`. notify-rust's takes `&mut self`, as the setters do, so a
/// frozen handle refuses it.
fn handle_update(ruby: &Ruby, rb_self: Obj<Handle>) -> Result<(), Error> {
    rb_self.check_frozen()?;
    rb_self.update(ruby)
}

/// `#native_update_async`, which a frozen handle refuses as `#native_update`.
fn handle_update_async(ruby: &Ruby, rb_self: Obj<Handle>) -> Result<(), Error> {
    rb_self.check_frozen()?;
    rb_self.update_async(ruby)
}

/// `#native_close`.
fn handle_close(ruby: &Ruby, rb_self: &Handle) -> Result<(), Error> {
    rb_self.close(ruby)
}

/// `#native_close_async`.
fn handle_close_async(ruby: &Ruby, rb_self: &Handle) -> Result<(), Error> {
    rb_self.close_async(ruby)
}

// The module functions

/// `Native.check_bundle`: `nil`, or raises the error.
fn check_bundle(ruby: &Ruby) -> Result<(), Error> {
    platform::check_bundle(ruby)
}

/// [`settings_names`] as the Symbols a settings tag holds.
fn settings_tag(ruby: &Ruby, settings: mac_usernotifications::NotificationSettings) -> RArray {
    let names = settings_names(settings);
    ruby.ary_from_iter(names.iter().map(|name| ruby.to_symbol(name)))
}

/// `Native.request_auth_blocking`.
fn request_auth_blocking(ruby: &Ruby) -> Result<bool, Error> {
    platform::request_auth_blocking(ruby)
}

/// `Native.request_auth`.
fn request_auth(ruby: &Ruby) -> Result<bool, Error> {
    platform::request_auth(ruby)
}

/// `Native.get_notification_settings_blocking`.
fn get_notification_settings_blocking(ruby: &Ruby) -> Result<RArray, Error> {
    let settings = platform::get_notification_settings_blocking(ruby)?;
    Ok(settings_tag(ruby, settings))
}

/// `Native.get_notification_settings`.
fn get_notification_settings(ruby: &Ruby) -> Result<RArray, Error> {
    let settings = platform::get_notification_settings(ruby)?;
    Ok(settings_tag(ruby, settings))
}

/// `Native.un_set_application`.
fn set_application(ruby: &Ruby, bundle_ident: RString) -> Result<(), Error> {
    platform::set_application(ruby, &bundle_ident.to_string()?)
}

/// `Native.get_bundle_identifier_or_default`.
fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: RString) -> Result<String, Error> {
    platform::get_bundle_identifier_or_default(ruby, &app_name.to_string()?)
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
    let handle = crate::handle::define(ruby, notify_rust)?;
    crate::notification::define_builder!(handle, Handle);
    handle.define_private_method("native_un_handle_id", method!(handle_id, 0))?;
    handle.define_private_method("native_update", method!(handle_update, 0))?;
    handle.define_private_method("native_update_async", method!(handle_update_async, 0))?;
    handle.define_private_method("native_close", method!(handle_close, 0))?;
    handle.define_private_method("native_close_async", method!(handle_close_async, 0))?;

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
