// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The conversions, both ways, between notify-rust's values and the Ruby
//! objects that stand for them, for another gem's Rust
//! (`gems/notify_rust/docs/contributors/design.md`, "Values in another gem").
//!
//! But for a notification and an image, which the library wraps, each is an
//! object of a class ferro-notify_rust writes in Ruby, so magnus knows no type
//! record for it, and it crosses by the tag that the class gives and takes
//! (`parts.rs`).

use std::sync::Arc;

use ferro_notify_rust_core::failure::rebuilt;
use magnus::{prelude::*, value::ReprValue, Error, IntoValue, RObject, Ruby, TryConvert, Value};
use notify_rust::{
    ActionResponse, CloseReason, Hint, NotificationId, NotificationResponse, ServerInformation,
    Timeout, Urgency,
};

use crate::error::{constant_at, exception_for};
use crate::kept::{CrateError, Kept};
use crate::{parts, Notification};

/// A type of notify-rust's that a Ruby object of ferro-notify_rust's stands
/// for.
pub trait RubyValue: Sized {
    /// The crate's value that `value` stands for, with every field `value`
    /// has. An instance of a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, worded as Ruby words a
    /// wrong argument's.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`, with every field `self` has.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// notify-rust's `ActionResponse` (`src/response.rs:104-116`), owned, since that
/// one borrows its key. `platform::handle_action` answers one on Linux.
#[derive(Clone, Debug)]
pub enum ActionAnswer {
    /// The key of the action the person chose.
    Custom(String),
    /// Why the notification closed.
    Closed(CloseReason),
}

impl ActionAnswer {
    /// The answer as notify-rust's type.
    #[must_use]
    pub fn as_response(&self) -> ActionResponse<'_> {
        match self {
            Self::Custom(key) => ActionResponse::Custom(key),
            Self::Closed(reason) => ActionResponse::Closed(*reason),
        }
    }
}

impl From<&ActionResponse<'_>> for ActionAnswer {
    fn from(response: &ActionResponse<'_>) -> Self {
        match response {
            ActionResponse::Custom(key) => Self::Custom((*key).to_owned()),
            ActionResponse::Closed(reason) => Self::Closed(*reason),
        }
    }
}

/// The class or module at `path` under `Ferro::NotifyRust`, or `TypeError`
/// unless `value` is one of its.
fn check(ruby: &Ruby, value: Value, path: &[&str]) -> Result<Value, Error> {
    let expected = constant_at(ruby, path)?;
    if expected.funcall("===", (value,))? {
        return Ok(expected);
    }
    Err(parts::type_error(
        ruby,
        format!(
            "wrong argument type {} (expected {expected})",
            value.class()
        ),
    ))
}

/// The tag of `value`, one of the class or module at `path`.
fn tag<T: TryConvert>(ruby: &Ruby, value: Value, path: &[&str]) -> Result<T, Error> {
    check(ruby, value, path)?;
    value.funcall("to_native", ())
}

/// The object that the class or module at `path` makes of `tag`.
fn made(ruby: &Ruby, path: &[&str], tag: impl IntoValue) -> Result<Value, Error> {
    constant_at(ruby, path)?.funcall("from_native", (tag,))
}

/// `Notification`, as a copy, which leaves the Ruby object usable, as
/// notify-rust's methods take `&self`.
impl RubyValue for notify_rust::Notification {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, &["Notification"])?;
        <&Notification>::try_convert(value)?.copy(&ruby)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(ruby.obj_wrap(Notification::new(self)).as_value())
    }
}

/// Where Ruby has `Urgency` without the warning that naming it gives on macOS,
/// where notify-rust deprecates its export
/// (`lib/ferro/notify_rust/apple_ns.rb`).
const URGENCY: &[&str] = &["Hint", "URGENCY"];

impl RubyValue for Urgency {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::urgency_from_ruby(&ruby, tag(&ruby, value, URGENCY)?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        made(ruby, URGENCY, parts::urgency_to_ruby(ruby, self))
    }
}

impl RubyValue for Timeout {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::timeout_from_ruby(&ruby, tag(&ruby, value, &["Timeout"])?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        made(ruby, &["Timeout"], parts::timeout_to_ruby(ruby, self))
    }
}

impl RubyValue for CloseReason {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::close_reason_from_ruby(&ruby, tag(&ruby, value, &["CloseReason"])?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let tag = parts::close_reason_to_ruby(ruby, self);
        made(ruby, &["CloseReason"], tag)
    }
}

impl RubyValue for NotificationResponse {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::response_from_ruby(&ruby, tag(&ruby, value, &["NotificationResponse"])?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let tag = parts::response_to_ruby(ruby, &self);
        made(ruby, &["NotificationResponse"], tag)
    }
}

/// `ActionResponse`.
impl RubyValue for ActionAnswer {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::action_answer_from_ruby(&ruby, tag(&ruby, value, &["ActionResponse"])?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let tag = parts::action_response_to_ruby(ruby, &self.as_response());
        made(ruby, &["ActionResponse"], tag)
    }
}

impl RubyValue for NotificationId {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::notification_id_from_ruby(&ruby, tag(&ruby, value, &["NotificationId"])?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let class = |variant| constant_at(ruby, &["NotificationId", variant]);
        match self {
            Self::Xdg(number) => class("Xdg")?.funcall("new", (number,)),
            Self::Mac(text) => class("Mac")?.funcall("new", (text,)),
        }
    }
}

impl RubyValue for Hint {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        parts::hint_from_ruby(&ruby, tag(&ruby, value, &["Hint"])?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        made(ruby, &["Hint"], parts::hint_to_ruby(ruby, &self))
    }
}

/// `ServerInformation`, by its four fields (`src/lib.rs:246-257`).
impl RubyValue for ServerInformation {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        check(&Ruby::get_with(value), value, &["ServerInformation"])?;
        Ok(Self {
            name: value.funcall("name", ())?,
            vendor: value.funcall("vendor", ())?,
            version: value.funcall("version", ())?,
            spec_version: value.funcall("spec_version", ())?,
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let fields = (self.name, self.vendor, self.version, self.spec_version);
        constant_at(ruby, &["ServerInformation"])?.funcall("new", fields)
    }
}

/// The `TypeError` for an exception that stands for none of the crate's
/// errors: one that Ruby code made of a class whose variant holds another
/// crate's error, or the base class, which the gem raises for a panic.
fn no_error(ruby: &Ruby, exception: Value) -> Error {
    parts::type_error(
        ruby,
        format!("{} holds none of notify-rust's errors", exception.class()),
    )
}

/// `Error`, which has no `Clone`, so Ruby's exception and Rust share it.
///
/// An exception that notify-rust's error raised keeps that error. One that Ruby
/// code made, or Marshal loaded, stands for the error its class and text make,
/// where the variant holds text alone, and for none otherwise.
impl RubyValue for Arc<notify_rust::error::Error> {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, &["Error"])?;
        if let Some(CrateError::Notify(error)) = Kept::by(value)? {
            return Ok(error);
        }
        for variant in ["Msg", "SpecVersion", "Conversion", "ImplementationMissing"] {
            if !constant_at(&ruby, &["Error", variant])?.funcall::<_, _, bool>("===", (value,))? {
                continue;
            }
            // A `Conversion` keeps its reason apart from the prefix its message
            // adds (`lib/ferro/notify_rust/error.rb`).
            let text = if variant == "Conversion" {
                RObject::try_convert(value)?.ivar_get("@conversion")?
            } else {
                value.funcall("message", ())?
            };
            return rebuilt(variant, Some(text))
                .map(Self::new)
                .ok_or_else(|| no_error(&ruby, value));
        }
        Err(no_error(&ruby, value))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        exception_for(ruby, self).map(ReprValue::as_value)
    }
}

/// What notify-rust compiles for its XDG platforms alone.
#[cfg(all(unix, not(target_os = "macos")))]
mod xdg {
    use std::sync::Arc;

    use magnus::{prelude::*, value::ReprValue, Error, RObject, Ruby, Symbol, TryConvert, Value};
    use notify_rust::{DbusStack, ImageError};

    use super::{check, constant_at, no_error, RubyValue};
    use crate::kept::{CrateError, Kept};
    use crate::platform::{image_exception, Image};

    /// `Image`, as a copy.
    impl RubyValue for notify_rust::Image {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            check(&Ruby::get_with(value), value, &["Image"])?;
            Ok(<&Image>::try_convert(value)?.inner().clone())
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            Ok(Image::new(self).into_ruby(ruby))
        }
    }

    /// `DbusStack`, by its variant's name (`src/xdg/mod.rs:402-408`).
    impl RubyValue for DbusStack {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            check(&Ruby::get_with(value), value, &["DbusStack"])?;
            let name: Symbol = RObject::try_convert(value)?.ivar_get("@name")?;
            Ok(if name.name()? == "Dbus" {
                Self::Dbus
            } else {
                Self::Zbus
            })
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            constant_at(ruby, &["DbusStack", &format!("{self:?}")])
        }
    }

    /// `ImageError`, which Ruby and Rust share as they share an `Error`.
    impl RubyValue for Arc<ImageError> {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            check(&ruby, value, &["ImageError"])?;
            if let Some(CrateError::Image(error)) = Kept::by(value)? {
                return Ok(error);
            }
            for error in [
                ImageError::TooBig,
                ImageError::WrongDataSize,
                ImageError::CantConvert,
            ] {
                let class = constant_at(&ruby, &["ImageError", &format!("{error:?}")])?;
                if class.funcall("===", (value,))? {
                    return Ok(Self::new(error));
                }
            }
            Err(no_error(&ruby, value))
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            image_exception(ruby, self).map(ReprValue::as_value)
        }
    }
}

/// mac-notification-sys's three error types, which notify-rust exports without
/// `preview-macos-un`, each by its variant and the bundle identifier it holds.
#[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
mod ns {
    use std::borrow::Cow;

    use ferro_notify_rust_core::mac_os_error::{
        application_error, application_parts, mac_os_error, notification_error, notification_leaf,
    };
    use magnus::{value::ReprValue, Error, Ruby, Symbol, Value};
    use notify_rust::error::{ApplicationError, MacOsError, NotificationError};

    use super::{check, constant_at, no_error, RubyValue};
    use crate::platform::mac_os_exception;

    /// The names of the variant of `MacOsError`, of the inner error's variant,
    /// and of the application, that the Ruby `error` holds.
    fn names(ruby: &Ruby, error: Value) -> Result<(String, String, String), Error> {
        let (outer, leaf, name): (Option<Symbol>, Symbol, Option<String>) =
            constant_at(ruby, &["MacOsError"])?.funcall("tag_of", (error,))?;
        let outer = outer.map(|outer| outer.name().map(Cow::into_owned));
        Ok((
            outer.transpose()?.unwrap_or_default(),
            leaf.name()?.into_owned(),
            name.unwrap_or_default(),
        ))
    }

    impl RubyValue for MacOsError {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            check(&ruby, value, &["MacOsError"])?;
            let (outer, leaf, name) = names(&ruby, value)?;
            mac_os_error(&outer, &leaf, &name).ok_or_else(|| no_error(&ruby, value))
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            mac_os_exception(ruby, &self).map(ReprValue::as_value)
        }
    }

    impl RubyValue for ApplicationError {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            check(&ruby, value, &["ApplicationError"])?;
            let (_, leaf, name) = names(&ruby, value)?;
            application_error(&leaf, &name).ok_or_else(|| no_error(&ruby, value))
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            let (leaf, name) = application_parts(&self);
            constant_at(ruby, &["ApplicationError", leaf])?.funcall("new", (name,))
        }
    }

    impl RubyValue for NotificationError {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            check(&ruby, value, &["NotificationError"])?;
            let (_, leaf, _) = names(&ruby, value)?;
            notification_error(&leaf).ok_or_else(|| no_error(&ruby, value))
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            constant_at(ruby, &["NotificationError", notification_leaf(&self)])?.funcall("new", ())
        }
    }
}

/// mac-usernotifications's types, which notify-rust exports or answers with
/// `preview-macos-un`, each by the names of its variants.
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
mod un {
    use ferro_notify_rust_core::un_values::mac_os_error_named;
    use mac_usernotifications::{
        AuthorizationStatus, NotificationSettingStatus, NotificationSettings,
    };
    use magnus::{value::ReprValue, Error, RArray, Ruby, Symbol, Value};
    use notify_rust::error::MacOsError;
    use notify_rust::InterruptionLevel;

    use super::{check, constant_at, made, no_error, tag, RubyValue};
    use crate::parts;
    use crate::platform::mac_os_exception;

    impl RubyValue for InterruptionLevel {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            parts::interruption_level_from_ruby(&ruby, tag(&ruby, value, &["InterruptionLevel"])?)
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            let name = ruby.to_symbol(format!("{self:?}"));
            made(ruby, &["InterruptionLevel"], name)
        }
    }

    impl RubyValue for AuthorizationStatus {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            let name: Symbol = tag(&ruby, value, &["AuthorizationStatus"])?;
            parts::authorization_status(&ruby, &name.name()?)
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            let name = ruby.to_symbol(format!("{self:?}"));
            made(ruby, &["AuthorizationStatus"], name)
        }
    }

    impl RubyValue for NotificationSettingStatus {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            let name: Symbol = tag(&ruby, value, &["NotificationSettingStatus"])?;
            parts::setting_status(&ruby, &name.name()?)
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            let name = ruby.to_symbol(format!("{self:?}"));
            made(ruby, &["NotificationSettingStatus"], name)
        }
    }

    impl RubyValue for NotificationSettings {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            check(&ruby, value, &["NotificationSettings"])?;
            let names = ruby.ary_new();
            for status in value.funcall::<_, _, RArray>("deconstruct", ())? {
                names.push(status.funcall::<_, _, Symbol>("to_native", ())?)?;
            }
            parts::settings_from_ruby(&ruby, names)
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            let tag = parts::settings_to_ruby(ruby, self);
            made(ruby, &["NotificationSettings"], tag)
        }
    }

    impl RubyValue for MacOsError {
        fn from_ruby(value: Value) -> Result<Self, Error> {
            let ruby = Ruby::get_with(value);
            check(&ruby, value, &["MacOsError"])?;
            let name: Symbol =
                constant_at(&ruby, &["MacOsError"])?.funcall("variant_of", (value,))?;
            mac_os_error_named(&name.name()?).ok_or_else(|| no_error(&ruby, value))
        }

        fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
            mac_os_exception(ruby, &self).map(ReprValue::as_value)
        }
    }
}
