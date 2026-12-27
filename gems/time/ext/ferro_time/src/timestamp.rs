// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `Timestamp` and its interop with `UtcDateTime`, `OffsetDateTime`, and
//! Ruby's `::Time` as `SystemTime` (time 0.3.55 `src/timestamp.rs`,
//! `src/interop/timestamp_utcdatetime.rs`,
//! `src/interop/offsetdatetime_timestamp.rs`,
//! `src/interop/systemdatetime_timestamp.rs`).
//!
//! A `Timestamp` holds a Unix time in seconds and nanoseconds, over the
//! range of a `UtcDateTime`. Its readers, `replace_*`, and arithmetic
//! mirror the date-time types', so the natives take the same shape as
//! `datetime.rs`; `Timestamp` has no `truncate_to_*`, so it has its own
//! module. Each conversion time panics on is refused first with
//! `RangeError` and time's own message
//! (`gems/time/docs/contributors/design.md`, "Panics").

use crate::Raise;
use std::time::SystemTime;

use magnus::{function, prelude::*, Error, IntoValue, RModule, Ruby, Symbol, Value};
use time::{OffsetDateTime, Timestamp};

use crate::calendar::unknown;
use crate::datetime::{or_range, LOCAL_OUT_OF_RANGE, OUT_OF_RANGE};
use crate::integer::{integer, Int};
use crate::system_time::{since_epoch, system_time};
use crate::values::{
    month, weekday_number, NDate, NDuration, NOffsetDateTime, NTime, NTimestamp, NUtc, NUtcOffset,
};
use crate::{frozen, frozen_option, guarded, Failure};
pub use ferro_time_core::timestamp::*;

/// `Timestamp::UNIX_EPOCH`, `MIN`, or `MAX` (`timestamp.rs:103-126`).
fn constant(ruby: &Ruby, name: Symbol) -> Result<Value, Error> {
    let name = name.name()?;
    let value = guarded(ruby, || match name.as_ref() {
        "UNIX_EPOCH" => Ok(Timestamp::UNIX_EPOCH),
        "MIN" => Ok(Timestamp::MIN),
        "MAX" => Ok(Timestamp::MAX),
        other => Err(unknown("Timestamp", other)),
    })?;
    Ok(frozen(ruby, NTimestamp(value)).as_value())
}

fn timestamp(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<Timestamp, Failure>,
) -> Result<Value, Error> {
    let value = guarded(ruby, operation)?;
    Ok(frozen(ruby, NTimestamp(value)).as_value())
}

/// `Timestamp::now` (`timestamp.rs:128-137`), which converts the system
/// clock with `From<SystemTime>`.
fn now(ruby: &Ruby) -> Result<Value, Error> {
    timestamp(ruby, || timestamp_from_system(SystemTime::now()))
}

/// `Timestamp::new` (`timestamp.rs:171-191`).
fn new(ruby: &Ruby, Int(seconds): Int<i64>, Int(nanoseconds): Int<u32>) -> Result<Value, Error> {
    timestamp(ruby, || Ok(Timestamp::new(seconds, nanoseconds)?))
}

/// `from_seconds` (`timestamp.rs:193-205`).
fn from_seconds(ruby: &Ruby, Int(seconds): Int<i64>) -> Result<Value, Error> {
    timestamp(ruby, || Ok(Timestamp::from_seconds(seconds)?))
}

/// `from_milliseconds` (`timestamp.rs:207-234`).
fn from_milliseconds(ruby: &Ruby, Int(milliseconds): Int<i64>) -> Result<Value, Error> {
    timestamp(ruby, || Ok(Timestamp::from_milliseconds(milliseconds)?))
}

/// `from_microseconds` (`timestamp.rs:236-263`).
fn from_microseconds(ruby: &Ruby, Int(microseconds): Int<i128>) -> Result<Value, Error> {
    timestamp(ruby, || Ok(Timestamp::from_microseconds(microseconds)?))
}

/// `from_nanoseconds` (`timestamp.rs:265-296`).
fn from_nanoseconds(ruby: &Ruby, Int(nanoseconds): Int<i128>) -> Result<Value, Error> {
    timestamp(ruby, || Ok(Timestamp::from_nanoseconds(nanoseconds)?))
}

/// The readers that answer one number (`timestamp.rs:350-775`); a month is
/// its number, a weekday its days from Monday.
fn int(ruby: &Ruby, value: &NTimestamp, name: Symbol) -> Result<i128, Error> {
    let name = name.name()?;
    let value = value.0;
    guarded(ruby, || {
        Ok(match name.as_ref() {
            "as_seconds" => value.as_seconds().into(),
            "as_milliseconds" => value.as_milliseconds().into(),
            "as_microseconds" => value.as_microseconds(),
            "as_nanoseconds" => value.as_nanoseconds(),
            "year" => value.year().into(),
            "month" => u8::from(value.month()).into(),
            "day" => value.day().into(),
            "ordinal" => value.ordinal().into(),
            "iso_week" => value.iso_week().into(),
            "sunday_based_week" => value.sunday_based_week().into(),
            "monday_based_week" => value.monday_based_week().into(),
            "weekday" => weekday_number(value.weekday()).into(),
            "to_julian_day" => value.to_julian_day().into(),
            "hour" => value.hour().into(),
            "minute" => value.minute().into(),
            "second" => value.second().into(),
            "millisecond" => value.millisecond().into(),
            "microsecond" => value.microsecond().into(),
            "nanosecond" => value.nanosecond().into(),
            other => return Err(unknown("Timestamp", other)),
        })
    })
}

/// The readers that answer a tuple.
fn ints(ruby: &Ruby, value: &NTimestamp, name: Symbol) -> Result<Vec<i64>, Error> {
    let name = name.name()?;
    let value = value.0;
    guarded(ruby, || {
        Ok(match name.as_ref() {
            "to_calendar_date" => {
                let (year, month, day) = value.to_calendar_date();
                vec![year.into(), u8::from(month).into(), day.into()]
            }
            "to_ordinal_date" => {
                let (year, ordinal) = value.to_ordinal_date();
                vec![year.into(), ordinal.into()]
            }
            "to_iso_week_date" => {
                let (year, week, weekday) = value.to_iso_week_date();
                vec![year.into(), week.into(), weekday_number(weekday).into()]
            }
            "as_hms" => {
                let (h, m, s) = value.as_hms();
                vec![h.into(), m.into(), s.into()]
            }
            "as_hms_milli" => {
                let (h, m, s, ms) = value.as_hms_milli();
                vec![h.into(), m.into(), s.into(), ms.into()]
            }
            "as_hms_micro" => {
                let (h, m, s, us) = value.as_hms_micro();
                vec![h.into(), m.into(), s.into(), us.into()]
            }
            "as_hms_nano" => {
                let (h, m, s, ns) = value.as_hms_nano();
                vec![h.into(), m.into(), s.into(), ns.into()]
            }
            other => return Err(unknown("Timestamp", other)),
        })
    })
}

/// `replace_year` to `replace_nanosecond` (`timestamp.rs:1009-1296`);
/// magnus converts `number` to each method's type.
fn replace(ruby: &Ruby, value: &NTimestamp, name: Symbol, number: Value) -> Result<Value, Error> {
    let name = name.name()?;
    let value = value.0;
    let result = match name.as_ref() {
        "replace_year" => {
            let year = integer::<i32>(number)?;
            guarded(ruby, || Ok(value.replace_year(year)?))?
        }
        "replace_month" => {
            let number = integer::<u8>(number)?;
            guarded(ruby, || Ok(value.replace_month(month(number)?)?))?
        }
        "replace_day" => {
            let day = integer::<u8>(number)?;
            guarded(ruby, || Ok(value.replace_day(day)?))?
        }
        "replace_ordinal" => {
            let ordinal = integer::<u16>(number)?;
            guarded(ruby, || Ok(value.replace_ordinal(ordinal)?))?
        }
        "replace_hour" => {
            let hour = integer::<u8>(number)?;
            guarded(ruby, || Ok(value.replace_hour(hour)?))?
        }
        "replace_minute" => {
            let minute = integer::<u8>(number)?;
            guarded(ruby, || Ok(value.replace_minute(minute)?))?
        }
        "replace_second" => {
            let second = integer::<u8>(number)?;
            guarded(ruby, || Ok(value.replace_second(second)?))?
        }
        "replace_millisecond" => {
            let millisecond = integer::<u16>(number)?;
            guarded(ruby, || Ok(value.replace_millisecond(millisecond)?))?
        }
        "replace_microsecond" => {
            let microsecond = integer::<u32>(number)?;
            guarded(ruby, || Ok(value.replace_microsecond(microsecond)?))?
        }
        "replace_nanosecond" => {
            let nanosecond = integer::<u32>(number)?;
            guarded(ruby, || Ok(value.replace_nanosecond(nanosecond)?))?
        }
        other => return Err(unknown("Timestamp", other).into_error(ruby)),
    };
    Ok(frozen(ruby, NTimestamp(result)).as_value())
}

/// `replace_time` (`timestamp.rs:1009-1031`).
fn replace_time(ruby: &Ruby, value: &NTimestamp, time: &NTime) -> Result<Value, Error> {
    let (value, time) = (value.0, time.0);
    timestamp(ruby, || Ok(value.replace_time(time)))
}

/// `replace_date` (`timestamp.rs:1033-1056`).
fn replace_date(ruby: &Ruby, value: &NTimestamp, date: &NDate) -> Result<Value, Error> {
    let (value, date) = (value.0, date.0);
    timestamp(ruby, || Ok(value.replace_date(date)))
}

/// `checked_add`, `checked_sub`, `saturating_add`, `saturating_sub`,
/// `+`, or `-` with a duration (`timestamp.rs:900-1004`, `:1450-1546`);
/// `+` and `-` refuse what their `expect` panics on.
fn arith(
    ruby: &Ruby,
    value: &NTimestamp,
    name: Symbol,
    duration: &NDuration,
) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, duration) = (value.0, duration.0);
    let result = guarded(ruby, || match name.as_ref() {
        "checked_add" => Ok(value.checked_add(duration)),
        "checked_sub" => Ok(value.checked_sub(duration)),
        "saturating_add" => Ok(Some(value.saturating_add(duration))),
        "saturating_sub" => Ok(Some(value.saturating_sub(duration))),
        "+" => or_range(value.checked_add(duration), OUT_OF_RANGE).map(Some),
        "-" => or_range(value.checked_sub(duration), OUT_OF_RANGE).map(Some),
        other => Err(unknown("Timestamp", other)),
    })?;
    Ok(frozen_option(ruby, result.map(NTimestamp)))
}

/// `date` (`timestamp.rs:410-420`).
fn date(ruby: &Ruby, value: &NTimestamp) -> Result<Value, Error> {
    let value = value.0;
    let date = guarded(ruby, || Ok(value.date()))?;
    Ok(frozen(ruby, NDate(date)).as_value())
}

/// `time` (`timestamp.rs:422-445`).
fn time(ruby: &Ruby, value: &NTimestamp) -> Result<Value, Error> {
    let value = value.0;
    let time = guarded(ruby, || Ok(value.time()))?;
    Ok(frozen(ruby, NTime(time)).as_value())
}

/// `to_offset`, refusing what time panics on, or `checked_to_offset`
/// (`timestamp.rs:298-326`).
fn to_offset(
    ruby: &Ruby,
    value: &NTimestamp,
    name: Symbol,
    offset: &NUtcOffset,
) -> Result<Value, Error> {
    let name = name.name()?;
    let (value, offset) = (value.0, offset.0);
    let result = guarded(ruby, || match name.as_ref() {
        "to_offset" => or_range(value.checked_to_offset(offset), LOCAL_OUT_OF_RANGE).map(Some),
        "checked_to_offset" => Ok(value.checked_to_offset(offset)),
        other => Err(unknown("Timestamp", other)),
    })?;
    Ok(frozen_option(ruby, result.map(NOffsetDateTime)))
}

/// `to_utc` (`timestamp.rs:328-346`).
fn to_utc(ruby: &Ruby, value: &NTimestamp) -> Result<Value, Error> {
    let value = value.0;
    let utc = guarded(ruby, || Ok(value.to_utc()))?;
    Ok(frozen(ruby, NUtc(utc)).as_value())
}

/// `Sub for Timestamp` (`timestamp.rs:1548-1561`).
fn difference(ruby: &Ruby, value: &NTimestamp, other: &NTimestamp) -> Result<Value, Error> {
    let (value, other) = (value.0, other.0);
    let span = guarded(ruby, || Ok(value - other))?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `==`, `<=>`, or `-` with a `UtcDateTime` or an `OffsetDateTime` on the
/// right (`timestamp_utcdatetime.rs:6-58`, `offsetdatetime_timestamp.rs:9-61`).
macro_rules! with_instant {
    ($name:ident, $wrapper:ty) => {
        fn $name(
            ruby: &Ruby,
            value: &NTimestamp,
            operator: Symbol,
            other: &$wrapper,
        ) -> Result<Value, Error> {
            let operator = operator.name()?;
            let (value, other) = (value.0, other.0);
            match operator.as_ref() {
                "==" => Ok(guarded(ruby, || Ok(value == other))?.into_value_with(ruby)),
                "<=>" => Ok(
                    guarded(ruby, || Ok(value.partial_cmp(&other).map(|o| o as i8)))?
                        .into_value_with(ruby),
                ),
                "-" => {
                    let span = guarded(ruby, || Ok(value - other))?;
                    Ok(frozen(ruby, NDuration(span)).as_value())
                }
                unexpected => Err(unknown("Timestamp", unexpected).into_error(ruby)),
            }
        }
    };
}

with_instant!(with_utc, NUtc);
with_instant!(with_offset_date_time, NOffsetDateTime);

/// `==`, `<=>`, or `-` with a `::Time` on the right, built from its whole
/// seconds and nanoseconds as `SystemTime` (`systemdatetime_timestamp.rs:12-65`).
fn with_system_time(
    ruby: &Ruby,
    value: &NTimestamp,
    operator: Symbol,
    seconds: i64,
    nanoseconds: u32,
) -> Result<Value, Error> {
    let operator = operator.name()?;
    let value = value.0;
    let other = guarded(ruby, || system_time(seconds, nanoseconds))?;
    match operator.as_ref() {
        "==" => Ok(guarded(ruby, || Ok(value == other))?.into_value_with(ruby)),
        "<=>" => Ok(
            guarded(ruby, || Ok(value.partial_cmp(&other).map(|o| o as i8)))?.into_value_with(ruby),
        ),
        "-" => {
            let span = guarded(ruby, || difference_from_system(value, other))?;
            Ok(frozen(ruby, NDuration(span)).as_value())
        }
        other => Err(unknown("Timestamp", other).into_error(ruby)),
    }
}

/// `Sub<Timestamp> for UtcDateTime` (`timestamp_utcdatetime.rs:18-28`).
fn utc_difference(ruby: &Ruby, value: &NUtc, other: &NTimestamp) -> Result<Value, Error> {
    let (value, other) = (value.0, other.0);
    let span = guarded(ruby, || Ok(value - other))?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `Sub<Timestamp> for OffsetDateTime` (`offsetdatetime_timestamp.rs:21-31`).
fn offset_date_time_difference(
    ruby: &Ruby,
    value: &NOffsetDateTime,
    other: &NTimestamp,
) -> Result<Value, Error> {
    let (value, other) = (value.0, other.0);
    let span = guarded(ruby, || Ok(value - other))?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `From<UtcDateTime> for Timestamp` (`timestamp_utcdatetime.rs:60-72`).
fn from_utc(ruby: &Ruby, value: &NUtc) -> Result<Value, Error> {
    let value = value.0;
    timestamp(ruby, || Ok(Timestamp::from(value)))
}

/// `From<Timestamp> for UtcDateTime` (`timestamp_utcdatetime.rs:74-86`).
fn utc_from(ruby: &Ruby, value: &NTimestamp) -> Result<Value, Error> {
    let value = value.0;
    let utc = guarded(ruby, || Ok(time::UtcDateTime::from(value)))?;
    Ok(frozen(ruby, NUtc(utc)).as_value())
}

/// `From<OffsetDateTime> for Timestamp`, refusing what it panics on
/// (`offsetdatetime_timestamp.rs:63-78`).
fn from_offset_date_time(ruby: &Ruby, value: &NOffsetDateTime) -> Result<Value, Error> {
    let value = value.0;
    timestamp(ruby, || timestamp_from_offset(value))
}

/// `From<Timestamp> for OffsetDateTime` (`offsetdatetime_timestamp.rs:80-92`).
fn offset_date_time_from(ruby: &Ruby, value: &NTimestamp) -> Result<Value, Error> {
    let value = value.0;
    let odt = guarded(ruby, || Ok(OffsetDateTime::from(value)))?;
    Ok(frozen(ruby, NOffsetDateTime(odt)).as_value())
}

/// `From<SystemTime> for Timestamp` for the instant `seconds` and
/// `nanoseconds` after the epoch name.
fn from_system_time(ruby: &Ruby, seconds: i64, nanoseconds: u32) -> Result<Value, Error> {
    timestamp(ruby, || {
        timestamp_from_system(system_time(seconds, nanoseconds)?)
    })
}

/// `From<Timestamp> for SystemTime`, as the seconds and nanoseconds
/// after the epoch Ruby's `::Time` takes.
fn to_system_time(ruby: &Ruby, value: &NTimestamp) -> Result<(i64, u32), Error> {
    let value = value.0;
    guarded(ruby, || Ok(since_epoch(system_from_timestamp(value)?)))
}

macro_rules! define {
    ($native:ident, $($name:ident / $arity:tt),+ $(,)?) => {
        $($native.define_singleton_method(
            concat!("timestamp_", stringify!($name)),
            function!($name, $arity),
        )?;)+
    };
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    define!(
        native,
        constant / 1,
        now / 0,
        new / 2,
        from_seconds / 1,
        from_milliseconds / 1,
        from_microseconds / 1,
        from_nanoseconds / 1,
        int / 2,
        ints / 2,
        replace / 3,
        replace_time / 2,
        replace_date / 2,
        arith / 3,
        date / 1,
        time / 1,
        to_offset / 3,
        to_utc / 1,
        difference / 2,
        with_utc / 3,
        with_offset_date_time / 3,
        with_system_time / 4,
        from_utc / 1,
        from_offset_date_time / 1,
        from_system_time / 2,
        to_system_time / 1,
    );
    native.define_singleton_method("utc_difference_timestamp", function!(utc_difference, 2))?;
    native.define_singleton_method(
        "offset_date_time_difference_timestamp",
        function!(offset_date_time_difference, 2),
    )?;
    native.define_singleton_method("utc_from_timestamp", function!(utc_from, 1))?;
    native.define_singleton_method(
        "offset_date_time_from_timestamp",
        function!(offset_date_time_from, 1),
    )?;
    Ok(())
}
