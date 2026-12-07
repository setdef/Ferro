// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Ruby's `::Time` as std's `SystemTime`,
//! and time's impls with it (time 0.3.55
//! `src/interop/offsetdatetime_systemtime.rs`,
//! `src/interop/utcdatetime_systemtime.rs`,
//! `src/interop/systemdatetime_timestamp.rs`, and `Add` and `Sub` of
//! `SignedDuration` for `SystemTime` in `src/signed_duration.rs:1939-2000`),
//! on either side.
//!
//! A `::Time` crosses as its whole seconds since the epoch and its
//! nanoseconds (`Time#to_i`, `Time#nsec`, floor and remainder), the
//! `SystemTime` is built from them as Rust would, and time's own `From`,
//! `PartialEq`, `PartialOrd`, and `Sub` run on it. Each step time or std
//! would panic on is refused first with `RangeError` and its message.

use std::time::{Duration, SystemTime};

use magnus::{function, prelude::*, Error, IntoValue, RModule, Ruby, Symbol, Value};
use time::{OffsetDateTime, SignedDuration, Timestamp, UtcDateTime};

use crate::calendar::unknown;
use crate::datetime::OUT_OF_RANGE;
use crate::duration;
use crate::timestamp::CONVERTING;
use crate::values::{NDuration, NOffsetDateTime, NTimestamp, NUtc};
use crate::{frozen, guarded, Failure};

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: The Rust Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic messages of std's SystemTime arithmetic
//   (library/std/src/time.rs, Add and Sub of Duration for SystemTime)

/// std's message for a `SystemTime` past its range, forward.
pub const ADDING: &str = "overflow when adding duration to `SystemTime`";

/// std's message for a `SystemTime` past its range, backward.
pub const SUBTRACTING: &str = "overflow when subtracting duration from `SystemTime`";

// SPDX-SnippetEnd

/// The latest instant a `SystemTime` of this system holds, as seconds and
/// nanoseconds after the epoch. Unix counts `i64` seconds. Windows counts
/// `i64` intervals of 100 ns from 1601 (std `sys/time/windows.rs`,
/// `SystemTime::MAX`), which end 910,692,730,085 s and 477,580,700 ns
/// after the epoch, in the year 30828, short of the year 999,999 that
/// large-dates holds.
#[cfg(test)]
pub const LAST_HELD: (i64, u32) = if cfg!(windows) {
    (910_692_730_085, 477_580_700)
} else {
    (i64::MAX, 999_999_999)
};

/// The `SystemTime` `seconds` and `nanoseconds` after the epoch name, as
/// `UNIX_EPOCH + Duration` or `UNIX_EPOCH - Duration` would build it.
pub fn system_time(seconds: i64, nanoseconds: u32) -> Result<SystemTime, Failure> {
    let whole = if seconds >= 0 {
        SystemTime::UNIX_EPOCH
            .checked_add(Duration::from_secs(seconds.unsigned_abs()))
            .ok_or(ADDING)
    } else {
        SystemTime::UNIX_EPOCH
            .checked_sub(Duration::from_secs(seconds.unsigned_abs()))
            .ok_or(SUBTRACTING)
    };
    whole
        .and_then(|time| {
            time.checked_add(Duration::from_nanos(nanoseconds.into()))
                .ok_or(ADDING)
        })
        .map_err(|message| Failure::Range(message.to_owned()))
}

/// The seconds and nanoseconds after the epoch of `time`, as Ruby's
/// `Time.at(seconds, nanoseconds, :nsec)` takes them.
pub fn since_epoch(time: SystemTime) -> (i64, u32) {
    match time.duration_since(SystemTime::UNIX_EPOCH) {
        Ok(after) => (after.as_secs().cast_signed(), after.subsec_nanos()),
        Err(before) => {
            let before = before.duration();
            let seconds = before.as_secs().cast_signed();
            match before.subsec_nanos() {
                0 => (-seconds, 0),
                nanos => (-seconds - 1, 1_000_000_000 - nanos),
            }
        }
    }
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panics of time 0.3.55's From<SystemTime>, which
//   adds or subtracts a std Duration from the epoch
//   (src/interop/offsetdatetime_systemtime.rs:59-67,
//   src/offset_date_time.rs:1686-1770, src/date.rs:1675-1737)

/// What time's `From<SystemTime>` panics with for `time`, if anything. It
/// adds the span since the epoch to the epoch's date, which fails past
/// `Date::MAX`; before the epoch it subtracts, which fails past
/// `Date::MIN`, and a span with a part-day remainder steps back one more
/// day, which fails at `Date::MIN` itself.
pub fn from_system_time_panic(time: SystemTime) -> Option<&'static str> {
    let epoch = OffsetDateTime::UNIX_EPOCH.date();
    match time.duration_since(SystemTime::UNIX_EPOCH) {
        Ok(after) => epoch
            .checked_add_std(after)
            .is_none()
            .then_some("overflow adding duration to date"),
        Err(before) => {
            let before = before.duration();
            match epoch.checked_sub_std(before) {
                None => Some("overflow subtracting duration from date"),
                Some(date)
                    if before.as_nanos() % 86_400_000_000_000 != 0
                        && date.previous_day().is_none() =>
                {
                    Some(OUT_OF_RANGE)
                }
                Some(_) => None,
            }
        }
    }
}

// SPDX-SnippetEnd

/// `Err` with what time's `From<SystemTime>` would panic with.
fn convertible(time: SystemTime) -> Result<(), Failure> {
    from_system_time_panic(time).map_or(Ok(()), |message| Err(Failure::Range(message.to_owned())))
}

/// `From<SystemTime> for OffsetDateTime` (`offsetdatetime_systemtime.rs:59-67`),
/// refusing what it panics on.
pub fn offset_from(time: SystemTime) -> Result<OffsetDateTime, Failure> {
    convertible(time)?;
    Ok(OffsetDateTime::from(time))
}

/// `From<SystemTime> for UtcDateTime` (`utcdatetime_systemtime.rs:61-69`),
/// which takes the same steps on a `PlainDateTime`
/// (`src/utc_date_time.rs:1335-1347`, `src/plain_date_time.rs:1201-1283`).
pub fn utc_from(time: SystemTime) -> Result<UtcDateTime, Failure> {
    convertible(time)?;
    Ok(UtcDateTime::from(time))
}

/// The `SystemTime` `span` after the epoch, as `UNIX_EPOCH + span` builds
/// it from the unsigned `Duration` of its magnitude, refusing what std
/// panics on where `SystemTime` is narrower (Windows).
pub fn system_after_epoch(span: SignedDuration) -> Result<SystemTime, Failure> {
    let fits = if span.is_negative() {
        SystemTime::UNIX_EPOCH
            .checked_sub(span.unsigned_abs())
            .ok_or(SUBTRACTING)
    } else {
        SystemTime::UNIX_EPOCH
            .checked_add(span.unsigned_abs())
            .ok_or(ADDING)
    };
    fits.map_err(|message| Failure::Range(message.to_owned()))
}

/// `From<OffsetDateTime> for SystemTime` (`offsetdatetime_systemtime.rs:69-82`),
/// refusing what std panics on where `SystemTime` is narrower (Windows).
pub fn system_from_offset(datetime: OffsetDateTime) -> Result<SystemTime, Failure> {
    system_after_epoch(datetime - OffsetDateTime::UNIX_EPOCH)?;
    Ok(SystemTime::from(datetime))
}

/// `From<UtcDateTime> for SystemTime` (`utcdatetime_systemtime.rs:71-84`).
pub fn system_from_utc(datetime: UtcDateTime) -> Result<SystemTime, Failure> {
    system_from_offset(OffsetDateTime::from(datetime))?;
    Ok(SystemTime::from(datetime))
}

fn offset_date_time_from_system_time(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
) -> Result<Value, Error> {
    let value = guarded(ruby, || offset_from(system_time(seconds, nanoseconds)?))?;
    Ok(frozen(ruby, NOffsetDateTime(value)).as_value())
}

fn utc_from_system_time(ruby: &Ruby, seconds: i64, nanoseconds: u32) -> Result<Value, Error> {
    let value = guarded(ruby, || utc_from(system_time(seconds, nanoseconds)?))?;
    Ok(frozen(ruby, NUtc(value)).as_value())
}

fn offset_date_time_to_system_time(
    ruby: &Ruby,
    value: &NOffsetDateTime,
) -> Result<(i64, u32), Error> {
    let value = value.0;
    guarded(ruby, || Ok(since_epoch(system_from_offset(value)?)))
}

fn utc_to_system_time(ruby: &Ruby, value: &NUtc) -> Result<(i64, u32), Error> {
    let value = value.0;
    guarded(ruby, || Ok(since_epoch(system_from_utc(value)?)))
}

/// `==`, `<=>`, or `-` with a `SystemTime` on the right
/// (`offsetdatetime_systemtime.rs:7-57`, `utcdatetime_systemtime.rs:7-59`):
/// each converts the `SystemTime` with time's `From` first, so each
/// refuses what that `From` panics on.
macro_rules! with_system_time {
    ($name:ident, $wrapper:ident, $from:ident, $owner:literal) => {
        fn $name(
            ruby: &Ruby,
            value: &$wrapper,
            operator: Symbol,
            seconds: i64,
            nanoseconds: u32,
        ) -> Result<Value, Error> {
            let operator = operator.name()?;
            let value = value.0;
            let time = guarded(ruby, || {
                let time = system_time(seconds, nanoseconds)?;
                $from(time)?;
                Ok(time)
            })?;
            match operator.as_ref() {
                "==" => Ok(guarded(ruby, || Ok(value == time))?.into_value_with(ruby)),
                "<=>" => Ok(
                    guarded(ruby, || Ok(value.partial_cmp(&time).map(|o| o as i8)))?
                        .into_value_with(ruby),
                ),
                "-" => {
                    let difference = guarded(ruby, || Ok(value - time))?;
                    Ok(frozen(ruby, NDuration(difference)).as_value())
                }
                other => Err(unknown($owner, other).into_error(ruby)),
            }
        }
    };
}

with_system_time!(
    offset_date_time_with_system_time,
    NOffsetDateTime,
    offset_from,
    "OffsetDateTime"
);
with_system_time!(utc_with_system_time, NUtc, utc_from, "UtcDateTime");

/// `SystemTime + duration` or `SystemTime - duration`
/// (`src/signed_duration.rs:1939-2000`), refusing what std panics on: each
/// adds or subtracts the duration's magnitude as a std `Duration`.
pub fn signed(
    time: SystemTime,
    operator: &str,
    duration: SignedDuration,
) -> Result<SystemTime, Failure> {
    let forward = match operator {
        "+" => !duration.is_negative(),
        "-" => duration.is_negative(),
        other => return Err(unknown("SystemTime", other)),
    };
    let span = duration.unsigned_abs();
    let result = if forward {
        time.checked_add(span).ok_or(ADDING)
    } else {
        time.checked_sub(span).ok_or(SUBTRACTING)
    };
    result.map_err(|message| Failure::Range(message.to_owned()))
}

/// `Sub<Timestamp> for SystemTime` (`systemdatetime_timestamp.rs:25-37`),
/// refusing what its `SignedDuration` steps panic on: the span since the
/// epoch, as a `SignedDuration`, less the timestamp's, or its negation
/// before the epoch.
pub fn minus_timestamp(time: SystemTime, value: Timestamp) -> Result<SignedDuration, Failure> {
    let from_epoch = value - Timestamp::UNIX_EPOCH;
    let convert = |span: Duration| {
        SignedDuration::try_from(span).map_err(|_| Failure::Range(CONVERTING.to_owned()))
    };
    match time.duration_since(SystemTime::UNIX_EPOCH) {
        Ok(after) => duration::sub(convert(after)?, from_epoch)?,
        Err(before) => duration::neg(duration::add(convert(before.duration())?, from_epoch)?)?,
    };
    Ok(time - value)
}

/// `::Time#+` or `#-` with a `SignedDuration` under
/// `SystemTimeArithmetic`, as the seconds and nanoseconds of the
/// resulting `SystemTime`.
fn system_time_signed(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    operator: Symbol,
    duration: &NDuration,
) -> Result<(i64, u32), Error> {
    let operator = operator.name()?;
    let duration = duration.0;
    guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        Ok(since_epoch(signed(time, &operator, duration)?))
    })
}

/// `Sub<UtcDateTime> for SystemTime` (`utcdatetime_systemtime.rs:20-31`),
/// which converts the `SystemTime` with time's `From` first.
fn system_time_minus_utc(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    value: &NUtc,
) -> Result<Value, Error> {
    let value = value.0;
    let span = guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        utc_from(time)?;
        Ok(time - value)
    })?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `Sub<OffsetDateTime> for SystemTime` (`offsetdatetime_systemtime.rs:19-29`),
/// which converts the `SystemTime` with time's `From` first.
fn system_time_minus_offset_date_time(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    value: &NOffsetDateTime,
) -> Result<Value, Error> {
    let value = value.0;
    let span = guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        offset_from(time)?;
        Ok(time - value)
    })?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// `Sub<Timestamp> for SystemTime` (`systemdatetime_timestamp.rs:25-37`).
fn system_time_minus_timestamp(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    value: &NTimestamp,
) -> Result<Value, Error> {
    let value = value.0;
    let span = guarded(ruby, || {
        minus_timestamp(system_time(seconds, nanoseconds)?, value)
    })?;
    Ok(frozen(ruby, NDuration(span)).as_value())
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "offset_date_time_from_system_time",
        function!(offset_date_time_from_system_time, 2),
    )?;
    native.define_singleton_method("utc_from_system_time", function!(utc_from_system_time, 2))?;
    native.define_singleton_method(
        "offset_date_time_to_system_time",
        function!(offset_date_time_to_system_time, 1),
    )?;
    native.define_singleton_method("utc_to_system_time", function!(utc_to_system_time, 1))?;
    native.define_singleton_method(
        "offset_date_time_with_system_time",
        function!(offset_date_time_with_system_time, 4),
    )?;
    native.define_singleton_method("utc_with_system_time", function!(utc_with_system_time, 4))?;
    native.define_singleton_method("system_time_signed", function!(system_time_signed, 4))?;
    native.define_singleton_method("system_time_minus_utc", function!(system_time_minus_utc, 3))?;
    native.define_singleton_method(
        "system_time_minus_offset_date_time",
        function!(system_time_minus_offset_date_time, 3),
    )?;
    native.define_singleton_method(
        "system_time_minus_timestamp",
        function!(system_time_minus_timestamp, 3),
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::time::{Duration, SystemTime};

    use super::{
        offset_from, since_epoch, system_from_offset, system_from_utc, system_time, utc_from,
        ADDING, LAST_HELD, SUBTRACTING,
    };
    use crate::{capture, Failure, Panic};
    use time::{OffsetDateTime, UtcDateTime};

    /// Seconds from the epoch past the last date this build holds: past
    /// the year 9999, or past 999,999 with large-dates.
    const FAR: i64 = if cfg!(feature = "large-dates") {
        40_000_000_000_000
    } else {
        400_000_000_000
    };

    /// The latest second after the epoch that `FAR` reaches in a
    /// `SystemTime` of this system: `FAR` where the system holds it, and
    /// where it ends first (Windows with large-dates), its own last second.
    const FARTHEST: i64 = if FAR < LAST_HELD.0 { FAR } else { LAST_HELD.0 };

    fn panic_of<T: std::fmt::Debug>(operation: impl FnOnce() -> T) -> String {
        match capture(operation) {
            Err(Panic(message)) => message,
            Ok(value) => panic!("did not panic: {value:?}"),
        }
    }

    fn refusal<T: std::fmt::Debug>(result: Result<T, Failure>) -> String {
        match result {
            Err(Failure::Range(message)) => message,
            other => panic!("not refused: {other:?}"),
        }
    }

    /// `SystemTime` plus or minus a `SignedDuration` answers as time's
    /// impls do where they answer, and refuses with the panic's text where
    /// they panic.
    #[test]
    fn signed_arithmetic_answers_or_refuses_as_time_does() {
        use time::SignedDuration;
        let epoch = SystemTime::UNIX_EPOCH;
        for duration in [
            SignedDuration::ZERO,
            SignedDuration::seconds(5),
            SignedDuration::seconds(-5),
            SignedDuration::new(1, 500),
            SignedDuration::MAX,
            SignedDuration::MIN,
        ] {
            for (operator, rust) in [
                (
                    "+",
                    (|t: SystemTime, d| t + d) as fn(SystemTime, SignedDuration) -> SystemTime,
                ),
                ("-", |t: SystemTime, d| t - d),
            ] {
                match capture(|| rust(epoch, duration)) {
                    Ok(time) => assert_eq!(super::signed(epoch, operator, duration).unwrap(), time),
                    Err(Panic(message)) => {
                        assert_eq!(refusal(super::signed(epoch, operator, duration)), message);
                    }
                }
            }
        }
    }

    /// `SystemTime - Timestamp` answers as time's impl does, and refuses
    /// with its panic's text where it panics.
    #[test]
    fn subtracting_a_timestamp_answers_or_refuses_as_time_does() {
        use time::Timestamp;
        for (seconds, timestamp) in [
            (0, Timestamp::UNIX_EPOCH),
            (86_400, Timestamp::UNIX_EPOCH),
            (-86_400, Timestamp::MAX),
            (FAR, Timestamp::MIN),
        ] {
            let Ok(time) = system_time(seconds, 0) else {
                continue;
            };
            match capture(|| time - timestamp) {
                Ok(span) => assert_eq!(super::minus_timestamp(time, timestamp).unwrap(), span),
                Err(Panic(message)) => {
                    assert_eq!(refusal(super::minus_timestamp(time, timestamp)), message);
                }
            }
        }
    }

    #[test]
    fn std_words_its_overflows_as_the_gem_does() {
        assert_eq!(
            panic_of(|| SystemTime::UNIX_EPOCH + Duration::from_secs(u64::MAX)),
            ADDING
        );
        assert_eq!(
            panic_of(|| SystemTime::UNIX_EPOCH - Duration::from_secs(u64::MAX)),
            SUBTRACTING
        );
    }

    /// What a `SystemTime` keeps of `nanoseconds`: all of them on Unix,
    /// and whole 100 ns intervals on Windows, which counts in them from
    /// 1601 (std `sys/pal/windows/time.rs`, `checked_dur2intervals`).
    const fn kept(nanoseconds: u32) -> u32 {
        if cfg!(windows) {
            nanoseconds - nanoseconds % 100
        } else {
            nanoseconds
        }
    }

    #[test]
    fn a_ruby_time_round_trips_through_system_time() {
        for (seconds, nanoseconds) in [
            (0, 0),
            (1, 5),
            (-1, 0),
            (-1, 999_999_999),
            (-86_401, 1),
            (1_700_000_000, 123),
            (1_700_000_000, 123_456_789),
        ] {
            assert_eq!(
                since_epoch(system_time(seconds, nanoseconds).unwrap()),
                (seconds, kept(nanoseconds))
            );
        }
    }

    /// `theirs`, what time did, and `ours`, what the gem does, agree: the
    /// gem answers what time answers, or refuses with the text time
    /// panicked with. Time panics exactly where `panics` says.
    fn agree<T: std::fmt::Debug + PartialEq>(
        theirs: Result<T, Panic>,
        ours: Result<T, Failure>,
        panics: bool,
    ) {
        match theirs {
            Ok(value) => {
                assert!(!panics, "time answered {value:?}");
                assert_eq!(ours.expect("answers"), value);
            }
            Err(Panic(message)) => {
                assert!(panics, "time panicked: {message}");
                assert_eq!(refusal(ours), message);
            }
        }
    }

    /// The last instant, and a step past it, which no `SystemTime` of this
    /// system holds.
    #[test]
    fn the_last_instant_a_system_time_holds_is_where_it_ends() {
        let last = system_time(LAST_HELD.0, LAST_HELD.1).expect("held");
        assert_eq!(last.checked_add(Duration::from_nanos(100)), None);
        if cfg!(windows) {
            assert_eq!(refusal(system_time(LAST_HELD.0, LAST_HELD.1 + 100)), ADDING);
            assert_eq!(refusal(system_time(LAST_HELD.0 + 1, 0)), ADDING);
        }
    }

    /// time's `From<SystemTime>` at the farthest `SystemTime` this system
    /// holds toward `FAR`. Where the system holds `FAR`, time panics, since
    /// it is past this build's range, and the gem refuses with the panic's
    /// text. Where the system ends first (Windows with large-dates, in the
    /// year 30828, short of the year 999,999), no `SystemTime` is past the
    /// range, so time answers and the gem answers the same.
    #[test]
    fn from_system_time_refuses_what_time_panics_on() {
        let far = system_time(FARTHEST, 0).unwrap();
        let past_the_range = FARTHEST == FAR;
        agree(
            capture(|| OffsetDateTime::from(far)),
            offset_from(far),
            past_the_range,
        );
        agree(
            capture(|| UtcDateTime::from(far)),
            utc_from(far),
            past_the_range,
        );
        let near = system_time(-1, 999_999_900).unwrap();
        assert_eq!(offset_from(near).unwrap(), OffsetDateTime::from(near));
        assert_eq!(offset_from(near).unwrap().unix_timestamp_nanos(), -100);
    }

    /// time's `From<OffsetDateTime>` and `From<UtcDateTime> for SystemTime`
    /// at the ends of the build's range. std panics where this system's
    /// `SystemTime` ends first, which is before the first date on Windows
    /// and, with large-dates, before the last, and the gem refuses with
    /// std's text.
    #[test]
    fn a_date_time_converts_to_a_system_time_where_one_exists() {
        let ends_first = cfg!(all(windows, feature = "large-dates"));
        for (utc, panics) in [
            (UtcDateTime::UNIX_EPOCH, false),
            (UtcDateTime::MAX, ends_first),
            (UtcDateTime::MIN, cfg!(windows)),
        ] {
            let offset = OffsetDateTime::from(utc);
            agree(
                capture(|| SystemTime::from(offset)),
                system_from_offset(offset),
                panics,
            );
            agree(
                capture(|| SystemTime::from(utc)),
                system_from_utc(utc),
                panics,
            );
        }
    }

    /// Before 1601 a Windows `SystemTime` does not exist, so std refuses it
    /// before time could.
    #[cfg(windows)]
    #[test]
    fn std_refuses_a_time_before_1601_on_windows() {
        assert_eq!(refusal(system_time(-400_000_000_000, 0)), SUBTRACTING);
        assert_eq!(refusal(system_time(-11_644_473_601, 0)), SUBTRACTING);
        assert!(system_time(-11_644_473_600, 0).is_ok());
        let year_one = OffsetDateTime::from_unix_timestamp(-62_135_596_800).unwrap();
        assert_eq!(refusal(super::system_from_offset(year_one)), SUBTRACTING);
    }

    /// Near `Date::MIN`, which only Unix's `SystemTime` reaches, time
    /// panics in one of two ways, and the gem refuses each with its text.
    #[cfg(not(windows))]
    #[test]
    fn from_system_time_refuses_what_time_panics_on_before_the_minimum() {
        let early = system_time(-FAR, 0).unwrap();
        assert_eq!(
            refusal(offset_from(early)),
            panic_of(|| OffsetDateTime::from(early))
        );
        let first = UtcDateTime::MIN.unix_timestamp();
        for seconds in [first, first - 1, first - 86_400] {
            let time = system_time(seconds, 0).unwrap();
            match capture(|| OffsetDateTime::from(time)) {
                Ok(value) => assert_eq!(offset_from(time).unwrap(), value),
                Err(Panic(message)) => assert_eq!(refusal(offset_from(time)), message),
            }
            match capture(|| UtcDateTime::from(time)) {
                Ok(value) => assert_eq!(utc_from(time).unwrap(), value),
                Err(Panic(message)) => assert_eq!(refusal(utc_from(time)), message),
            }
        }
        let near = system_time(-1, 999_999_999).unwrap();
        assert_eq!(offset_from(near).unwrap().unix_timestamp_nanos(), -1);
    }
}
