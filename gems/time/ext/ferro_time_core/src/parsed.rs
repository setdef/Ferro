// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `parsed` module does without calling Ruby.

use time::error;
use time::parsing::Parsed;
use time::{Date, OffsetDateTime, PlainDateTime, Time, Timestamp, UtcDateTime, UtcOffset};

use crate::datetime::LOCAL_OUT_OF_RANGE;
use crate::format::{Description, Formatted};
use crate::{quietly, Failure, Panic};

/// How each type is parsed and converted from a `Parsed`, refusing first what
/// time would panic on.
///
/// Only `UtcDateTime` can panic: its `TryFrom<Parsed>` converts the local date
/// and time to UTC with the panicking `to_utc`
/// (`src/parsing/parsed.rs:1336-1341`), and its every `parse` and
/// `parse_with_defaults` goes through that conversion
/// (`src/parsing/parsable.rs:157-168`).
pub trait Checked: Formatted + TryFrom<Parsed, Error = error::TryFromParsed> {
    /// `parse`.
    ///
    /// # Errors
    ///
    /// time's error, or the refusal of a value `to_utc` would panic on.
    fn checked_parse(input: &str, description: &Description) -> Result<Self, Failure> {
        Ok(<Self as Formatted>::parse(input, description)?)
    }

    /// `parse_with_defaults`.
    ///
    /// # Errors
    ///
    /// time's error, or the refusal of a value `to_utc` would panic on.
    fn checked_parse_with_defaults(
        input: &[u8],
        description: &Description,
        defaults: Parsed,
    ) -> Result<Self, Failure> {
        Ok(<Self as Formatted>::parse_with_defaults(
            input,
            description,
            defaults,
        )?)
    }

    /// `TryFrom<Parsed>`.
    ///
    /// # Errors
    ///
    /// time's error, or the refusal of a value `to_utc` would panic on.
    fn checked_try_from(parsed: Parsed) -> Result<Self, Failure> {
        Ok(Self::try_from(parsed)?)
    }
}

impl Checked for Date {}
impl Checked for Time {}
impl Checked for UtcOffset {}
impl Checked for PlainDateTime {}
impl Checked for OffsetDateTime {}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic message of time 0.3.55's to_utc
//   (src/offset_date_time.rs) and the conversion steps of its
//   TryFrom<Parsed> for UtcDateTime (src/parsing/parsed.rs:1308-1350)

/// Refuses a `UtcDateTime` whose UTC instant leaves the range, before time's
/// `to_utc` panics on it (`gems/time/docs/contributors/design.md`, "Panics").
///
/// A `Timestamp` built without a Unix timestamp takes the same `UtcDateTime`
/// conversion first (`src/parsing/parsed.rs:1395-1410`), so it is refused the
/// same way.  `odt` is the same input parsed, or the same `Parsed` converted,
/// as an `OffsetDateTime`, whose `TryFrom<Parsed>` takes time's `UtcDateTime`
/// steps one for one (unix timestamp first, then the leap-second stand-in, the
/// date, the time, and the offset) but keeps the offset instead of calling
/// `to_utc` (`src/parsing/parsed.rs:1352-1393`). Where it succeeds,
/// `checked_to_utc` answers exactly what `to_utc` would. Where it needs an
/// offset hour the input lacks, `UtcDateTime` takes UTC, which `to_utc` cannot
/// leave. Where it fails with the conditional "second" range error, the input
/// was a leap second whose UTC instant is not a month's last moment, or none at
/// all; time's public API cannot tell those apart without the parsed hour and
/// minute, which `Time` refuses to convert at second 60, so that one case runs
/// time's conversion with its panic caught quietly and turned into the same
/// refusal. Every other failure comes before `to_utc`.
///
/// # Errors
///
/// `RangeError` where the UTC instant leaves the range, or what `convert`
/// answers.
pub fn utc_refusing<T>(
    odt: Result<OffsetDateTime, error::Parse>,
    convert: impl FnOnce() -> Result<T, Failure>,
) -> Result<T, Failure> {
    match odt {
        Ok(odt) if odt.checked_to_utc().is_none() => {
            Err(Failure::Range(LOCAL_OUT_OF_RANGE.to_owned()))
        }
        Err(error::Parse::TryFromParsed(error::TryFromParsed::ComponentRange(range)))
            if range.name() == "second" && range.is_conditional() =>
        {
            match quietly(convert) {
                Ok(result) => result,
                Err(Panic(message)) if message == LOCAL_OUT_OF_RANGE => {
                    Err(Failure::Range(message))
                }
                Err(Panic(message)) => Err(Failure::Panic(message)),
            }
        }
        _ => convert(),
    }
}

// SPDX-SnippetEnd

impl Checked for UtcDateTime {
    fn checked_parse(input: &str, description: &Description) -> Result<Self, Failure> {
        let odt = <OffsetDateTime as Formatted>::parse_with_defaults(
            input.as_bytes(),
            description,
            Parsed::new(),
        );
        utc_refusing(odt, || Ok(<Self as Formatted>::parse(input, description)?))
    }

    fn checked_parse_with_defaults(
        input: &[u8],
        description: &Description,
        defaults: Parsed,
    ) -> Result<Self, Failure> {
        let odt = <OffsetDateTime as Formatted>::parse_with_defaults(input, description, defaults);
        utc_refusing(odt, || {
            Ok(<Self as Formatted>::parse_with_defaults(
                input,
                description,
                defaults,
            )?)
        })
    }

    fn checked_try_from(parsed: Parsed) -> Result<Self, Failure> {
        let odt = OffsetDateTime::try_from(parsed).map_err(error::Parse::TryFromParsed);
        utc_refusing(odt, || Ok(Self::try_from(parsed)?))
    }
}

impl Checked for Timestamp {
    fn checked_parse(input: &str, description: &Description) -> Result<Self, Failure> {
        let odt = <OffsetDateTime as Formatted>::parse_with_defaults(
            input.as_bytes(),
            description,
            Parsed::new(),
        );
        utc_refusing(odt, || Ok(<Self as Formatted>::parse(input, description)?))
    }

    fn checked_parse_with_defaults(
        input: &[u8],
        description: &Description,
        defaults: Parsed,
    ) -> Result<Self, Failure> {
        let odt = <OffsetDateTime as Formatted>::parse_with_defaults(input, description, defaults);
        utc_refusing(odt, || {
            Ok(<Self as Formatted>::parse_with_defaults(
                input,
                description,
                defaults,
            )?)
        })
    }

    fn checked_try_from(parsed: Parsed) -> Result<Self, Failure> {
        let odt = OffsetDateTime::try_from(parsed).map_err(error::Parse::TryFromParsed);
        utc_refusing(odt, || Ok(Self::try_from(parsed)?))
    }
}

#[cfg(test)]
mod tests {
    use std::num::NonZero;

    use time::format_description::well_known::Rfc3339;
    use time::parsing::Parsed;
    use time::{Month, Timestamp, UtcDateTime};

    use super::Checked;
    use crate::datetime::LOCAL_OUT_OF_RANGE;
    use crate::format::Description;
    use crate::{capture, Failure, Panic};

    /// A `Parsed` of the local `year`-`month`-`day` `hour`:00 at
    /// `offset` hours.
    fn local(year: i32, month: Month, day: u8, hour: u8, offset: i8) -> Parsed {
        Parsed::new()
            .with_year(year)
            .and_then(|p| p.with_month(month))
            .and_then(|p| p.with_day(NonZero::new(day).unwrap()))
            .and_then(|p| p.with_hour_24(hour))
            .and_then(|p| p.with_minute(0))
            .and_then(|p| p.with_offset_hour(offset))
            .unwrap()
    }

    /// The first and last years this build holds: -9999 and 9999, or
    /// -999,999 and 999,999 with large-dates (time `src/date.rs:33-43`).
    const FIRST: i32 = time::Date::MIN.year();
    const LAST: i32 = time::Date::MAX.year();

    fn is_refusal<T>(result: Result<T, Failure>) -> bool {
        matches!(result, Err(Failure::Range(message)) if message == LOCAL_OUT_OF_RANGE)
    }

    #[test]
    fn the_refusal_matches_times_panic_at_both_ends() {
        for parsed in [
            local(LAST, Month::December, 31, 23, -5),
            local(FIRST, Month::January, 1, 0, 5),
        ] {
            assert_eq!(
                capture(|| UtcDateTime::try_from(parsed)).err(),
                Some(Panic(LOCAL_OUT_OF_RANGE.to_owned()))
            );
            assert!(is_refusal(UtcDateTime::checked_try_from(parsed)));
        }
        for parsed in [
            local(LAST, Month::December, 31, 23, 5),
            local(FIRST, Month::January, 1, 0, -5),
            local(LAST, Month::December, 31, 18, -5),
        ] {
            assert_eq!(
                UtcDateTime::checked_try_from(parsed).ok(),
                UtcDateTime::try_from(parsed).ok()
            );
            assert!(UtcDateTime::try_from(parsed).is_ok());
        }
    }

    /// RFC 3339 writes four-digit years, so only without large-dates does
    /// the last one it can write end the range.
    #[cfg(not(feature = "large-dates"))]
    #[test]
    fn a_leap_second_past_the_range_is_refused_too() {
        let input = "9999-12-31T23:59:60-05:00";
        assert_eq!(
            capture(|| UtcDateTime::parse(input, &Rfc3339)).err(),
            Some(Panic(LOCAL_OUT_OF_RANGE.to_owned()))
        );
        assert!(is_refusal(UtcDateTime::checked_parse(
            input,
            &Description::Rfc3339
        )));
        let valid = "2016-12-31T23:59:60Z";
        assert_eq!(
            UtcDateTime::checked_parse(valid, &Description::Rfc3339).ok(),
            UtcDateTime::parse(valid, &Rfc3339).ok()
        );
        assert!(UtcDateTime::parse(valid, &Rfc3339).is_ok());
        let not_last = "2016-12-30T23:59:60Z";
        assert!(matches!(
            UtcDateTime::checked_parse(not_last, &Description::Rfc3339),
            Err(Failure::Parse(_))
        ));
    }

    #[test]
    fn a_timestamp_is_refused_where_its_utc_date_time_panics() {
        for parsed in [
            local(LAST, Month::December, 31, 23, -5),
            local(FIRST, Month::January, 1, 0, 5),
        ] {
            assert_eq!(
                capture(|| Timestamp::try_from(parsed)).err(),
                Some(Panic(LOCAL_OUT_OF_RANGE.to_owned()))
            );
            assert!(is_refusal(Timestamp::checked_try_from(parsed)));
        }
        for parsed in [
            local(LAST, Month::December, 31, 23, 5),
            local(FIRST, Month::January, 1, 0, -5),
            local(LAST, Month::December, 31, 18, -5),
        ] {
            assert_eq!(
                Timestamp::checked_try_from(parsed).ok(),
                Timestamp::try_from(parsed).ok()
            );
            assert!(Timestamp::try_from(parsed).is_ok());
        }
    }

    #[test]
    fn a_timestamp_is_parsed_as_its_utc_date_time_is() {
        for input in [
            "9999-12-31T23:59:60-05:00",
            "-9999-01-01T00:00:00+05:00",
            "9999-12-31T23:00:00-05:00",
            "2016-12-31T23:59:60Z",
            "2016-12-30T23:59:60Z",
            "2019-01-02T03:04:05.006007008Z",
        ] {
            let ours = Timestamp::checked_parse(input, &Description::Rfc3339);
            match capture(|| Timestamp::parse(input, &Rfc3339)) {
                Err(Panic(message)) => {
                    assert!(
                        matches!(&ours, Err(Failure::Range(m)) if *m == message),
                        "{input}"
                    );
                }
                Ok(Ok(theirs)) => assert_eq!(ours.ok(), Some(theirs), "{input}"),
                Ok(Err(_)) => assert!(matches!(ours, Err(Failure::Parse(_))), "{input}"),
            }
        }
    }
}
