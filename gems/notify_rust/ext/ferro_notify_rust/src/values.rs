// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The conversions of notify-rust's enums on `Ferro::NotifyRust::Native`,
//! each through notify-rust's own rules, given and answered as the library's
//! tags (`ferro_notify_rust_dylib`'s `parts.rs`).

use ferro_notify_rust_dylib::error;
use ferro_notify_rust_dylib::ferro_notify_rust_core::capture;
use ferro_notify_rust_dylib::ferro_notify_rust_core::durations::duration_from_secs;
use ferro_notify_rust_dylib::notify_rust::{
    self, ActionResponse, CloseReason, Hint, NotificationId, NotificationResponse, Timeout, Urgency,
};
use ferro_notify_rust_dylib::parts::{
    action_response_to_ruby, close_reason_from_ruby, close_reason_to_ruby, field, hint_from_ruby,
    hint_to_ruby, notification_id_from_ruby, notification_id_to_ruby, response_from_ruby,
    response_to_ruby, tag_name, timeout_from_ruby, timeout_to_ruby, type_error, urgency_from_ruby,
    urgency_to_ruby,
};
use ferro_notify_rust_dylib::settle;
use magnus::{Error, RArray, RString, Ruby, TryConvert, Value};

/// `Native.urgency_try_from`: `TryFrom<&str> for Urgency`
/// (`src/urgency.rs:37-53`), raising `Error::Conversion`.
pub fn urgency_try_from(ruby: &Ruby, string: String) -> Result<Value, Error> {
    match settle(ruby, capture(move || Urgency::try_from(string.as_str())))? {
        Ok(urgency) => Ok(urgency_to_ruby(ruby, urgency)),
        Err(failure) => Err(error::notify_error(ruby, &failure)),
    }
}

/// `Native.urgency_from`: `From<u64>`, or `From<Option<u64>>` for `nil`
/// (`src/urgency.rs:55-75`).
pub fn urgency_from(ruby: &Ruby, value: Option<u64>) -> Value {
    let urgency = value.map_or_else(|| Urgency::from(None), Urgency::from);
    urgency_to_ruby(ruby, urgency)
}

/// `Native.timeout_from_i32`: `From<i32> for Timeout` (`src/timeout.rs:35-44`).
pub fn timeout_from_i32(ruby: &Ruby, milliseconds: i32) -> Value {
    timeout_to_ruby(ruby, Timeout::from(milliseconds))
}

/// `Native.timeout_from_duration`: `From<Duration> for Timeout`
/// (`src/timeout.rs:46-56`), given the Duration as seconds
/// (`docs/contributors/design/translation.md`). A negative, NaN, or
/// infinite count, or one too large for a `Duration`, raises
/// `ArgumentError` with the text of core's `Duration::try_from_secs_f64`,
/// where `Duration::from_secs_f64` would panic.
pub fn timeout_from_duration(ruby: &Ruby, seconds: f64) -> Result<Value, Error> {
    let duration = duration_from_secs(seconds)
        .map_err(|message| Error::new(ruby.exception_arg_error(), message))?;
    Ok(timeout_to_ruby(ruby, Timeout::from(duration)))
}

/// `Native.timeout_from_str`: `FromStr for Timeout` (`src/timeout.rs:68-78`),
/// raising `ArgumentError` with Rust's `ParseIntError` text.
pub fn timeout_from_str(ruby: &Ruby, string: RString) -> Result<Value, Error> {
    match string.to_string()?.parse::<Timeout>() {
        Ok(timeout) => Ok(timeout_to_ruby(ruby, timeout)),
        Err(failure) => Err(Error::new(ruby.exception_arg_error(), failure.to_string())),
    }
}

/// `Native.timeout_to_i32`: `From<Timeout> for i32` (`src/timeout.rs:58-66`).
pub fn timeout_to_i32(ruby: &Ruby, tag: Value) -> Result<i32, Error> {
    Ok(i32::from(timeout_from_ruby(ruby, tag)?))
}

/// `Native.close_reason_from`: `From<u32> for CloseReason`
/// (`src/response.rs:36-45`).
pub fn close_reason_from(ruby: &Ruby, raw: u32) -> Value {
    close_reason_to_ruby(ruby, CloseReason::from(raw))
}

/// `Native.notification_response_from`: `From<String>` for
/// `NotificationResponse` (`src/response.rs:92-96`).
pub fn notification_response_from(ruby: &Ruby, key: String) -> RArray {
    response_to_ruby(ruby, &NotificationResponse::from(key))
}

/// `Native.action_response_from`: `From<&str>` for `ActionResponse`
/// (`src/response.rs:118-122`).
pub fn action_response_from(ruby: &Ruby, key: RString) -> Result<RArray, Error> {
    let key = key.to_string()?;
    Ok(action_response_to_ruby(
        ruby,
        &ActionResponse::from(key.as_str()),
    ))
}

/// `Native.notification_id_from`: `From<u32>` for an Integer, `From<&str>`
/// for a String (`src/notification_id.rs:28-44`).
pub fn notification_id_from(ruby: &Ruby, value: Value) -> Result<RArray, Error> {
    let id = if let Some(text) = RString::from_value(value) {
        NotificationId::from(text.to_string()?)
    } else {
        NotificationId::from(u32::try_convert(value)?)
    };
    Ok(notification_id_to_ruby(ruby, &id))
}

/// `Native.hint_from_key_val`: `Hint::from_key_val` (`src/hints.rs:128-144`),
/// raising `RuntimeError` with its `String` error, which is only a message.
pub fn hint_from_key_val(ruby: &Ruby, name: RString, value: RString) -> Result<RArray, Error> {
    match Hint::from_key_val(&name.to_string()?, &value.to_string()?) {
        Ok(hint) => Ok(hint_to_ruby(ruby, &hint)),
        Err(failure) => Err(Error::new(ruby.exception_runtime_error(), failure)),
    }
}

/// `Native.hint_as_bool`: `Hint::as_bool` (`src/hints.rs:97-107`).
pub fn hint_as_bool(ruby: &Ruby, tag: RArray) -> Result<Option<bool>, Error> {
    Ok(hint_from_ruby(ruby, tag)?.as_bool())
}

/// `Native.hint_as_i32`: `Hint::as_i32` (`src/hints.rs:109-115`).
pub fn hint_as_i32(ruby: &Ruby, tag: RArray) -> Result<Option<i32>, Error> {
    Ok(hint_from_ruby(ruby, tag)?.as_i32())
}

/// `Native.hint_as_str`: `Hint::as_str` (`src/hints.rs:117-126`).
pub fn hint_as_str(ruby: &Ruby, tag: RArray) -> Result<Option<String>, Error> {
    Ok(hint_from_ruby(ruby, tag)?.as_str().map(str::to_owned))
}

// Each `*_debug` function builds notify-rust's value from its tag and
// answers the `Debug` text notify-rust derives for it, so the text is
// Rust's own (`docs/contributors/design/translation.md`). A tag holding
// a value of the wrong type raises `TypeError`, as building the value
// would.

/// `Native.urgency_debug` (`src/urgency.rs:27`).
pub fn urgency_debug(ruby: &Ruby, tag: Value) -> Result<String, Error> {
    Ok(format!("{:?}", urgency_from_ruby(ruby, tag)?))
}

/// `Native.urgency_to_i`: `Urgency::Critical as u8` (`src/urgency.rs:27-35`),
/// the explicit discriminants 0, 1, and 2.
pub fn urgency_to_i(ruby: &Ruby, tag: Value) -> Result<u8, Error> {
    Ok(urgency_from_ruby(ruby, tag)? as u8)
}

/// `Native.timeout_debug` (`src/timeout.rs:13`).
pub fn timeout_debug(ruby: &Ruby, tag: Value) -> Result<String, Error> {
    Ok(format!("{:?}", timeout_from_ruby(ruby, tag)?))
}

/// `Native.close_reason_debug` (`src/response.rs:21`).
pub fn close_reason_debug(ruby: &Ruby, tag: Value) -> Result<String, Error> {
    Ok(format!("{:?}", close_reason_from_ruby(ruby, tag)?))
}

/// `Native.notification_response_debug` (`src/response.rs:63`).
pub fn notification_response_debug(ruby: &Ruby, tag: RArray) -> Result<String, Error> {
    Ok(format!("{:?}", response_from_ruby(ruby, tag)?))
}

/// `Native.action_response_debug` (`src/response.rs:110`). The key is
/// copied out of Ruby first, since `ActionResponse` borrows it.
pub fn action_response_debug(ruby: &Ruby, tag: RArray) -> Result<String, Error> {
    let text = match tag_name(tag.entry(0)?)?.as_str() {
        "Custom" => {
            let key: String = field(tag, 1)?;
            format!("{:?}", ActionResponse::Custom(&key))
        }
        "Closed" => format!(
            "{:?}",
            ActionResponse::Closed(close_reason_from_ruby(ruby, tag.entry(1)?)?)
        ),
        other => {
            return Err(type_error(
                ruby,
                format!("{other} is not an ActionResponse"),
            ))
        }
    };
    Ok(text)
}

/// `Native.hint_debug` (`src/hints.rs:39`).
pub fn hint_debug(ruby: &Ruby, tag: RArray) -> Result<String, Error> {
    Ok(format!("{:?}", hint_from_ruby(ruby, tag)?))
}

/// `Native.notification_id_debug` (`src/notification_id.rs:19`), from
/// `[:Xdg, number]` or `[:Mac, text]`.
pub fn notification_id_debug(ruby: &Ruby, tag: RArray) -> Result<String, Error> {
    Ok(format!("{:?}", notification_id_from_ruby(ruby, tag)?))
}

/// `Native.i32`: `value` as an `i32` field of one of notify-rust's tuple
/// variants holds it (`Hint::X`, `Y`, `CustomInt`, `src/hints.rs:78-91`).
/// magnus converts the argument, raising `TypeError` or `RangeError` where
/// Rust's type checker would refuse it, so the Ruby variant holds what Rust
/// would.
#[must_use]
pub const fn i32(value: i32) -> i32 {
    value
}

/// `Native.u32`: `value` as a `u32` field holds it
/// (`Timeout::Milliseconds`, `NotificationId::Xdg`, `CloseReason::Other`),
/// as `i32` does for an `i32`.
#[must_use]
pub const fn u32(value: u32) -> u32 {
    value
}

/// `Native.server_information_debug`: the crate root's `ServerInformation`
/// (`src/lib.rs:246-257`), built from its four fields. On Linux,
/// `get_server_information` returns the XDG module's copy,
/// `xdg::ServerInformation` (`src/xdg/mod.rs:549-562`), which is private;
/// both derive `Debug` for the same name and fields, so they read alike.
pub fn server_information_debug(
    name: String,
    vendor: String,
    version: String,
    spec_version: String,
) -> String {
    format!(
        "{:?}",
        notify_rust::ServerInformation {
            name,
            vendor,
            version,
            spec_version,
        }
    )
}
