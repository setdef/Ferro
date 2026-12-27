// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `values` module does without calling Ruby.

use time::{Month, Weekday};

use crate::Failure;

/// The month numbered `number`, through time's `TryFrom<u8>`
/// (`src/month.rs:282-292`).
///
/// # Errors
///
/// The failure time's `TryFrom<u8>` gives.
pub fn month(number: u8) -> Result<Month, Failure> {
    Month::try_from(number).map_err(Failure::from)
}

/// The weekday `days` after Monday, as `number_days_from_monday` counts
/// (`src/weekday.rs:150-158`).
///
/// # Errors
///
/// `ArgumentError` for more than six days.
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
#[must_use]
pub const fn weekday_number(weekday: Weekday) -> u8 {
    weekday.number_days_from_monday()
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
