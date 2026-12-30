// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The time that `schedule` takes.

use magnus::{Error, Ruby};

/// The chrono `DateTime` that `Notification::schedule` takes
/// (`src/notification.rs:521-528`), from its seconds since the epoch, which is
/// all that notify-rust reads of one.
///
/// # Errors
///
/// `RangeError` for a time chrono has no `DateTime` for.
pub fn time_at(ruby: &Ruby, seconds: i64) -> Result<chrono::DateTime<chrono::Utc>, Error> {
    chrono::DateTime::from_timestamp(seconds, 0).ok_or_else(|| {
        Error::new(
            ruby.exception_range_error(),
            "time out of range for a chrono DateTime",
        )
    })
}
