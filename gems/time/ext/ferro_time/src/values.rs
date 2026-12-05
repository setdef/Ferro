// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's value types as Ruby classes, and what every one of them shares:
//! equality, ordering, hashing, `Display`, and `Debug`
//! (`docs/contributors/design/gems/time.md`, "Copy values").
//!
//! Each wrapper's class is the public Ruby class. Ruby never allocates one
//! (`undef_default_alloc_func`), so every instance holds a value time made,
//! and `frozen` freezes each as it is made.

use std::fmt::{Debug, Display};
use std::hash::{DefaultHasher, Hash, Hasher};

use magnus::{function, prelude::*, Error, RClass, RModule, Ruby, TryConvert, TypedData, Value};
use time::{
    Date, Month, OffsetDateTime, PlainDateTime, SignedDuration, Time, Timestamp, UtcDateTime,
    UtcOffset, Weekday,
};

use crate::{frozen_as, guarded, Failure};

/// `Ferro::Time::Date`, holding a `time::Date`.
#[magnus::wrap(class = "Ferro::Time::Date", free_immediately, size, frozen_shareable)]
pub struct NDate(pub Date);

/// `Ferro::Time::Time`, holding a `time::Time`.
#[magnus::wrap(class = "Ferro::Time::Time", free_immediately, size, frozen_shareable)]
pub struct NTime(pub Time);

/// `Ferro::Time::PlainDateTime`, holding a `time::PlainDateTime`.
#[magnus::wrap(
    class = "Ferro::Time::PlainDateTime",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NPlain(pub PlainDateTime);

/// `Ferro::Time::UtcDateTime`, holding a `time::UtcDateTime`.
#[magnus::wrap(
    class = "Ferro::Time::UtcDateTime",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NUtc(pub UtcDateTime);

/// `Ferro::Time::OffsetDateTime`, holding a `time::OffsetDateTime`.
#[magnus::wrap(
    class = "Ferro::Time::OffsetDateTime",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NOffsetDateTime(pub OffsetDateTime);

/// `Ferro::Time::Timestamp`, holding a `time::Timestamp`.
#[magnus::wrap(
    class = "Ferro::Time::Timestamp",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NTimestamp(pub Timestamp);

/// `Ferro::Time::UtcOffset`, holding a `time::UtcOffset`.
#[magnus::wrap(
    class = "Ferro::Time::UtcOffset",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NUtcOffset(pub UtcOffset);

/// `Ferro::Time::SignedDuration`, holding a `time::SignedDuration`.
#[magnus::wrap(
    class = "Ferro::Time::SignedDuration",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NDuration(pub SignedDuration);

/// A wrapper and the time value it holds.
pub trait Wrapped: TypedData {
    /// time's type.
    type Inner: Copy + Eq + Hash + Display + Debug;

    /// The value held.
    fn inner(&self) -> Self::Inner;

    /// A wrapper holding `inner`.
    fn new(inner: Self::Inner) -> Self;
}

macro_rules! wrapped {
    ($($wrapper:ident => $inner:ty),+ $(,)?) => {$(
        impl Wrapped for $wrapper {
            type Inner = $inner;

            fn inner(&self) -> $inner {
                self.0
            }

            fn new(inner: $inner) -> Self {
                Self(inner)
            }
        }
    )+};
}

wrapped! {
    NDate => Date,
    NTime => Time,
    NPlain => PlainDateTime,
    NUtc => UtcDateTime,
    NTimestamp => Timestamp,
    NOffsetDateTime => OffsetDateTime,
    NUtcOffset => UtcOffset,
    NDuration => SignedDuration,
}

/// time's `PartialEq`, under `catch_unwind` as every crate call is.
fn eq<T: Wrapped>(ruby: &Ruby, left: &T, right: &T) -> Result<bool, Error> {
    guarded(ruby, || Ok(left.inner() == right.inner()))
}

/// time's `Ord`, as `<=>` answers it.
fn cmp<T: Wrapped>(ruby: &Ruby, left: &T, right: &T) -> Result<i8, Error>
where
    T::Inner: Ord,
{
    guarded(ruby, || Ok(left.inner().cmp(&right.inner()) as i8))
}

/// time's `Hash`, through Rust's `DefaultHasher`, whose keys are fixed, so
/// equal values hash alike.
fn hash<T: Wrapped>(ruby: &Ruby, value: &T) -> Result<u64, Error> {
    guarded(ruby, || {
        let mut hasher = DefaultHasher::new();
        value.inner().hash(&mut hasher);
        Ok(hasher.finish())
    })
}

/// time's `Display`.
fn display<T: Wrapped>(ruby: &Ruby, value: &T) -> Result<String, Error> {
    guarded(ruby, || Ok(value.inner().to_string()))
}

/// time's `Debug`.
fn debug<T: Wrapped>(ruby: &Ruby, value: &T) -> Result<String, Error> {
    guarded(ruby, || Ok(format!("{:?}", value.inner())))
}

/// The month numbered `number`, through time's `TryFrom<u8>`
/// (`src/month.rs:282-292`).
pub fn month(number: u8) -> Result<Month, Failure> {
    Month::try_from(number).map_err(Failure::from)
}

/// The weekday `days` after Monday, as `number_days_from_monday` counts
/// (`src/weekday.rs:150-158`).
pub fn weekday(days: u8) -> Result<Weekday, Failure> {
    if days < 7 {
        Ok(Weekday::Monday.nth_next(days))
    } else {
        Err(Failure::Argument(format!(
            "no weekday {days} days from Monday"
        )))
    }
}

/// A weekday as `number_days_from_monday` counts it, the form Ruby's
/// `Weekday` constants are found by.
pub const fn weekday_number(weekday: Weekday) -> u8 {
    weekday.number_days_from_monday()
}

/// `value`, a wrapper, held again as an instance of `class`, a subclass of
/// the wrapper's Ruby class, so that a class method a subclass calls answers
/// an instance of the subclass (`Ruby::obj_wrap_as`). time's values are
/// `Copy`, so the new object holds a copy of what `value` holds. A `class`
/// that is not the wrapper's class or a subclass of it raises `TypeError`,
/// since `obj_wrap_as` does not check, and a native object of `Integer` or
/// `String` would crash the VM (`Native` is reachable by `const_get`).
fn wrap_as(ruby: &Ruby, value: Value, class: RClass) -> Result<Value, Error> {
    macro_rules! each {
        ($($wrapper:ty),+ $(,)?) => {$(
            if let Ok(held) = <&$wrapper>::try_convert(value) {
                let own = <$wrapper as TypedData>::class(ruby);
                if !class.is_inherited(own) {
                    return Err(Error::new(
                        ruby.exception_type_error(),
                        format!("wrong argument type {class} (expected a subclass of {own})"),
                    ));
                }
                return Ok(frozen_as(ruby, <$wrapper>::new(held.inner()), class).as_value());
            }
        )+};
    }
    each!(
        NDate,
        NTime,
        NPlain,
        NUtc,
        NTimestamp,
        NOffsetDateTime,
        NUtcOffset,
        NDuration,
    );
    Err(Error::new(
        ruby.exception_type_error(),
        format!("{} is not a time value", value.class()),
    ))
}

/// Defines the shared methods on `Native` for one wrapper.
macro_rules! shared {
    ($native:ident, $prefix:literal, $wrapper:ty) => {
        $native.define_singleton_method(concat!($prefix, "_eq"), function!(eq::<$wrapper>, 2))?;
        $native
            .define_singleton_method(concat!($prefix, "_hash"), function!(hash::<$wrapper>, 1))?;
        $native.define_singleton_method(
            concat!($prefix, "_display"),
            function!(display::<$wrapper>, 1),
        )?;
        $native
            .define_singleton_method(concat!($prefix, "_debug"), function!(debug::<$wrapper>, 1))?;
        $native.define_singleton_method(concat!($prefix, "_cmp"), function!(cmp::<$wrapper>, 2))?;
    };
}

/// Defines the value classes under `Ferro::Time` and the methods they
/// share on `Native`.
pub fn define(ruby: &Ruby, time: RModule) -> Result<(), Error> {
    for name in [
        "Date",
        "Time",
        "PlainDateTime",
        "UtcDateTime",
        "Timestamp",
        "OffsetDateTime",
        "UtcOffset",
        "SignedDuration",
    ] {
        time.define_class(name, ruby.class_object())?
            .undef_default_alloc_func();
    }
    let native: RModule = time.const_get("Native")?;
    shared!(native, "date", NDate);
    shared!(native, "time", NTime);
    shared!(native, "plain", NPlain);
    shared!(native, "utc", NUtc);
    shared!(native, "timestamp", NTimestamp);
    shared!(native, "offset_date_time", NOffsetDateTime);
    shared!(native, "utc_offset", NUtcOffset);
    shared!(native, "duration", NDuration);
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no Ractor
    // races for it (docs/contributors/design/gems/time.md, "The GVL and
    // Ractors").
    let _ = <NDate as TypedData>::class(ruby);
    let _ = <NTime as TypedData>::class(ruby);
    let _ = <NPlain as TypedData>::class(ruby);
    let _ = <NUtc as TypedData>::class(ruby);
    let _ = <NTimestamp as TypedData>::class(ruby);
    let _ = <NOffsetDateTime as TypedData>::class(ruby);
    let _ = <NUtcOffset as TypedData>::class(ruby);
    let _ = <NDuration as TypedData>::class(ruby);
    native.define_singleton_method("wrap_as", function!(wrap_as, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{weekday, weekday_number};
    use time::Weekday;

    #[test]
    fn weekdays_round_trip_by_their_days_from_monday() {
        for day in 0..7 {
            assert_eq!(weekday_number(weekday(day).unwrap()), day);
        }
        assert_eq!(weekday(0).unwrap(), Weekday::Monday);
        assert_eq!(weekday(6).unwrap(), Weekday::Sunday);
        assert!(weekday(7).is_err());
    }
}
