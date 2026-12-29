// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The deadline of a write that waits until one.

/// The point `remaining` seconds after `now`, as `SetExtLinux::wait_until`
/// takes it.
///
/// A negative count is that far before `now`, as Rust code
/// reaches a past deadline with `Instant::now() - Duration`; taking every
/// past deadline as `now` would accept `-Infinity` and a deadline before
/// the clock's range, which no Rust caller can pass. A NaN or infinite
/// count, or one past the clock's range either way, fails with the message
/// Rust panics with for it, since Rust code builds such an `Instant` with
/// `Instant::now() + Duration` or `- Duration` (core
/// `Duration::try_from_secs_f64`, std `Instant`'s `Add` and `Sub`).
///
/// # Errors
///
/// The message Rust panics with, for a count it can't make an `Instant` of.
pub fn deadline(now: std::time::Instant, remaining: f64) -> Result<std::time::Instant, String> {
    let seconds = |count: f64| {
        std::time::Duration::try_from_secs_f64(count).map_err(|error| error.to_string())
    };
    if remaining < 0.0 {
        return now
            .checked_sub(seconds(-remaining)?)
            .ok_or_else(|| "overflow when subtracting duration from instant".to_owned());
    }
    now.checked_add(seconds(remaining)?)
        .ok_or_else(|| "overflow when adding duration to instant".to_owned())
}

#[cfg(test)]
mod tests {
    use super::deadline;
    use crate::tests::panic_text;
    use std::time::{Duration, Instant};

    #[test]
    fn deadline_adds_the_remaining_seconds() {
        let now = Instant::now();
        assert_eq!(deadline(now, 1.5), Ok(now + Duration::from_millis(1500)));
        assert_eq!(deadline(now, 0.0), Ok(now));
    }

    /// A past deadline is the `Instant` that many seconds before now, as
    /// `Instant::now() - Duration` gives a Rust caller.
    #[test]
    fn deadline_in_the_past_is_that_far_before_now() {
        let now = Instant::now();
        let expected = now
            .checked_sub(Duration::from_secs(3))
            .ok_or_else(|| "overflow when subtracting duration from instant".to_owned());
        assert_eq!(deadline(now, -3.0), expected);
        assert_eq!(deadline(now, -0.0), Ok(now));
    }

    #[test]
    fn deadline_refuses_what_an_instant_cannot_hold() {
        let now = Instant::now();
        let too_big = "cannot convert float seconds to Duration: value is either too big or NaN";
        assert_eq!(deadline(now, f64::NAN), Err(too_big.to_owned()));
        assert_eq!(deadline(now, f64::INFINITY), Err(too_big.to_owned()));
        // How far an Instant reaches is the platform's: Unix keeps signed
        // seconds, so 1e19 overflows there, while Windows keeps a Duration,
        // which holds it. Either way the deadline is what Instant itself
        // gives, with std's own overflow message.
        let huge = 1.0e19;
        let expected = now
            .checked_add(Duration::from_secs_f64(huge))
            .ok_or_else(|| "overflow when adding duration to instant".to_owned());
        assert_eq!(deadline(now, huge), expected);
        #[cfg(unix)]
        assert_eq!(
            deadline(now, huge),
            Err("overflow when adding duration to instant".to_owned())
        );
    }

    /// `deadline` refuses what `Instant + Duration::from_secs_f64` would
    /// panic on, with the panic's own text (core `Duration::from_secs_f64`,
    /// std `Instant`'s `Add`), which Ruby raises as `RangeError`.
    #[test]
    fn deadline_refusals_carry_the_panics_text() {
        let now = Instant::now();
        for seconds in [f64::NAN, f64::INFINITY] {
            let panicked = panic_text(|| now + Duration::from_secs_f64(seconds));
            assert!(panicked.is_some());
            assert_eq!(deadline(now, seconds).err(), panicked);
        }
        #[cfg(unix)]
        {
            let panicked = panic_text(|| now + Duration::from_secs_f64(1.0e19));
            assert!(panicked.is_some());
            assert_eq!(deadline(now, 1.0e19).err(), panicked);
        }
        // A deadline in the past: Rust code reaches it by subtracting, which
        // panics for an infinite Duration, and for one that reaches back
        // further than an Instant holds, which 1e19 seconds, past 2**63, does
        // on every platform: Unix and macOS keep signed 64-bit seconds, and
        // Windows a Duration from its counter's start. `Sub::sub` is the `-`
        // operator, spelled so that Clippy lets the test drive its panic.
        for seconds in [f64::INFINITY, 1.0e19] {
            let panicked = panic_text(|| std::ops::Sub::sub(now, Duration::from_secs_f64(seconds)));
            assert!(panicked.is_some());
            assert_eq!(deadline(now, -seconds).err(), panicked);
        }
    }
}
