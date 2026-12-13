// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's `Debug` text, and the integer values of its fieldless enums, for
//! the values Ruby holds as frozen constants rather than wrapped Rust
//! values: the enums, time-core's unit structs, and the well-known
//! formats. Each function builds the Rust value from what names it and
//! formats it, so `debug` answers Rust's own text
//! (`docs/contributors/design/translation.md`) and cannot drift from it.

use std::fmt::Debug;

use magnus::{function, prelude::*, Error, RModule, RString, Ruby, Symbol};
use time::format_description::well_known::{Rfc2822, Rfc3339};
use time::unit::{self, Day, Hour, Microsecond, Millisecond, Minute, Nanosecond, Second, Week};

use crate::calendar::unknown;
use crate::iso8601::{components, date_kind, offset_precision, time_precision};
use crate::values::{month, weekday};
use crate::{debug_text, guarded, Failure};

/// `Month`'s derived `Debug` (`src/month.rs:13`), for the month numbered
/// `number`.
fn month_debug(ruby: &Ruby, number: u8) -> Result<RString, Error> {
    let month = guarded(ruby, || month(number))?;
    debug_text(ruby, &month)
}

/// `Weekday`'s derived `Debug` (`src/weekday.rs:12`), for the weekday
/// `days` after Monday.
fn weekday_debug(ruby: &Ruby, days: u8) -> Result<RString, Error> {
    let weekday = guarded(ruby, || weekday(days))?;
    debug_text(ruby, &weekday)
}

/// time-core's unit struct `name`, whose const `N` is 1, for its derived
/// `Debug` (`time-core-0.1.9/src/unit.rs:21-28`).
pub fn unit_struct(name: &str) -> Result<Box<dyn Debug>, Failure> {
    Ok(match name {
        "Nanosecond" => Box::new(Nanosecond::<1>),
        "Microsecond" => Box::new(Microsecond::<1>),
        "Millisecond" => Box::new(Millisecond::<1>),
        "Second" => Box::new(Second::<1>),
        "Minute" => Box::new(Minute::<1>),
        "Hour" => Box::new(Hour::<1>),
        "Day" => Box::new(Day::<1>),
        "Week" => Box::new(Week::<1>),
        other => return Err(unknown("Unit", other)),
    })
}

/// time-core's `Unit` variant `name`, for its derived `Debug`
/// (`time-core-0.1.9/src/unit.rs:289-309`).
pub fn unit_variant(name: &str) -> Result<unit::Unit<1>, Failure> {
    Ok(match name {
        "Nanosecond" => unit::Unit::Nanosecond,
        "Microsecond" => unit::Unit::Microsecond,
        "Millisecond" => unit::Unit::Millisecond,
        "Second" => unit::Unit::Second,
        "Minute" => unit::Unit::Minute,
        "Hour" => unit::Unit::Hour,
        "Day" => unit::Unit::Day,
        "Week" => unit::Unit::Week,
        other => return Err(unknown("Unit::Unit", other)),
    })
}

/// `Native.unit_debug`: a unit struct, or with `variant` a `Unit` variant.
fn unit_debug(ruby: &Ruby, name: Symbol, variant: bool) -> Result<RString, Error> {
    let name = name.name()?;
    let unit: Box<dyn Debug> = guarded(ruby, || {
        if variant {
            Ok(Box::new(unit_variant(&name)?) as Box<dyn Debug>)
        } else {
            unit_struct(&name)
        }
    })?;
    debug_text(ruby, &unit)
}

/// The ISO 8601 configuration enum `kind`'s variant at `index`, for its
/// derived `Debug` (`src/format_description/well_known/iso8601/adt_hack.rs`
/// and `iso8601.rs:176-210`); `TimePrecision` also takes its decimal digits,
/// 0 for `None`.
fn iso8601_enum(kind: &str, index: u8, digits: u8) -> Result<Box<dyn Debug>, Failure> {
    Ok(match kind {
        "FormattedComponents" => Box::new(components(index)),
        "DateKind" => Box::new(date_kind(index)),
        "TimePrecision" => Box::new(time_precision(index, digits)),
        "OffsetPrecision" => Box::new(offset_precision(index)),
        other => return Err(unknown("Iso8601", other)),
    })
}

/// `Native.iso8601_enum_debug`.
fn iso8601_enum_debug(ruby: &Ruby, kind: Symbol, index: u8, digits: u8) -> Result<RString, Error> {
    let kind = kind.name()?;
    let variant = guarded(ruby, || iso8601_enum(&kind, index, digits))?;
    debug_text(ruby, &variant)
}

/// `Weekday::X as u8`, the `#[repr(u8)]` discriminant of the weekday
/// `days` after Monday (`src/weekday.rs:16-33`), which
/// `docs/contributors/design/translation.md` binds as `to_i`.
fn weekday_to_i(ruby: &Ruby, days: u8) -> Result<u8, Error> {
    guarded(ruby, || Ok(weekday(days)? as u8))
}

/// `X as u8` for an exhaustive, fieldless ISO 8601 configuration enum's
/// variant at `index` (`src/format_description/well_known/iso8601.rs:92-155`):
/// its discriminant, as `to_i` binds it.
fn iso8601_enum_to_i(ruby: &Ruby, kind: Symbol, index: u8) -> Result<u8, Error> {
    let kind = kind.name()?;
    guarded(ruby, || {
        Ok(match kind.as_ref() {
            "FormattedComponents" => components(index) as u8,
            "DateKind" => date_kind(index) as u8,
            "OffsetPrecision" => offset_precision(index) as u8,
            other => return Err(unknown("Iso8601", other)),
        })
    })
}

/// The unit struct `Rfc2822` or `Rfc3339`, for its derived `Debug`
/// (`src/format_description/well_known/rfc2822.rs`, `rfc3339.rs`).
fn well_known(name: &str) -> Result<Box<dyn Debug>, Failure> {
    match name {
        "Rfc2822" => Ok(Box::new(Rfc2822)),
        "Rfc3339" => Ok(Box::new(Rfc3339)),
        other => Err(unknown("WellKnown", other)),
    }
}

/// `Native.well_known_debug`.
fn well_known_debug(ruby: &Ruby, name: Symbol) -> Result<RString, Error> {
    let name = name.name()?;
    let format = guarded(ruby, || well_known(&name))?;
    debug_text(ruby, &format)
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("month_debug", function!(month_debug, 1))?;
    native.define_singleton_method("weekday_debug", function!(weekday_debug, 1))?;
    native.define_singleton_method("unit_debug", function!(unit_debug, 2))?;
    native.define_singleton_method("iso8601_enum_debug", function!(iso8601_enum_debug, 3))?;
    native.define_singleton_method("well_known_debug", function!(well_known_debug, 1))?;
    native.define_singleton_method("weekday_to_i", function!(weekday_to_i, 1))?;
    native.define_singleton_method("iso8601_enum_to_i", function!(iso8601_enum_to_i, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{unit_struct, unit_variant};

    #[test]
    fn units_debug_as_time_core_derives() {
        assert_eq!(
            format!("{:?}", unit_struct("Nanosecond").unwrap()),
            "Nanosecond"
        );
        assert_eq!(format!("{:?}", unit_variant("Week").unwrap()), "Week");
        assert!(unit_struct("Fortnight").is_err());
    }
}
