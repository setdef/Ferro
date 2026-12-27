// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `debug` module does without calling Ruby.

use std::fmt::Debug;

use time::format_description::well_known::{Rfc2822, Rfc3339};
use time::unit::{self, Day, Hour, Microsecond, Millisecond, Minute, Nanosecond, Second, Week};

use crate::calendar::unknown;
use crate::iso8601::{components, date_kind, offset_precision, time_precision};
use crate::Failure;

/// time-core's unit struct `name`, whose const `N` is 1, for its derived
/// `Debug` (`time-core-0.1.9/src/unit.rs:21-28`).
///
/// # Errors
///
/// `TypeError` for a name or an index that no such value has.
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
///
/// # Errors
///
/// `TypeError` for a name or an index that no such value has.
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

/// An ISO 8601 configuration enum's variant.
///
/// The ISO 8601 configuration enum `kind`'s variant at `index`, for its
/// derived `Debug` (`src/format_description/well_known/iso8601/adt_hack.rs`
/// and `iso8601.rs:176-210`); `TimePrecision` also takes its decimal digits,
/// 0 for `None`.
///
/// # Errors
///
/// `TypeError` for a name or an index that no such value has.
pub fn iso8601_enum(kind: &str, index: u8, digits: u8) -> Result<Box<dyn Debug>, Failure> {
    Ok(match kind {
        "FormattedComponents" => Box::new(components(index)),
        "DateKind" => Box::new(date_kind(index)),
        "TimePrecision" => Box::new(time_precision(index, digits)),
        "OffsetPrecision" => Box::new(offset_precision(index)),
        other => return Err(unknown("Iso8601", other)),
    })
}

/// The unit struct `Rfc2822` or `Rfc3339`, for its derived `Debug`
/// (`src/format_description/well_known/rfc2822.rs`, `rfc3339.rs`).
///
/// # Errors
///
/// `TypeError` for a name or an index that no such value has.
pub fn well_known(name: &str) -> Result<Box<dyn Debug>, Failure> {
    match name {
        "Rfc2822" => Ok(Box::new(Rfc2822)),
        "Rfc3339" => Ok(Box::new(Rfc3339)),
        other => Err(unknown("WellKnown", other)),
    }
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
