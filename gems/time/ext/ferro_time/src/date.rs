// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `Date` (time 0.3.55 `src/date.rs`).

use crate::Raise;
use magnus::{function, prelude::*, Error, RModule, Ruby, Symbol, Value};
use time::Date;

use crate::calendar::unknown;
use crate::integer::{integer, Int};
use crate::values::{month, weekday, weekday_number, NDate, NDuration, NPlain, NTime};
use crate::{frozen, frozen_option, guarded, Failure};
pub use ferro_time_core::date::*;

/// A date made by `operation`, wrapped.
fn made(ruby: &Ruby, operation: impl FnOnce() -> Result<Date, Failure>) -> Result<Value, Error> {
    let value = guarded(ruby, operation)?;
    Ok(frozen(ruby, NDate(value)).as_value())
}

/// `MIN` or `MAX` (`:76-98`).
fn date_constant(ruby: &Ruby, name: Symbol) -> Result<Value, Error> {
    let name = name.name()?;
    made(ruby, || match name.as_ref() {
        "MIN" => Ok(Date::MIN),
        "MAX" => Ok(Date::MAX),
        other => Err(unknown("Date", other)),
    })
}

/// `from_calendar_date` (`:126-187`).
fn date_from_calendar_date(
    ruby: &Ruby,
    Int(year): Int<i32>,
    number: u8,
    Int(day): Int<u8>,
) -> Result<Value, Error> {
    made(ruby, || {
        Ok(Date::from_calendar_date(year, month(number)?, day)?)
    })
}

/// `from_ordinal_date` (`:189-217`).
fn date_from_ordinal_date(
    ruby: &Ruby,
    Int(year): Int<i32>,
    Int(ordinal): Int<u16>,
) -> Result<Value, Error> {
    made(ruby, || Ok(Date::from_ordinal_date(year, ordinal)?))
}

/// `from_iso_week_date` (`:219-286`).
fn date_from_iso_week_date(
    ruby: &Ruby,
    Int(year): Int<i32>,
    Int(week): Int<u8>,
    days: u8,
) -> Result<Value, Error> {
    made(ruby, || {
        Ok(Date::from_iso_week_date(year, week, weekday(days)?)?)
    })
}

/// `from_julian_day` (`:288-351`).
fn date_from_julian_day(ruby: &Ruby, Int(julian_day): Int<i32>) -> Result<Value, Error> {
    made(ruby, || Ok(Date::from_julian_day(julian_day)?))
}

/// The readers that answer one number (`:353-779`); a month is its
/// number, a weekday its days from Monday.
fn date_int(ruby: &Ruby, date: &NDate, name: Symbol) -> Result<i64, Error> {
    let name = name.name()?;
    let date = date.0;
    guarded(ruby, || {
        Ok(match name.as_ref() {
            "year" => date.year().into(),
            "month" => u8::from(date.month()).into(),
            "day" => date.day().into(),
            "ordinal" => date.ordinal().into(),
            "iso_week" => date.iso_week().into(),
            "sunday_based_week" => date.sunday_based_week().into(),
            "monday_based_week" => date.monday_based_week().into(),
            "weekday" => weekday_number(date.weekday()).into(),
            "to_julian_day" => date.to_julian_day().into(),
            other => return Err(unknown("Date", other)),
        })
    })
}

/// The readers that answer a tuple (`:502-583`).
fn date_ints(ruby: &Ruby, date: &NDate, name: Symbol) -> Result<Vec<i64>, Error> {
    let name = name.name()?;
    let date = date.0;
    guarded(ruby, || {
        Ok(match name.as_ref() {
            "to_calendar_date" => {
                let (year, month, day) = date.to_calendar_date();
                vec![year.into(), u8::from(month).into(), day.into()]
            }
            "to_ordinal_date" => {
                let (year, ordinal) = date.to_ordinal_date();
                vec![year.into(), ordinal.into()]
            }
            "to_iso_week_date" => {
                let (year, week, weekday) = date.to_iso_week_date();
                vec![year.into(), week.into(), weekday_number(weekday).into()]
            }
            other => return Err(unknown("Date", other)),
        })
    })
}

/// `next_day` or `previous_day` (`:595-650`).
fn date_option(ruby: &Ruby, date: &NDate, name: Symbol) -> Result<Value, Error> {
    let name = name.name()?;
    let date = date.0;
    let value = guarded(ruby, || match name.as_ref() {
        "next_day" => Ok(date.next_day()),
        "previous_day" => Ok(date.previous_day()),
        other => Err(unknown("Date", other)),
    })?;
    Ok(frozen_option(ruby, value.map(NDate)))
}

/// The four occurrence methods (`:652-750`).
fn date_occurrence(
    ruby: &Ruby,
    date: &NDate,
    name: Symbol,
    days: u8,
    Int(n): Int<u8>,
) -> Result<Value, Error> {
    let name = name.name()?;
    let date = date.0;
    made(ruby, || occurrence(date, &name, weekday(days)?, n))
}

/// `checked_add`, `checked_sub`, `saturating_add`, `saturating_sub`,
/// `+`, or `-` with a duration (`:781-1191`, `:1661-1737`).
fn date_arith(
    ruby: &Ruby,
    date: &NDate,
    name: Symbol,
    duration: &NDuration,
) -> Result<Value, Error> {
    let name = name.name()?;
    let (date, duration) = (date.0, duration.0);
    let value = guarded(ruby, || match name.as_ref() {
        "checked_add" => Ok(date.checked_add(duration)),
        "checked_sub" => Ok(date.checked_sub(duration)),
        "saturating_add" => Ok(Some(date.saturating_add(duration))),
        "saturating_sub" => Ok(Some(date.saturating_sub(duration))),
        "+" => add(date, duration).map(Some),
        "-" => sub(date, duration).map(Some),
        other => Err(unknown("Date", other)),
    })?;
    Ok(frozen_option(ruby, value.map(NDate)))
}

/// `Sub for Date` (`:1761-1768`).
fn date_difference(ruby: &Ruby, date: &NDate, other: &NDate) -> Result<Value, Error> {
    let (date, other) = (date.0, other.0);
    let value = guarded(ruby, || Ok(date - other))?;
    Ok(frozen(ruby, NDuration(value)).as_value())
}

/// `replace_year`, `replace_month`, `replace_day`, or `replace_ordinal`
/// (`:1193-1351`); magnus converts `value` to each method's type.
fn date_replace(ruby: &Ruby, date: &NDate, name: Symbol, value: Value) -> Result<Value, Error> {
    let name = name.name()?;
    let date = date.0;
    let year = || integer::<i32>(value);
    match name.as_ref() {
        "replace_year" => {
            let year = year()?;
            made(ruby, || Ok(date.replace_year(year)?))
        }
        "replace_month" => {
            let number = integer::<u8>(value)?;
            made(ruby, || Ok(date.replace_month(month(number)?)?))
        }
        "replace_day" => {
            let day = integer::<u8>(value)?;
            made(ruby, || Ok(date.replace_day(day)?))
        }
        "replace_ordinal" => {
            let ordinal = integer::<u16>(value)?;
            made(ruby, || Ok(date.replace_ordinal(ordinal)?))
        }
        other => Err(unknown("Date", other).into_error(ruby)),
    }
}

/// A date and time made by `operation`, wrapped.
fn plain(
    ruby: &Ruby,
    operation: impl FnOnce() -> Result<time::PlainDateTime, Failure>,
) -> Result<Value, Error> {
    let value = guarded(ruby, operation)?;
    Ok(frozen(ruby, NPlain(value)).as_value())
}

/// `midnight` (`:1355-1366`).
fn date_midnight(ruby: &Ruby, date: &NDate) -> Result<Value, Error> {
    let date = date.0;
    plain(ruby, || Ok(date.midnight()))
}

/// `with_time` (`:1368-1380`).
fn date_with_time(ruby: &Ruby, date: &NDate, time: &NTime) -> Result<Value, Error> {
    let (date, time) = (date.0, time.0);
    plain(ruby, || Ok(date.with_time(time)))
}

/// `with_hms` (`:1382-1400`).
fn date_with_hms(
    ruby: &Ruby,
    date: &NDate,
    Int(hour): Int<u8>,
    Int(minute): Int<u8>,
    Int(second): Int<u8>,
) -> Result<Value, Error> {
    let date = date.0;
    plain(ruby, || Ok(date.with_hms(hour, minute, second)?))
}

/// `with_hms_milli` (`:1402-1421`).
fn date_with_hms_milli(
    ruby: &Ruby,
    date: &NDate,
    Int(hour): Int<u8>,
    Int(minute): Int<u8>,
    Int(second): Int<u8>,
    Int(millisecond): Int<u16>,
) -> Result<Value, Error> {
    let date = date.0;
    plain(ruby, || {
        Ok(date.with_hms_milli(hour, minute, second, millisecond)?)
    })
}

/// `with_hms_micro` (`:1423-1442`).
fn date_with_hms_micro(
    ruby: &Ruby,
    date: &NDate,
    Int(hour): Int<u8>,
    Int(minute): Int<u8>,
    Int(second): Int<u8>,
    Int(microsecond): Int<u32>,
) -> Result<Value, Error> {
    let date = date.0;
    plain(ruby, || {
        Ok(date.with_hms_micro(hour, minute, second, microsecond)?)
    })
}

/// `with_hms_nano` (`:1444-1462`).
fn date_with_hms_nano(
    ruby: &Ruby,
    date: &NDate,
    Int(hour): Int<u8>,
    Int(minute): Int<u8>,
    Int(second): Int<u8>,
    Int(nanosecond): Int<u32>,
) -> Result<Value, Error> {
    let date = date.0;
    plain(ruby, || {
        Ok(date.with_hms_nano(hour, minute, second, nanosecond)?)
    })
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("date_constant", function!(date_constant, 1))?;
    native.define_singleton_method(
        "date_from_calendar_date",
        function!(date_from_calendar_date, 3),
    )?;
    native.define_singleton_method(
        "date_from_ordinal_date",
        function!(date_from_ordinal_date, 2),
    )?;
    native.define_singleton_method(
        "date_from_iso_week_date",
        function!(date_from_iso_week_date, 3),
    )?;
    native.define_singleton_method("date_from_julian_day", function!(date_from_julian_day, 1))?;
    native.define_singleton_method("date_int", function!(date_int, 2))?;
    native.define_singleton_method("date_ints", function!(date_ints, 2))?;
    native.define_singleton_method("date_option", function!(date_option, 2))?;
    native.define_singleton_method("date_occurrence", function!(date_occurrence, 4))?;
    native.define_singleton_method("date_arith", function!(date_arith, 3))?;
    native.define_singleton_method("date_difference", function!(date_difference, 2))?;
    native.define_singleton_method("date_replace", function!(date_replace, 3))?;
    native.define_singleton_method("date_midnight", function!(date_midnight, 1))?;
    native.define_singleton_method("date_with_time", function!(date_with_time, 2))?;
    native.define_singleton_method("date_with_hms", function!(date_with_hms, 4))?;
    native.define_singleton_method("date_with_hms_milli", function!(date_with_hms_milli, 5))?;
    native.define_singleton_method("date_with_hms_micro", function!(date_with_hms_micro, 5))?;
    native.define_singleton_method("date_with_hms_nano", function!(date_with_hms_nano, 5))?;
    Ok(())
}
