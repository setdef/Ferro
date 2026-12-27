// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `timestamp` module does without calling Ruby.

use std::time::SystemTime;

use time::ext::SystemTimeExt;
use time::{OffsetDateTime, SignedDuration, Timestamp};

use crate::duration;
use crate::system_time::system_after_epoch;
use crate::Failure;

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic messages of time 0.3.55's Timestamp
//   conversions (src/interop/offsetdatetime_timestamp.rs:63-78,
//   src/interop/systemdatetime_timestamp.rs:67-86) and of the
//   SignedDuration operators its SystemTime subtraction uses
//   (src/signed_duration.rs:1471-1483, :1561-1573,
//   src/interop/systemdatetime_timestamp.rs:12-37)

/// What `Result::expect` panics with in `From<OffsetDateTime> for
/// Timestamp`, before the error's `Debug` text.
pub const FROM_OFFSET: &str = "local datetime out of valid range for `Timestamp`";

/// What `Result::expect` panics with in `From<SystemTime> for Timestamp`,
/// before the error's `Debug` text.
pub const FROM_SYSTEM_TIME: &str = "SystemTime value is out of valid range";

/// What `Result::expect` panics with when `SignedDuration`'s
/// `TryFrom<std::time::Duration>` fails inside its `Add` and `Sub` with a
/// std `Duration`: the message, then the error's `Debug` text.
pub const CONVERTING: &str =
    "overflow converting `std::time::Duration` to `time::SignedDuration`: ConversionRange";

// SPDX-SnippetEnd

/// `From<SystemTime> for Timestamp`, refusing what it panics on
/// (`systemdatetime_timestamp.rs:67-86`).
///
/// It takes the span since the epoch, steps back a second for a negative
/// fraction, and builds the timestamp with `Timestamp::new`, whose failure its
/// `expect` turns into a panic. The step back overflows only at the span
/// `i64::MIN`, which time's `signed_duration_since` saturates to, and which no
/// timestamp holds; Rust's arithmetic would panic in a debug build and wrap
/// into the same failure in a release build, so the gem names the failure.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn timestamp_from_system(time: SystemTime) -> Result<Timestamp, Failure> {
    let span = time.signed_duration_since(SystemTime::UNIX_EPOCH);
    let seconds = if span.subsec_nanoseconds() < 0 {
        span.whole_seconds().checked_sub(1).unwrap_or(i64::MAX)
    } else {
        span.whole_seconds()
    };
    if let Err(range) = Timestamp::from_seconds(seconds) {
        return Err(Failure::Range(format!("{FROM_SYSTEM_TIME}: {range:?}")));
    }
    Ok(Timestamp::from(time))
}

/// `From<OffsetDateTime> for Timestamp`, refusing what it panics on
/// (`offsetdatetime_timestamp.rs:63-78`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn timestamp_from_offset(datetime: OffsetDateTime) -> Result<Timestamp, Failure> {
    if let Err(range) = Timestamp::from_seconds(datetime.unix_timestamp()) {
        return Err(Failure::Range(format!("{FROM_OFFSET}: {range:?}")));
    }
    Ok(Timestamp::from(datetime))
}

/// `From<Timestamp> for SystemTime`.
///
/// `From<Timestamp> for SystemTime`, which adds the span since the epoch
/// to `UNIX_EPOCH` (`systemdatetime_timestamp.rs:88-97`) and so panics
/// where `SystemTime` is narrower than a timestamp (Windows, before 1601).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn system_from_timestamp(value: Timestamp) -> Result<SystemTime, Failure> {
    system_after_epoch(value - Timestamp::UNIX_EPOCH)?;
    Ok(SystemTime::from(value))
}

/// `Timestamp - SystemTime`.
///
/// `Timestamp - SystemTime`, refusing what its `SignedDuration` steps
/// panic on (`systemdatetime_timestamp.rs:12-23`): a `SystemTime` far from
/// the epoch gives a span that, taken from or added to the timestamp's,
/// leaves `SignedDuration`'s range.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn difference_from_system(
    value: Timestamp,
    time: SystemTime,
) -> Result<SignedDuration, Failure> {
    let from_epoch = value - Timestamp::UNIX_EPOCH;
    let convert = |span: std::time::Duration| {
        SignedDuration::try_from(span).map_err(|_| Failure::Range(CONVERTING.to_owned()))
    };
    match time.duration_since(SystemTime::UNIX_EPOCH) {
        Ok(after) => duration::sub(from_epoch, convert(after)?)?,
        Err(before) => duration::add(from_epoch, convert(before.duration())?)?,
    };
    Ok(value - time)
}

#[cfg(test)]
mod tests {
    use std::time::{Duration, SystemTime};

    use time::{OffsetDateTime, SignedDuration, Timestamp, UtcOffset};

    use super::{
        difference_from_system, system_from_timestamp, timestamp_from_offset, timestamp_from_system,
    };
    use crate::system_time::{system_time, ADDING, LAST_HELD};
    use crate::{capture, Failure, Panic};

    /// What time panics with for `operation`, if it does.
    fn panic_of<T>(operation: impl FnOnce() -> T) -> Option<String> {
        capture(operation).err().map(|Panic(message)| message)
    }

    /// The text of a refusal, or `None` for an answer.
    fn refusal<T>(result: &Result<T, Failure>) -> Option<String> {
        match result {
            Err(Failure::Range(message)) => Some(message.clone()),
            Err(other) => panic!("not a refusal: {other:?}"),
            Ok(_) => None,
        }
    }

    /// A deterministic stream of numbers, so a failure repeats.
    struct Stream(u64);

    impl Stream {
        const fn next(&mut self) -> u64 {
            self.0 ^= self.0 << 13;
            self.0 ^= self.0 >> 7;
            self.0 ^= self.0 << 17;
            self.0
        }

        /// A number from `low` to `high`, both included.
        fn between(&mut self, low: i64, high: i64) -> i64 {
            let span = u64::try_from(i128::from(high) - i128::from(low) + 1).expect("a span");
            low.checked_add(i64::try_from(self.next() % span).expect("below the span"))
                .expect("below high")
        }

        /// A fraction of a second, in nanoseconds.
        fn nanoseconds(&mut self) -> u32 {
            u32::try_from(self.between(0, 999_999_999)).expect("a nanosecond")
        }

        /// Whether the stream's next number is even.
        const fn coin(&mut self) -> bool {
            self.next() & 1 == 0
        }
    }

    #[test]
    fn from_offset_refuses_what_time_panics_on() {
        let mut stream = Stream(0x9E37_79B9_7F4A_7C15);
        for _ in 0..4_000 {
            let seconds = if stream.coin() {
                Timestamp::MAX.as_seconds() + stream.between(-100_000, 100_000)
            } else {
                Timestamp::MIN.as_seconds() + stream.between(-100_000, 100_000)
            };
            let offset = UtcOffset::from_whole_seconds(
                i32::try_from(stream.between(-93_599, 93_599)).expect("an offset"),
            )
            .expect("in range");
            let Ok(utc) = OffsetDateTime::from_unix_timestamp(seconds) else {
                continue;
            };
            let Some(local) = utc.checked_to_offset(offset) else {
                continue;
            };
            let nanos = stream.nanoseconds();
            let datetime = local.replace_nanosecond(nanos).expect("in range");
            let theirs = panic_of(|| Timestamp::from(datetime));
            let ours = timestamp_from_offset(datetime);
            assert_eq!(refusal(&ours), theirs, "{datetime:?}");
            if theirs.is_none() {
                assert_eq!(ours.expect("answers"), Timestamp::from(datetime));
            }
        }
    }

    #[test]
    fn from_offset_names_the_error_as_expect_does() {
        let datetime = OffsetDateTime::new_in_offset(
            time::Date::MAX,
            time::Time::MAX,
            UtcOffset::from_hms(-1, 0, 0).expect("in range"),
        );
        let message = refusal(&timestamp_from_offset(datetime)).expect("refused");
        assert!(message.starts_with("local datetime out of valid range for `Timestamp`: "));
        assert_eq!(panic_of(|| Timestamp::from(datetime)), Some(message));
    }

    /// A `SystemTime` `seconds` and `nanoseconds` from the epoch, or
    /// `None` where std cannot hold it (Windows, before 1601).
    fn instant(seconds: i64, nanoseconds: u32) -> Option<SystemTime> {
        system_time(seconds, nanoseconds).ok()
    }

    #[test]
    fn from_system_time_refuses_what_time_panics_on() {
        let mut stream = Stream(0xD1B5_4A32_D192_ED03);
        let ends = [
            i64::MIN,
            i64::MAX,
            Timestamp::MAX.as_seconds(),
            Timestamp::MIN.as_seconds(),
        ];
        for _ in 0..4_000 {
            let near = ends[(stream.next() % 4) as usize];
            let seconds = if near.unsigned_abs() > 1 << 40 {
                near.saturating_add(stream.between(-1_000_000, 0).saturating_abs())
                    .saturating_add(if near < 0 { 1_000_000 } else { -1_000_000 })
            } else {
                near + stream.between(-100_000, 100_000)
            };
            let nanos = stream.nanoseconds();
            let Some(time) = instant(seconds, nanos) else {
                continue;
            };
            let theirs = panic_of(|| Timestamp::from(time));
            let ours = timestamp_from_system(time);
            // A debug build panics on the one span release builds wrap
            // (`i64::MIN` seconds with a fraction); the gem names the
            // failure a release build gives, so only a release build
            // compares the text.
            if cfg!(debug_assertions) && seconds == i64::MIN && nanos != 0 {
                assert!(refusal(&ours).is_some());
                continue;
            }
            assert_eq!(refusal(&ours), theirs, "{seconds} {nanos}");
            if theirs.is_none() {
                assert_eq!(ours.expect("answers"), Timestamp::from(time));
            }
        }
    }

    #[test]
    fn a_system_time_at_the_ends_of_the_range_converts() {
        let last_second = Timestamp::MAX.as_seconds();
        assert_eq!(
            last_second,
            if cfg!(feature = "large-dates") {
                time::UtcDateTime::MAX.unix_timestamp()
            } else {
                253_402_300_799
            }
        );
        // The last instant of the build's range, or where this system's
        // `SystemTime` ends first (Windows with large-dates, in the year
        // 30828), its own last instant.
        let (seconds, nanoseconds) = if LAST_HELD.0 < last_second {
            LAST_HELD
        } else {
            (last_second, 999_999_999)
        };
        let max = instant(seconds, nanoseconds).expect("held");
        assert_eq!(
            timestamp_from_system(max).expect("in range").as_seconds(),
            seconds
        );
        match instant(last_second + 1, 0) {
            Some(past) => assert!(timestamp_from_system(past).is_err()),
            None => assert_eq!(
                refusal(&system_time(last_second + 1, 0)),
                Some(ADDING.to_owned())
            ),
        }
        if let Some(furthest) = instant(i64::MIN, 5) {
            assert!(matches!(
                timestamp_from_system(furthest),
                Err(Failure::Range(message))
                    if message.starts_with("SystemTime value is out of valid range: ")
            ));
        }
        let min = instant(Timestamp::MIN.as_seconds(), 0);
        if let Some(min) = min {
            assert_eq!(
                timestamp_from_system(min).expect("in range"),
                Timestamp::MIN
            );
        }
    }

    #[test]
    fn subtracting_a_far_system_time_refuses_what_time_panics_on() {
        let mut stream = Stream(0x2545_F491_4F6C_DD1D);
        let stamps = [
            Timestamp::MIN,
            Timestamp::MAX,
            Timestamp::UNIX_EPOCH,
            Timestamp::new(1_546_398_245, 5).expect("in range"),
        ];
        let bounds = [i64::MAX, i64::MIN, i64::MAX / 2, i64::MIN / 2];
        for _ in 0..4_000 {
            let stamp = stamps[(stream.next() % 4) as usize];
            let bound = bounds[(stream.next() % 4) as usize];
            let seconds = bound.saturating_add(stream.between(-400_000_000_000, 400_000_000_000));
            let Some(time) = instant(seconds, stream.nanoseconds()) else {
                continue;
            };
            let theirs = panic_of(|| stamp - time);
            let ours = difference_from_system(stamp, time);
            assert_eq!(refusal(&ours), theirs, "{stamp} {seconds}");
            if theirs.is_none() {
                assert_eq!(ours.expect("answers"), stamp - time);
            }
        }
    }

    #[test]
    fn std_words_the_conversions_the_difference_relies_on() {
        let big = Duration::new(u64::MAX, 0);
        assert_eq!(
            panic_of(|| SignedDuration::MAX + big),
            Some(super::CONVERTING.to_owned())
        );
        let max = SignedDuration::MAX;
        assert_eq!(
            panic_of(|| max + Duration::from_secs(1)),
            Some("overflow when adding durations".to_owned())
        );
        assert_eq!(
            panic_of(|| SignedDuration::MIN - Duration::from_secs(1)),
            Some("overflow when subtracting durations".to_owned())
        );
    }

    #[test]
    fn a_timestamp_converts_to_a_system_time_where_one_exists() {
        for stamp in [
            Timestamp::UNIX_EPOCH,
            Timestamp::MAX,
            Timestamp::MIN,
            Timestamp::new(-1, 1).expect("in range"),
        ] {
            match (
                capture(|| SystemTime::from(stamp)),
                system_from_timestamp(stamp),
            ) {
                (Ok(theirs), Ok(ours)) => assert_eq!(theirs, ours),
                (Err(Panic(message)), Err(Failure::Range(ours))) => assert_eq!(message, ours),
                other => panic!("they differ: {other:?}"),
            }
        }
    }

    /// Windows counts a `SystemTime` from 1601, so std refuses anything
    /// before it, and a timestamp before 1601 has no `SystemTime` there.
    #[cfg(windows)]
    #[test]
    fn a_timestamp_before_1601_has_no_system_time_on_windows() {
        let before = Timestamp::new(-11_644_473_601, 0).expect("in range");
        assert!(matches!(
            system_from_timestamp(before),
            Err(Failure::Range(message)) if message == crate::system_time::SUBTRACTING
        ));
        assert_eq!(
            panic_of(|| SystemTime::from(before)),
            Some(crate::system_time::SUBTRACTING.to_owned())
        );
        let epoch_of_1601 = Timestamp::new(-11_644_473_600, 0).expect("in range");
        assert!(system_from_timestamp(epoch_of_1601).is_ok());
    }

    #[test]
    fn a_timestamp_is_displayed_as_time_displays_it() {
        assert_eq!(
            Timestamp::new(-1, 500_000_000)
                .expect("in range")
                .to_string(),
            "-0.5"
        );
        assert_eq!(format!("{:?}", Timestamp::UNIX_EPOCH), "0");
    }
}
