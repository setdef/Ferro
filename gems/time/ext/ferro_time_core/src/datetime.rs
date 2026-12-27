// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `datetime` module does without calling Ruby.

use crate::Failure;

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic messages of time 0.3.55's date-time
//   operators and conversions (src/plain_date_time.rs:1187-1276,
//   src/utc_date_time.rs:284-296, :1322-1380, src/offset_date_time.rs:195-270,
//   :1672-1762)

/// The message of every date-time `+` and `-` that leaves the range.
pub const OUT_OF_RANGE: &str = "resulting value is out of range";

/// The message of `to_offset` and `to_utc` leaving the range.
pub const LOCAL_OUT_OF_RANGE: &str = "local datetime out of valid range";

// SPDX-SnippetEnd

/// `value`, or `RangeError` with `message`
/// (`gems/time/docs/contributors/design.md`, "Panics").
///
/// # Errors
///
/// `RangeError` with `message` where `value` is `None`.
pub fn or_range<T>(value: Option<T>, message: &str) -> Result<T, Failure> {
    value.ok_or_else(|| Failure::Range(message.to_owned()))
}

#[cfg(test)]
mod tests {
    use super::{or_range, LOCAL_OUT_OF_RANGE, OUT_OF_RANGE};
    use crate::{capture, Failure, Panic};
    use time::{OffsetDateTime, PlainDateTime, SignedDuration, UtcDateTime, UtcOffset};

    fn panic_of<T: std::fmt::Debug>(operation: impl FnOnce() -> T) -> String {
        match capture(operation) {
            Err(Panic(message)) => message,
            Ok(value) => panic!("time did not panic: {value:?}"),
        }
    }

    fn refusal<T: std::fmt::Debug>(result: Result<T, Failure>) -> String {
        match result {
            Err(Failure::Range(message)) => message,
            other => panic!("not refused: {other:?}"),
        }
    }

    #[test]
    fn each_refusal_is_times_own_panic() {
        let day = SignedDuration::DAY;
        let plain = PlainDateTime::MAX;
        assert_eq!(
            refusal(or_range(plain.checked_add(day), OUT_OF_RANGE)),
            panic_of(|| plain + day)
        );
        assert_eq!(
            refusal(or_range(PlainDateTime::MIN.checked_sub(day), OUT_OF_RANGE)),
            panic_of(|| PlainDateTime::MIN - day)
        );
        let utc = UtcDateTime::MAX;
        assert_eq!(
            refusal(or_range(utc.checked_add(day), OUT_OF_RANGE)),
            panic_of(|| utc + day)
        );
        assert_eq!(
            refusal(or_range(UtcDateTime::MIN.checked_sub(day), OUT_OF_RANGE)),
            panic_of(|| UtcDateTime::MIN - day)
        );
        let odt = PlainDateTime::MAX.assume_utc();
        assert_eq!(
            refusal(or_range(odt.checked_add(day), OUT_OF_RANGE)),
            panic_of(|| odt + day)
        );
        assert_eq!(
            refusal(or_range(odt.checked_sub(-day), OUT_OF_RANGE)),
            panic_of(|| odt - -day)
        );
        let east = UtcOffset::from_hms(1, 0, 0).unwrap();
        assert_eq!(
            refusal(or_range(odt.checked_to_offset(east), LOCAL_OUT_OF_RANGE)),
            panic_of(|| odt.to_offset(east))
        );
        assert_eq!(
            refusal(or_range(utc.checked_to_offset(east), LOCAL_OUT_OF_RANGE)),
            panic_of(|| utc.to_offset(east))
        );
        let west = PlainDateTime::MAX.assume_offset(UtcOffset::from_hms(-1, 0, 0).unwrap());
        assert_eq!(
            refusal(or_range(west.checked_to_utc(), LOCAL_OUT_OF_RANGE)),
            panic_of(|| west.to_utc())
        );
        assert_eq!(
            refusal(or_range(west.checked_to_utc(), LOCAL_OUT_OF_RANGE)),
            panic_of(|| UtcDateTime::from(west))
        );
        assert!(capture(|| OffsetDateTime::from(UtcDateTime::MAX)).is_ok());
    }
}
