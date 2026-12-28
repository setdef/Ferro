// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! What the event functions answer that needs nothing of Ruby's:
//!
//! crossbeam's error and `Debug` texts, and the deadlines and timeouts that
//! `Instant` and `Duration` refuse (global-hotkey 0.11.0
//! `src/lib.rs:83-133`, crossbeam-channel 0.5.17).

use std::time::{Duration, Instant};

use crossbeam_channel::{RecvError, RecvTimeoutError, TryRecvError};
use global_hotkey::GlobalHotKeyEvent;

use crate::error::Failure;

/// The class under `GlobalHotKeyEventReceiver` for one of crossbeam's
/// receive errors, with crossbeam's `Display` text.
pub fn receive_failure(class: &str, message: &impl ToString) -> Failure {
    Failure::new(
        format!("GlobalHotKeyEventReceiver::{class}"),
        message.to_string(),
    )
}

/// `receive_error_text` for a Rust string.
#[must_use]
pub fn error_text(path: &str) -> Option<String> {
    Some(match path {
        "RecvError" => RecvError.to_string(),
        "TryRecvError::Empty" => TryRecvError::Empty.to_string(),
        "TryRecvError::Disconnected" => TryRecvError::Disconnected.to_string(),
        "RecvTimeoutError::Timeout" => RecvTimeoutError::Timeout.to_string(),
        "RecvTimeoutError::Disconnected" => RecvTimeoutError::Disconnected.to_string(),
        _ => return None,
    })
}

/// `recv_error_into` for a Rust string.
#[must_use]
pub fn converted_text(target: &str) -> Option<String> {
    match target {
        "try_recv" => Some(TryRecvError::from(RecvError).to_string()),
        "recv_timeout" => Some(RecvTimeoutError::from(RecvError).to_string()),
        _ => None,
    }
}

/// The `Duration` of `seconds`, or the text `Duration::from_secs_f64`
/// panics with for it (`a_bad_timeout_has_the_panics_text` pins it).
///
/// # Errors
///
/// The panic's text, for a negative, NaN, or too large count.
pub fn timeout(seconds: f64) -> Result<Duration, String> {
    Duration::try_from_secs_f64(seconds).map_err(|reason| reason.to_string())
}

/// The point `remaining` seconds after `now`, as a deadline for
/// `recv_deadline`.
///
/// A negative count is a deadline already past. A NaN or infinite count, or
/// one past the clock's range, fails with the message Rust gives for it
/// (core `Duration::try_from_secs_f64`, std `Instant + Duration`), since no
/// `Instant` stands for it.
///
/// # Errors
///
/// Rust's message for a count no `Instant` stands for.
pub fn instant_after(now: Instant, remaining: f64) -> Result<Instant, String> {
    let remaining = if remaining < 0.0 { 0.0 } else { remaining };
    let duration = Duration::try_from_secs_f64(remaining).map_err(|reason| reason.to_string())?;
    now.checked_add(duration)
        .ok_or_else(|| "overflow when adding duration to instant".to_owned())
}

/// `receiver_iter_debug` for a Rust string, formatting the real iterator.
#[must_use]
pub fn iter_debug(kind: &str) -> Option<String> {
    let receiver = GlobalHotKeyEvent::receiver();
    Some(match kind {
        "iter" => format!("{:?}", receiver.iter()),
        "try_iter" => format!("{:?}", receiver.try_iter()),
        "into_iter" => format!("{:?}", receiver.clone().into_iter()),
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::{converted_text, error_text, instant_after, iter_debug, timeout};
    use std::time::{Duration, Instant};

    #[test]
    fn a_deadline_is_the_remaining_seconds_after_now() {
        let now = Instant::now();
        assert_eq!(
            instant_after(now, 1.5),
            Ok(now + Duration::from_millis(1500))
        );
        assert_eq!(instant_after(now, 0.0), Ok(now));
    }

    #[test]
    fn a_deadline_already_past_is_now() {
        let now = Instant::now();
        assert_eq!(instant_after(now, -3.0), Ok(now));
        assert_eq!(instant_after(now, -0.0), Ok(now));
    }

    /// A deadline `Instant + Duration::from_secs_f64` would panic on is
    /// refused with the text of that panic, which the real panic gives
    /// here.
    #[test]
    fn a_deadline_no_instant_holds_has_the_panics_text() {
        let now = Instant::now();
        for seconds in [f64::NAN, f64::INFINITY, 1e300] {
            let panic = std::panic::catch_unwind(|| now + Duration::from_secs_f64(seconds))
                .expect_err("the sum panics");
            let text = panic
                .downcast_ref::<String>()
                .cloned()
                .or_else(|| panic.downcast_ref::<&str>().map(|text| (*text).to_owned()));
            assert_eq!(instant_after(now, seconds).err(), text);
        }
        // How far an Instant reaches is the platform's: Unix keeps signed
        // seconds, so 1e19 overflows there.
        #[cfg(unix)]
        assert_eq!(
            instant_after(now, 1.0e19).err().as_deref(),
            Some("overflow when adding duration to instant")
        );
    }

    /// A timeout `Duration::from_secs_f64` would panic on is refused with
    /// the text of that panic, which the real panic gives here.
    #[test]
    fn a_bad_timeout_has_the_panics_text() {
        for seconds in [-1.0, f64::NAN, 1e20] {
            let panic = std::panic::catch_unwind(|| Duration::from_secs_f64(seconds))
                .expect_err("from_secs_f64 panics");
            let text = panic
                .downcast_ref::<String>()
                .cloned()
                .or_else(|| panic.downcast_ref::<&str>().map(|text| (*text).to_owned()));
            assert_eq!(timeout(seconds).err(), text);
        }
        assert_eq!(
            timeout(-1.0).err().as_deref(),
            Some("cannot convert float seconds to Duration: value is negative")
        );
        assert_eq!(timeout(1.5), Ok(Duration::from_millis(1500)));
    }

    #[test]
    fn a_states_and_an_events_debug_are_global_hotkeys() {
        use global_hotkey::{GlobalHotKeyEvent, HotKeyState};
        assert_eq!(format!("{:?}", HotKeyState::Released), "Released");
        let event = GlobalHotKeyEvent {
            id: 7,
            state: HotKeyState::Pressed,
        };
        assert_eq!(
            format!("{event:?}"),
            "GlobalHotKeyEvent { id: 7, state: Pressed }"
        );
        assert_eq!(
            format!("{:?}", GlobalHotKeyEvent::receiver()),
            "Receiver { .. }"
        );
    }

    #[test]
    fn each_receiver_iterator_has_crossbeams_debug_text() {
        assert_eq!(iter_debug("iter").as_deref(), Some("Iter { .. }"));
        assert_eq!(iter_debug("try_iter").as_deref(), Some("TryIter { .. }"));
        assert_eq!(iter_debug("into_iter").as_deref(), Some("IntoIter { .. }"));
        assert_eq!(iter_debug("recv"), None);
    }

    #[test]
    fn each_receive_error_has_crossbeams_display_text() {
        let texts = [
            (
                "RecvError",
                "receiving on an empty and disconnected channel",
            ),
            ("TryRecvError::Empty", "receiving on an empty channel"),
            (
                "TryRecvError::Disconnected",
                "receiving on an empty and disconnected channel",
            ),
            (
                "RecvTimeoutError::Timeout",
                "timed out waiting on receive operation",
            ),
            (
                "RecvTimeoutError::Disconnected",
                "channel is empty and disconnected",
            ),
        ];
        for (path, text) in texts {
            assert_eq!(error_text(path).as_deref(), Some(text));
        }
        assert_eq!(error_text("Nope"), None);
    }

    #[test]
    fn a_recv_error_converts_to_a_disconnected_with_crossbeams_text() {
        assert_eq!(
            converted_text("try_recv").as_deref(),
            Some("receiving on an empty and disconnected channel")
        );
        assert_eq!(
            converted_text("recv_timeout").as_deref(),
            Some("channel is empty and disconnected")
        );
        assert_eq!(converted_text("recv"), None);
    }
}
