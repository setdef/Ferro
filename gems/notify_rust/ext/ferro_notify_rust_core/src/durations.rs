// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The seconds Ruby gives for a `Duration`, refused with core's own text
//! where `Duration::from_secs_f64` would panic
//! (`docs/contributors/design/translation.md`, "The error rule").

/// The `Duration` of `seconds`, or the text `Duration::from_secs_f64`
/// panics with for them: core's `from_secs_f64` panics with
/// `try_from_secs_f64`'s error, formatted by `Display`.
///
/// # Errors
///
/// That text.
pub fn duration_from_secs(seconds: f64) -> Result<std::time::Duration, String> {
    std::time::Duration::try_from_secs_f64(seconds).map_err(|failure| failure.to_string())
}

/// The delay UN's `schedule_raw` gives `Duration::from_secs_f64`, or the
/// text that call panics with (`src/macos/unusernotifications.rs:293-307`).
///
/// It is the seconds from `now` to `timestamp`, at least 0.1, where `max`
/// answers the 0.1 for a NaN. `schedule_raw` refuses the timestamps this refuses.
///
/// # Errors
///
/// That text.
pub fn schedule_delay(timestamp: f64, now: f64) -> Result<std::time::Duration, String> {
    duration_from_secs((timestamp - now).max(0.1))
}

#[cfg(test)]
mod tests {
    use super::{duration_from_secs, schedule_delay};
    use crate::{capture, Panic};
    use std::time::Duration;

    /// The error rule in `docs/contributors/design/translation.md`: the text
    /// `ArgumentError` carries is the one the real `Duration::from_secs_f64`
    /// panics with.
    #[test]
    fn a_duration_core_would_panic_on_is_refused_with_the_panics_text() {
        for seconds in [-1.0, f64::NAN, f64::INFINITY, f64::NEG_INFINITY, 1e300] {
            let panicked = capture(|| Duration::from_secs_f64(seconds));
            let Err(Panic(message)) = panicked else {
                panic!("from_secs_f64({seconds}) did not panic");
            };
            assert_eq!(duration_from_secs(seconds), Err(message), "{seconds}");
        }
        assert_eq!(duration_from_secs(1.5), Ok(Duration::from_millis(1500)));
    }

    /// The same rule for UN's `schedule_raw`
    /// (`src/macos/unusernotifications.rs:302-304`): a timestamp whose delay
    /// `Duration::from_secs_f64` panics on is refused with the panic's text,
    /// and one it takes is not, a NaN or a negative infinity included, which
    /// `max` turns into the 0.1 minimum.
    #[test]
    fn a_schedule_delay_core_would_panic_on_is_refused_with_the_panics_text() {
        let now = 1_700_000_000.0_f64;
        for timestamp in [f64::INFINITY, 1e300, 2e19] {
            let panicked = capture(|| Duration::from_secs_f64((timestamp - now).max(0.1)));
            let Err(Panic(message)) = panicked else {
                panic!("from_secs_f64 did not panic for {timestamp}");
            };
            assert_eq!(schedule_delay(timestamp, now), Err(message), "{timestamp}");
        }
        for timestamp in [f64::NAN, f64::NEG_INFINITY, 0.0, now, now + 5.0, 1e19] {
            let delay = Duration::from_secs_f64((timestamp - now).max(0.1));
            assert_eq!(schedule_delay(timestamp, now), Ok(delay), "{timestamp}");
        }
    }
}
