// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! notify-rust's enums, as Ruby and the native layer pass them
//! (`docs/contributors/design/gems/notify_rust.md`, "Values").
//!
//! The Ruby classes (`lib/ferro/notify_rust`) own the public values. Across
//! the boundary each travels as a tag: a unit variant as its name, a
//! Symbol; a variant with data as an Array, `[:Category, "email"]`. The
//! functions on `Native` run notify-rust's own conversions
//! (`src/urgency.rs:37-75`, `src/timeout.rs:28-78`, `src/hints.rs:97-145`,
//! `src/response.rs:36-122`, `src/notification_id.rs:28-44`), so their
//! rules are the crate's.

use magnus::{
    value::ReprValue, Error, IntoValue, RArray, RString, Ruby, Symbol, TryConvert, Value,
};
use notify_rust::{
    ActionResponse, CloseReason, Hint, NotificationId, NotificationResponse, Timeout, Urgency,
};

use crate::{capture, error, settle};

fn symbol(ruby: &Ruby, name: &str) -> Value {
    ruby.to_symbol(name).as_value()
}

fn type_error(ruby: &Ruby, message: impl Into<String>) -> Error {
    Error::new(ruby.exception_type_error(), message.into())
}

/// The name of the variant a tag names.
fn tag_name(value: Value) -> Result<String, Error> {
    Ok(Symbol::try_convert(value)?.name()?.into_owned())
}

/// `Urgency` from its name (`src/urgency.rs:27-35`).
pub fn urgency_from_ruby(ruby: &Ruby, value: Value) -> Result<Urgency, Error> {
    match tag_name(value)?.as_str() {
        "Low" => Ok(Urgency::Low),
        "Normal" => Ok(Urgency::Normal),
        "Critical" => Ok(Urgency::Critical),
        other => Err(type_error(ruby, format!("{other} is not an Urgency"))),
    }
}

/// `urgency`'s name.
pub fn urgency_to_ruby(ruby: &Ruby, urgency: Urgency) -> Value {
    symbol(ruby, &format!("{urgency:?}"))
}

/// `Timeout` from `:Default`, `:Never`, or the milliseconds of
/// `Milliseconds` (`src/timeout.rs:13-26`). magnus raises `RangeError` for
/// an Integer outside `u32`.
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
pub fn timeout_to_ruby(ruby: &Ruby, timeout: Timeout) -> Value {
    match timeout {
        Timeout::Default => symbol(ruby, "Default"),
        Timeout::Never => symbol(ruby, "Never"),
        Timeout::Milliseconds(milliseconds) => milliseconds.into_value_with(ruby),
    }
}

/// `CloseReason` from its tag: a name, or the raw code of `Other`
/// (`src/response.rs:21-34`).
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
fn response_from_ruby(ruby: &Ruby, tag: RArray) -> Result<NotificationResponse, Error> {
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
pub fn close_reason_to_ruby(ruby: &Ruby, reason: CloseReason) -> Value {
    match reason {
        CloseReason::Expired => symbol(ruby, "Expired"),
        CloseReason::Dismissed => symbol(ruby, "Dismissed"),
        CloseReason::CloseAction => symbol(ruby, "CloseAction"),
        CloseReason::Other(raw) => raw.into_value_with(ruby),
    }
}

/// `response` as its tag (`src/response.rs:63-83`).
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

/// `response` as its tag (`src/response.rs:110-116`).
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
fn field<T: TryConvert>(tag: RArray, index: isize) -> Result<T, Error> {
    tag.entry(index)
}

/// `Hint` from its tag (`src/hints.rs:39-95`).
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
pub fn hint_to_ruby(ruby: &Ruby, hint: &Hint) -> RArray {
    // The values are made before the symbol and the array, and each
    // allocation can start a collection, which scans the machine stack but
    // not Rust's heap (magnus 0.9.4 `src/into_value.rs:154-158`), so they
    // travel in arrays on the stack, never in a `Vec`.
    let tag = |name: &str, values: &[Value]| {
        const MOST: usize = 2;
        assert!(values.len() <= MOST, "a hint has at most {MOST} fields");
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

/// The `Duration` of `seconds`, or the text `Duration::from_secs_f64`
/// panics with for them: core's `from_secs_f64` panics with
/// `try_from_secs_f64`'s error, formatted by `Display`.
fn duration_from_secs(seconds: f64) -> Result<std::time::Duration, String> {
    std::time::Duration::try_from_secs_f64(seconds).map_err(|failure| failure.to_string())
}

/// The delay UN's `schedule_raw` gives `Duration::from_secs_f64`, or the
/// text that call panics with (`src/macos/unusernotifications.rs:293-307`):
/// the seconds from `now` to `timestamp`, at least 0.1, where `max` answers
/// the 0.1 for a NaN. `schedule_raw` refuses the timestamps this refuses.
#[cfg(any(test, all(target_os = "macos", feature = "preview-macos-un")))]
pub fn schedule_delay(timestamp: f64, now: f64) -> Result<std::time::Duration, String> {
    duration_from_secs((timestamp - now).max(0.1))
}

/// `Native.timeout_from_str`: `FromStr for Timeout` (`src/timeout.rs:68-78`),
/// raising `ArgumentError` with Rust's `ParseIntError` text
/// (`docs/contributors/design/gems/notify_rust.md`, "Conversions").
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

/// A `NotificationId`'s tag, `[:Xdg, number]` or `[:Mac, text]`
/// (`src/notification_id.rs:19-26`).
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
pub fn notification_id_from_ruby(ruby: &Ruby, tag: RArray) -> Result<NotificationId, Error> {
    Ok(match tag_name(tag.entry(0)?)?.as_str() {
        "Xdg" => NotificationId::Xdg(field(tag, 1)?),
        "Mac" => NotificationId::Mac(field(tag, 1)?),
        other => return Err(type_error(ruby, format!("{other} is not a NotificationId"))),
    })
}

/// `Native.hint_from_key_val`: `Hint::from_key_val` (`src/hints.rs:128-144`),
/// raising `RuntimeError` with its `String` error, which is only a message
/// (`docs/contributors/design/gems/notify_rust.md`, "Conversions").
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
/// would (`docs/contributors/design/gems/notify_rust.md`, "Variants with data").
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

#[cfg(test)]
mod tests {
    use super::{duration_from_secs, schedule_delay};
    use crate::{capture, Panic};
    use std::time::Duration;

    /// The error rule in `docs/contributors/design/translation.md`: the text
    /// `ArgumentError` carries is the one the real `Duration::from_secs_f64`
    /// panics with.
    #[test]
    fn a_duration_core_would_panic_on_is_refused_with_the_panics_text() {
        for seconds in [-1.0, f64::NAN, f64::INFINITY, f64::NEG_INFINITY, 1e300] {
            let panicked = capture(|| Duration::from_secs_f64(seconds));
            let Err(Panic(message)) = panicked else {
                panic!("from_secs_f64({seconds}) did not panic");
            };
            assert_eq!(duration_from_secs(seconds), Err(message), "{seconds}");
        }
        assert_eq!(duration_from_secs(1.5), Ok(Duration::from_millis(1500)));
    }

    /// The same rule for UN's `schedule_raw`
    /// (`src/macos/unusernotifications.rs:302-304`): a timestamp whose delay
    /// `Duration::from_secs_f64` panics on is refused with the panic's text,
    /// and one it takes is not, a NaN or a negative infinity included, which
    /// `max` turns into the 0.1 minimum.
    #[test]
    fn a_schedule_delay_core_would_panic_on_is_refused_with_the_panics_text() {
        let now = 1_700_000_000.0_f64;
        for timestamp in [f64::INFINITY, 1e300, 2e19] {
            let panicked = capture(|| Duration::from_secs_f64((timestamp - now).max(0.1)));
            let Err(Panic(message)) = panicked else {
                panic!("from_secs_f64 did not panic for {timestamp}");
            };
            assert_eq!(schedule_delay(timestamp, now), Err(message), "{timestamp}");
        }
        for timestamp in [f64::NAN, f64::NEG_INFINITY, 0.0, now, now + 5.0, 1e19] {
            let delay = Duration::from_secs_f64((timestamp - now).max(0.1));
            assert_eq!(schedule_delay(timestamp, now), Ok(delay), "{timestamp}");
        }
    }
}
