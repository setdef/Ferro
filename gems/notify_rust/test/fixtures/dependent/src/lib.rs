// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/dependent_extension.rb` builds. Ruby calls
//! `Init_dependent` when it loads it, which defines `FerroNotifyRustDependent`
//! with magnus's code. Its functions take and make notify-rust's values as the
//! Ruby objects ferro-notify_rust gives its users, and show notifications and
//! wait on them, all through ferro-notify_rust's library, so the extension
//! imports notify-rust's code from it by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, magnus, and time from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
#[cfg(target_os = "macos")]
use ferro_time_dylib as _;

use std::fmt::Debug;
use std::sync::Arc;

use ferro_notify_rust_dylib::error::raised;
use ferro_notify_rust_dylib::notification::change;
use ferro_notify_rust_dylib::values::ActionAnswer;
use ferro_notify_rust_dylib::{Handle, Notification, RubyValue};
use magnus::{
    function, prelude::*, typed_data::Obj, Error, RClass, RModule, Ruby, TryConvert, TypedData,
    Value,
};
use notify_rust::error::ErrorKind;
use notify_rust::{
    CloseReason, Hint, NotificationId, NotificationResponse, ServerInformation, Timeout, Urgency,
};

/// Evaluates `$body` with `$holder` as the handle or the notification that
/// `$value` is, in a build whose handle dereferences to its notification, and as
/// the notification elsewhere. It asks for the class first, since a conversion
/// to the wrong type raises inside Ruby, which clears the state that
/// `test/test_gvl.rb` makes a call in.
macro_rules! with_holder {
    ($value:expr, |$holder:ident| $body:expr) => {{
        #[cfg(any(not(target_os = "macos"), feature = "preview-macos-un"))]
        if $value.is_kind_of(<Handle as TypedData>::class(&Ruby::get_with($value))) {
            let $holder = Obj::<Handle>::try_convert($value)?;
            return $body;
        }
        let $holder = Obj::<Notification>::try_convert($value)?;
        $body
    }};
}

/// A copy of the notification that `holder`, a Ruby `Notification` or a handle
/// that dereferences to one, has.
fn copy_of(ruby: &Ruby, holder: Value) -> Result<notify_rust::Notification, Error> {
    use ferro_notify_rust_dylib::Holds;

    with_holder!(holder, |holder| holder
        .with_ref(ruby, notify_rust::Notification::finalize))
}

/// What a function does with a type of notify-rust's, chosen by its name.
macro_rules! by_name {
    ($ruby:expr, $name:expr, $call:ident($($argument:expr),*)) => {
        match $name.as_str() {
            "Notification" => $call::<notify_rust::Notification>($($argument),*),
            "Urgency" => $call::<Urgency>($($argument),*),
            "Timeout" => $call::<Timeout>($($argument),*),
            "CloseReason" => $call::<CloseReason>($($argument),*),
            "NotificationResponse" => $call::<NotificationResponse>($($argument),*),
            "ActionResponse" => $call::<ActionAnswer>($($argument),*),
            "NotificationId" => $call::<NotificationId>($($argument),*),
            "Hint" => $call::<Hint>($($argument),*),
            "ServerInformation" => $call::<ServerInformation>($($argument),*),
            "Error" => $call::<Arc<notify_rust::error::Error>>($($argument),*),
            #[cfg(target_os = "linux")]
            "Image" => $call::<notify_rust::Image>($($argument),*),
            #[cfg(target_os = "linux")]
            "DbusStack" => $call::<notify_rust::DbusStack>($($argument),*),
            #[cfg(target_os = "linux")]
            "ImageError" => $call::<Arc<notify_rust::ImageError>>($($argument),*),
            #[cfg(target_os = "macos")]
            "MacOsError" => $call::<notify_rust::error::MacOsError>($($argument),*),
            #[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
            "ApplicationError" => $call::<notify_rust::error::ApplicationError>($($argument),*),
            #[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
            "NotificationError" => $call::<notify_rust::error::NotificationError>($($argument),*),
            #[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
            "InterruptionLevel" => $call::<notify_rust::InterruptionLevel>($($argument),*),
            #[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
            "AuthorizationStatus" => {
                $call::<ferro_notify_rust_dylib::mac_usernotifications::AuthorizationStatus>($($argument),*)
            }
            #[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
            "NotificationSettingStatus" => {
                $call::<ferro_notify_rust_dylib::mac_usernotifications::NotificationSettingStatus>($($argument),*)
            }
            #[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
            "NotificationSettings" => {
                $call::<ferro_notify_rust_dylib::mac_usernotifications::NotificationSettings>($($argument),*)
            }
            _ => Err(Error::new($ruby.exception_arg_error(), $name.clone())),
        }
    };
}

/// `value` as notify-rust's `T`, and that as a Ruby object again.
fn through<T: RubyValue>(ruby: &Ruby, value: Value) -> Result<Value, Error> {
    T::from_ruby(value)?.into_ruby(ruby)
}

/// `value`, whose class in `Ferro::NotifyRust` is `name`, taken as
/// notify-rust's value and made again.
fn pass(ruby: &Ruby, name: String, value: Value) -> Result<Value, Error> {
    by_name!(ruby, name, through(ruby, value))
}

/// notify-rust's `Debug` text of the value `value` stands for.
fn text<T: RubyValue + Debug>(value: Value) -> Result<String, Error> {
    Ok(format!("{:?}", T::from_ruby(value)?))
}

/// What notify-rust's `Debug` writes for `value`, whose class in
/// `Ferro::NotifyRust` is `name`.
fn debug(ruby: &Ruby, name: String, value: Value) -> Result<String, Error> {
    by_name!(ruby, name, text(value))
}

/// Fails with notify-rust's error `name`, as a call into notify-rust fails.
fn fail(ruby: &Ruby, name: String) -> Result<(), Error> {
    let error = match name.as_str() {
        "Parse" => "x"
            .parse::<u32>()
            .map_err(notify_rust::error::Error::from)
            .expect_err("x is no number"),
        "SpecVersion" => ErrorKind::SpecVersion("1".to_owned()).into(),
        "Conversion" => "urgent".parse::<Urgency>().expect_err("urgent is no urgency"),
        "ImplementationMissing" => ErrorKind::ImplementationMissing.into(),
        _ => name.as_str().into(),
    };
    Err(raised(ruby, error))
}

/// A notification this extension made.
fn made(ruby: &Ruby) -> Result<Value, Error> {
    let mut notification = notify_rust::Notification::new();
    notification.summary("made").body("by another gem");
    notification.into_ruby(ruby)
}

/// Sets the summary of the notification `holder` has.
fn set_summary(ruby: &Ruby, holder: Value, summary: String) -> Result<(), Error> {
    with_holder!(holder, |holder| change(ruby, holder, |notification| {
        notification.summary(&summary);
    }))
}

/// Shows the notification `holder` has.
fn show(ruby: &Ruby, holder: Value) -> Result<Handle, Error> {
    Handle::show(ruby, &copy_of(ruby, holder)?)
}

/// What the person did with the notification of `handle`, as
/// `wait_for_action` tells it.
fn wait_for_action(ruby: &Ruby, handle: &Handle) -> Result<Option<String>, Error> {
    handle.wait_for_action(ruby)
}

/// `value` as a Ruby object, or `nil`.
fn or_nil<T: RubyValue>(ruby: &Ruby, value: Option<T>) -> Result<Option<Value>, Error> {
    value.map(|value| value.into_ruby(ruby)).transpose()
}

/// What the person did with the notification of `handle`.
fn wait_for_response(ruby: &Ruby, handle: &Handle) -> Result<Option<Value>, Error> {
    let response = handle.wait_for_response(ruby)?;
    or_nil(ruby, response)
}

/// Why the notification of `handle` closed.
fn on_close(ruby: &Ruby, handle: &Handle) -> Result<Option<Value>, Error> {
    let reason = handle.on_close(ruby)?;
    or_nil(ruby, reason)
}

/// Ends the scope of `handle` that ferro-notify_rust's method `by` made.
fn release(ruby: &Ruby, handle: &Handle, by: magnus::Symbol) -> Result<(), Error> {
    let by = match by.name()?.as_ref() {
        "show" => "Builder#show",
        "show_debug" => "Builder#show_debug",
        _ => "NotificationHandle.new",
    };
    handle.release(ruby, by)
}

/// notify-rust's `Debug` text of `handle`.
fn handle_debug(ruby: &Ruby, handle: &Handle) -> Result<String, Error> {
    handle.debug(ruby)
}

#[cfg(target_os = "linux")]
mod platform {
    use ferro_notify_rust_dylib::platform;

    use super::*;

    #[cfg(feature = "z")]
    fn show_async(ruby: &Ruby, holder: Value) -> Result<Handle, Error> {
        Handle::show_async(ruby, &copy_of(ruby, holder)?)
    }

    #[cfg(feature = "z")]
    fn show_async_at_bus(ruby: &Ruby, holder: Value, bus: String) -> Result<Handle, Error> {
        Handle::show_async_at_bus(ruby, &copy_of(ruby, holder)?, &bus)
    }

    fn show_debug(ruby: &Ruby, holder: Value) -> Result<Handle, Error> {
        holder.check_frozen()?;
        Handle::show_debug(ruby, copy_of(ruby, holder)?)
    }

    #[cfg(feature = "z")]
    fn wait_for_action_async(ruby: &Ruby, handle: &Handle) -> Result<Option<Value>, Error> {
        let response = handle.wait_for_action_async(ruby)?;
        or_nil(ruby, response)
    }

    fn close(ruby: &Ruby, handle: &Handle) -> Result<(), Error> {
        handle.close(ruby)
    }

    #[cfg(feature = "z")]
    fn close_async(ruby: &Ruby, handle: &Handle) -> Result<(), Error> {
        handle.close_async(ruby)
    }

    fn update(ruby: &Ruby, handle: Obj<Handle>) -> Result<(), Error> {
        handle.check_frozen()?;
        handle.update(ruby)
    }

    fn id(ruby: &Ruby, handle: &Handle) -> Result<u32, Error> {
        handle.id(ruby)
    }

    fn get_capabilities(ruby: &Ruby) -> Result<Vec<String>, Error> {
        platform::get_capabilities(ruby)
    }

    fn get_server_information(ruby: &Ruby) -> Result<Value, Error> {
        platform::get_server_information(ruby)?.into_ruby(ruby)
    }

    fn spec_version(ruby: &Ruby) -> Result<(u64, u64), Error> {
        platform::spec_version(ruby)
    }

    fn handle_action(ruby: &Ruby, id: u32) -> Result<Option<Value>, Error> {
        let answer = platform::handle_action(ruby, id)?;
        or_nil(ruby, answer)
    }

    /// An image this extension opened.
    fn open_image(ruby: &Ruby, path: String) -> Result<Value, Error> {
        Ok(platform::Image::open(ruby, path.as_ref())?.into_ruby(ruby))
    }

    pub fn define(module: RModule) -> Result<(), Error> {
        #[cfg(feature = "z")]
        {
            module.define_singleton_method("show_async", function!(show_async, 1))?;
            module.define_singleton_method("show_async_at_bus", function!(show_async_at_bus, 2))?;
            let wait = function!(wait_for_action_async, 1);
            module.define_singleton_method("wait_for_action_async", wait)?;
            module.define_singleton_method("close_async", function!(close_async, 1))?;
        }
        module.define_singleton_method("show_debug", function!(show_debug, 1))?;
        module.define_singleton_method("close", function!(close, 1))?;
        module.define_singleton_method("update", function!(update, 1))?;
        module.define_singleton_method("id", function!(id, 1))?;
        module.define_singleton_method("get_capabilities", function!(get_capabilities, 0))?;
        let information = function!(get_server_information, 0);
        module.define_singleton_method("get_server_information", information)?;
        module.define_singleton_method("spec_version", function!(spec_version, 0))?;
        module.define_singleton_method("handle_action", function!(handle_action, 1))?;
        module.define_singleton_method("open_image", function!(open_image, 1))
    }
}

#[cfg(target_os = "macos")]
mod platform {
    use ferro_notify_rust_dylib::platform;
    use ferro_notify_rust_dylib::schedule::time_at;

    use super::*;

    fn schedule(ruby: &Ruby, holder: Value, seconds: i64) -> Result<Handle, Error> {
        Handle::schedule(ruby, &copy_of(ruby, holder)?, time_at(ruby, seconds)?)
    }

    fn schedule_raw(ruby: &Ruby, holder: Value, timestamp: f64) -> Result<Handle, Error> {
        Handle::schedule_raw(ruby, &copy_of(ruby, holder)?, timestamp)
    }

    /// `NotificationHandle::new`, as an instance of `class`, which Ruby must
    /// have as a handle's class.
    fn handle_new(ruby: &Ruby, class: RClass, notification: Value) -> Result<Obj<Handle>, Error> {
        if !class.is_inherited(<Handle as TypedData>::class(ruby)) {
            return Err(Error::new(ruby.exception_type_error(), "no handle's class"));
        }
        let handle = Handle::of(ruby, notify_rust::Notification::from_ruby(notification)?)?;
        Ok(ruby.obj_wrap_as(handle, class))
    }

    fn set_application(ruby: &Ruby, bundle_ident: String) -> Result<(), Error> {
        platform::set_application(ruby, &bundle_ident)
    }

    fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: String) -> Result<String, Error> {
        platform::get_bundle_identifier_or_default(ruby, &app_name)
    }

    #[cfg(feature = "preview-macos-un")]
    mod un {
        use super::*;

        fn show_async(ruby: &Ruby, holder: Value) -> Result<Handle, Error> {
            Handle::show_async(ruby, &copy_of(ruby, holder)?)
        }

        fn close(ruby: &Ruby, handle: &Handle) -> Result<(), Error> {
            handle.close(ruby)
        }

        fn close_async(ruby: &Ruby, handle: &Handle) -> Result<(), Error> {
            handle.close_async(ruby)
        }

        fn update(ruby: &Ruby, handle: Obj<Handle>) -> Result<(), Error> {
            handle.check_frozen()?;
            handle.update(ruby)
        }

        fn update_async(ruby: &Ruby, handle: Obj<Handle>) -> Result<(), Error> {
            handle.check_frozen()?;
            handle.update_async(ruby)
        }

        fn id(ruby: &Ruby, handle: &Handle) -> Result<Value, Error> {
            handle.id(ruby)?.into_ruby(ruby)
        }

        fn check_bundle(ruby: &Ruby) -> Result<(), Error> {
            platform::check_bundle(ruby)
        }

        fn request_auth(ruby: &Ruby) -> Result<bool, Error> {
            platform::request_auth(ruby)
        }

        fn request_auth_blocking(ruby: &Ruby) -> Result<bool, Error> {
            platform::request_auth_blocking(ruby)
        }

        fn get_notification_settings(ruby: &Ruby) -> Result<Value, Error> {
            platform::get_notification_settings(ruby)?.into_ruby(ruby)
        }

        fn get_notification_settings_blocking(ruby: &Ruby) -> Result<Value, Error> {
            platform::get_notification_settings_blocking(ruby)?.into_ruby(ruby)
        }

        pub fn define(module: RModule) -> Result<(), Error> {
            module.define_singleton_method("show_async", function!(show_async, 1))?;
            module.define_singleton_method("close", function!(close, 1))?;
            module.define_singleton_method("close_async", function!(close_async, 1))?;
            module.define_singleton_method("update", function!(update, 1))?;
            module.define_singleton_method("update_async", function!(update_async, 1))?;
            module.define_singleton_method("id", function!(id, 1))?;
            module.define_singleton_method("check_bundle", function!(check_bundle, 0))?;
            module.define_singleton_method("request_auth", function!(request_auth, 0))?;
            let blocking = function!(request_auth_blocking, 0);
            module.define_singleton_method("request_auth_blocking", blocking)?;
            let settings = function!(get_notification_settings, 0);
            module.define_singleton_method("get_notification_settings", settings)?;
            let blocking = function!(get_notification_settings_blocking, 0);
            module.define_singleton_method("get_notification_settings_blocking", blocking)
        }
    }

    pub fn define(module: RModule) -> Result<(), Error> {
        module.define_singleton_method("schedule", function!(schedule, 2))?;
        module.define_singleton_method("schedule_raw", function!(schedule_raw, 2))?;
        module.define_singleton_method("handle_new", function!(handle_new, 2))?;
        module.define_singleton_method("set_application", function!(set_application, 1))?;
        let identifier = function!(get_bundle_identifier_or_default, 1);
        module.define_singleton_method("get_bundle_identifier_or_default", identifier)?;
        #[cfg(feature = "preview-macos-un")]
        un::define(module)?;
        Ok(())
    }
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable object
    // between Ractors and to be thread-safe (doc/extension.rdoc:2207-2286 at
    // Ruby v4.0.1). This crate has no static, and each function touches only
    // its arguments, through ferro-notify_rust's library, which is Ractor-safe.
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let module = ruby.define_module("FerroNotifyRustDependent")?;
    module.define_singleton_method("pass", function!(pass, 2))?;
    module.define_singleton_method("debug", function!(debug, 2))?;
    module.define_singleton_method("fail", function!(fail, 1))?;
    module.define_singleton_method("made", function!(made, 0))?;
    module.define_singleton_method("set_summary", function!(set_summary, 2))?;
    module.define_singleton_method("show", function!(show, 1))?;
    module.define_singleton_method("wait_for_action", function!(wait_for_action, 1))?;
    module.define_singleton_method("wait_for_response", function!(wait_for_response, 1))?;
    module.define_singleton_method("on_close", function!(on_close, 1))?;
    module.define_singleton_method("release", function!(release, 2))?;
    module.define_singleton_method("handle_debug", function!(handle_debug, 1))?;
    #[cfg(not(windows))]
    platform::define(module)?;
    Ok(())
}
