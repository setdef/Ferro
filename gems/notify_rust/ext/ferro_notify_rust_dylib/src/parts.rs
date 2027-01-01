// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! notify-rust's enums, as ferro-notify_rust's Ruby and its extension pass
//! them.
//!
//! The Ruby classes (`lib/ferro/notify_rust`) own the public values. Between
//! them and Rust each travels as a tag: a unit variant as its name, a
//! Symbol; a variant with data as an Array, `[:Category, "email"]`. A
//! function that takes a tag raises `TypeError` for a name no variant has.

use magnus::{value::ReprValue, Error, IntoValue, RArray, Ruby, Symbol, TryConvert, Value};
use notify_rust::{
    ActionResponse, CloseReason, Hint, NotificationId, NotificationResponse, Timeout, Urgency,
};

use crate::values::ActionAnswer;

fn symbol(ruby: &Ruby, name: &str) -> Value {
    ruby.to_symbol(name).as_value()
}

/// The `TypeError` with `message`.
#[must_use]
pub fn type_error(ruby: &Ruby, message: impl Into<String>) -> Error {
    Error::new(ruby.exception_type_error(), message.into())
}

/// The name of the variant a tag names.
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn tag_name(value: Value) -> Result<String, Error> {
    Ok(Symbol::try_convert(value)?.name()?.into_owned())
}

/// `Urgency` from its name (`src/urgency.rs:27-35`).
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn urgency_from_ruby(ruby: &Ruby, value: Value) -> Result<Urgency, Error> {
    match tag_name(value)?.as_str() {
        "Low" => Ok(Urgency::Low),
        "Normal" => Ok(Urgency::Normal),
        "Critical" => Ok(Urgency::Critical),
        other => Err(type_error(ruby, format!("{other} is not an Urgency"))),
    }
}

/// `urgency`'s name.
#[must_use]
pub fn urgency_to_ruby(ruby: &Ruby, urgency: Urgency) -> Value {
    symbol(ruby, &format!("{urgency:?}"))
}

/// `Timeout` from `:Default`, `:Never`, or the milliseconds of
/// `Milliseconds` (`src/timeout.rs:13-26`). magnus raises `RangeError` for
/// an Integer outside `u32`.
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn timeout_from_ruby(ruby: &Ruby, value: Value) -> Result<Timeout, Error> {
    if let Some(name) = Symbol::from_value(value) {
        return match name.name()?.as_ref() {
            "Default" => Ok(Timeout::Default),
            "Never" => Ok(Timeout::Never),
            other => Err(type_error(ruby, format!("{other} is not a Timeout"))),
        };
    }
    Ok(Timeout::Milliseconds(u32::try_convert(value)?))
}

/// `timeout` as its tag.
#[must_use]
pub fn timeout_to_ruby(ruby: &Ruby, timeout: Timeout) -> Value {
    match timeout {
        Timeout::Default => symbol(ruby, "Default"),
        Timeout::Never => symbol(ruby, "Never"),
        Timeout::Milliseconds(milliseconds) => milliseconds.into_value_with(ruby),
    }
}

/// `CloseReason` from its tag: a name, or the raw code of `Other`
/// (`src/response.rs:21-34`).
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn close_reason_from_ruby(ruby: &Ruby, value: Value) -> Result<CloseReason, Error> {
    let Some(name) = Symbol::from_value(value) else {
        return Ok(CloseReason::Other(u32::try_convert(value)?));
    };
    match name.name()?.as_ref() {
        "Expired" => Ok(CloseReason::Expired),
        "Dismissed" => Ok(CloseReason::Dismissed),
        "CloseAction" => Ok(CloseReason::CloseAction),
        other => Err(type_error(ruby, format!("{other} is not a CloseReason"))),
    }
}

/// `NotificationResponse` from its tag (`src/response.rs:63-83`).
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn response_from_ruby(ruby: &Ruby, tag: RArray) -> Result<NotificationResponse, Error> {
    Ok(match tag_name(tag.entry(0)?)?.as_str() {
        "Default" => NotificationResponse::Default,
        "Action" => NotificationResponse::Action(field(tag, 1)?),
        "Reply" => NotificationResponse::Reply(field(tag, 1)?),
        "Closed" => NotificationResponse::Closed(close_reason_from_ruby(ruby, tag.entry(1)?)?),
        other => {
            return Err(type_error(
                ruby,
                format!("{other} is not a NotificationResponse"),
            ))
        }
    })
}

/// `reason` as its tag: a name, or the raw code of `Other`.
#[must_use]
pub fn close_reason_to_ruby(ruby: &Ruby, reason: CloseReason) -> Value {
    match reason {
        CloseReason::Expired => symbol(ruby, "Expired"),
        CloseReason::Dismissed => symbol(ruby, "Dismissed"),
        CloseReason::CloseAction => symbol(ruby, "CloseAction"),
        CloseReason::Other(raw) => raw.into_value_with(ruby),
    }
}

/// `response` as its tag (`src/response.rs:63-83`).
#[must_use]
pub fn response_to_ruby(ruby: &Ruby, response: &NotificationResponse) -> RArray {
    match response {
        NotificationResponse::Default => ruby.ary_new_from_values(&[symbol(ruby, "Default")]),
        NotificationResponse::Action(key) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Action"), ruby.str_new(key).as_value()])
        }
        NotificationResponse::Reply(text) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Reply"), ruby.str_new(text).as_value()])
        }
        NotificationResponse::Closed(reason) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Closed"), close_reason_to_ruby(ruby, *reason)])
        }
    }
}

/// `ActionResponse` from its tag (`src/response.rs:110-116`), owned.
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn action_answer_from_ruby(ruby: &Ruby, tag: RArray) -> Result<ActionAnswer, Error> {
    Ok(match tag_name(tag.entry(0)?)?.as_str() {
        "Custom" => ActionAnswer::Custom(field(tag, 1)?),
        "Closed" => ActionAnswer::Closed(close_reason_from_ruby(ruby, tag.entry(1)?)?),
        other => {
            return Err(type_error(
                ruby,
                format!("{other} is not an ActionResponse"),
            ))
        }
    })
}

/// `response` as its tag (`src/response.rs:110-116`).
#[must_use]
pub fn action_response_to_ruby(ruby: &Ruby, response: &ActionResponse<'_>) -> RArray {
    match response {
        ActionResponse::Custom(key) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Custom"), ruby.str_new(key).as_value()])
        }
        ActionResponse::Closed(reason) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Closed"), close_reason_to_ruby(ruby, *reason)])
        }
    }
}

/// Element `index` of a tag.
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn field<T: TryConvert>(tag: RArray, index: isize) -> Result<T, Error> {
    tag.entry(index)
}

/// `Hint` from its tag (`src/hints.rs:36-92`).
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn hint_from_ruby(ruby: &Ruby, tag: RArray) -> Result<Hint, Error> {
    let name = tag_name(tag.entry(0)?)?;
    Ok(match name.as_str() {
        "ActionIcons" => Hint::ActionIcons(field(tag, 1)?),
        "Category" => Hint::Category(field(tag, 1)?),
        "DesktopEntry" => Hint::DesktopEntry(field(tag, 1)?),
        #[cfg(all(unix, not(target_os = "macos")))]
        "ImageData" => {
            let image: &crate::platform::Image = field(tag, 1)?;
            Hint::ImageData(image.inner().clone())
        }
        "ImagePath" => Hint::ImagePath(field(tag, 1)?),
        "Resident" => Hint::Resident(field(tag, 1)?),
        "SoundFile" => Hint::SoundFile(field(tag, 1)?),
        "SoundName" => Hint::SoundName(field(tag, 1)?),
        "SuppressSound" => Hint::SuppressSound(field(tag, 1)?),
        "Transient" => Hint::Transient(field(tag, 1)?),
        "X" => Hint::X(field(tag, 1)?),
        "Y" => Hint::Y(field(tag, 1)?),
        "Urgency" => Hint::Urgency(urgency_from_ruby(ruby, tag.entry(1)?)?),
        "Custom" => Hint::Custom(field(tag, 1)?, field(tag, 2)?),
        "CustomInt" => Hint::CustomInt(field(tag, 1)?, field(tag, 2)?),
        "Invalid" => Hint::Invalid,
        other => return Err(type_error(ruby, format!("{other} is not a Hint"))),
    })
}

/// `hint` as its tag.
#[must_use]
pub fn hint_to_ruby(ruby: &Ruby, hint: &Hint) -> RArray {
    // The values are made before the symbol and the array, and each
    // allocation can start a collection, which scans the machine stack but
    // not Rust's heap (magnus 0.10.0 `src/into_value.rs:128-132`), so they
    // travel in arrays on the stack, never in a `Vec`. A hint has two fields at
    // most.
    let tag = |name: &str, values: &[Value]| {
        const MOST: usize = 2;
        let mut all = [ruby.qnil().as_value(); MOST + 1];
        all[1..=values.len()].copy_from_slice(values);
        all[0] = symbol(ruby, name);
        ruby.ary_new_from_values(&all[..=values.len()])
    };
    let text = |value: &str| ruby.str_new(value).as_value();
    match hint {
        Hint::ActionIcons(value) => tag("ActionIcons", &[value.into_value_with(ruby)]),
        Hint::Category(value) => tag("Category", &[text(value)]),
        Hint::DesktopEntry(value) => tag("DesktopEntry", &[text(value)]),
        #[cfg(all(unix, not(target_os = "macos")))]
        Hint::ImageData(image) => tag(
            "ImageData",
            &[crate::platform::Image::new(image.clone()).into_value_with(ruby)],
        ),
        Hint::ImagePath(value) => tag("ImagePath", &[text(value)]),
        Hint::Resident(value) => tag("Resident", &[value.into_value_with(ruby)]),
        Hint::SoundFile(value) => tag("SoundFile", &[text(value)]),
        Hint::SoundName(value) => tag("SoundName", &[text(value)]),
        Hint::SuppressSound(value) => tag("SuppressSound", &[value.into_value_with(ruby)]),
        Hint::Transient(value) => tag("Transient", &[value.into_value_with(ruby)]),
        Hint::X(value) => tag("X", &[value.into_value_with(ruby)]),
        Hint::Y(value) => tag("Y", &[value.into_value_with(ruby)]),
        Hint::Urgency(value) => tag("Urgency", &[urgency_to_ruby(ruby, *value)]),
        Hint::Custom(key, value) => tag("Custom", &[text(key), text(value)]),
        Hint::CustomInt(key, value) => tag("CustomInt", &[text(key), value.into_value_with(ruby)]),
        Hint::Invalid => tag("Invalid", &[]),
    }
}

/// A `NotificationId`'s tag, `[:Xdg, number]` or `[:Mac, text]`
/// (`src/notification_id.rs:19-26`).
#[must_use]
pub fn notification_id_to_ruby(ruby: &Ruby, id: &NotificationId) -> RArray {
    match id {
        NotificationId::Xdg(number) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Xdg"), number.into_value_with(ruby)])
        }
        NotificationId::Mac(text) => {
            ruby.ary_new_from_values(&[symbol(ruby, "Mac"), ruby.str_new(text).as_value()])
        }
    }
}

/// The `NotificationId` a tag names.
///
/// # Errors
///
/// `TypeError` or `RangeError` for a tag that stands for no such value.
pub fn notification_id_from_ruby(ruby: &Ruby, tag: RArray) -> Result<NotificationId, Error> {
    Ok(match tag_name(tag.entry(0)?)?.as_str() {
        "Xdg" => NotificationId::Xdg(field(tag, 1)?),
        "Mac" => NotificationId::Mac(field(tag, 1)?),
        other => return Err(type_error(ruby, format!("{other} is not a NotificationId"))),
    })
}

/// A path from Ruby, byte for byte, as Unix allows. Ruby passes it through
/// `File.path`, which has refused a NUL byte already.
///
/// # Errors
///
/// `TypeError` for an object that is no String.
#[cfg(all(unix, not(target_os = "macos")))]
pub fn path_from_ruby(path: Value) -> Result<std::path::PathBuf, Error> {
    use magnus::RString;
    use std::os::unix::ffi::OsStringExt;
    let bytes = RString::try_convert(path)?.to_bytes().to_vec();
    Ok(std::path::PathBuf::from(std::ffi::OsString::from_vec(
        bytes,
    )))
}

/// `InterruptionLevel` from its name (mac-usernotifications
/// `src/interrupt.rs:7-20`).
///
/// # Errors
///
/// `TypeError` for a name no variant has.
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub fn interruption_level_from_ruby(
    ruby: &Ruby,
    name: Symbol,
) -> Result<notify_rust::InterruptionLevel, Error> {
    match name.name()?.as_ref() {
        "Passive" => Ok(notify_rust::InterruptionLevel::Passive),
        "Active" => Ok(notify_rust::InterruptionLevel::Active),
        "TimeSensitive" => Ok(notify_rust::InterruptionLevel::TimeSensitive),
        "Critical" => Ok(notify_rust::InterruptionLevel::Critical),
        other => Err(type_error(
            ruby,
            format!("{other} is not an InterruptionLevel"),
        )),
    }
}

/// mac-usernotifications's `AuthorizationStatus` from its name
/// (`src/settings.rs:11-25`).
///
/// # Errors
///
/// `TypeError` for a name no variant has.
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub fn authorization_status(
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
///
/// # Errors
///
/// `TypeError` for a name no variant has.
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub fn setting_status(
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

/// `settings` as its tag: the names of its six fields' values, in order
/// (mac-usernotifications `src/settings.rs:70-84`).
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
#[must_use]
pub fn settings_to_ruby(
    ruby: &Ruby,
    settings: mac_usernotifications::NotificationSettings,
) -> RArray {
    let names = ferro_notify_rust_core::un_values::settings_names(settings);
    ruby.ary_from_iter(names.iter().map(|name| ruby.to_symbol(name)))
}

/// The `NotificationSettings` a tag stands for.
///
/// # Errors
///
/// `ArgumentError` for a tag without six names, and `TypeError` for a name no
/// variant has.
#[cfg(all(target_os = "macos", feature = "preview-macos-un"))]
pub fn settings_from_ruby(
    ruby: &Ruby,
    tag: RArray,
) -> Result<mac_usernotifications::NotificationSettings, Error> {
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
    Ok(mac_usernotifications::NotificationSettings {
        authorization_status: authorization_status(ruby, &name(0)?)?,
        alert_enabled: setting(1)?,
        badge_enabled: setting(2)?,
        sound_enabled: setting(3)?,
        lock_screen_enabled: setting(4)?,
        notification_center_enabled: setting(5)?,
    })
}
