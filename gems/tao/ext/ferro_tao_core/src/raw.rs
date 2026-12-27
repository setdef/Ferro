// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The parts of the values that cross to Ruby that need no Ruby: an
//! `Instant` as a count of nanoseconds, and tao's `Debug` text of a
//! `LineDelta`.

use std::time::{Duration, Instant};

use tao::event::MouseScrollDelta;

/// std's panic text for an `Instant` past its range, which `Instant + Duration`
/// panics with (library/std/src/time.rs, `impl Add<Duration> for Instant`).
const INSTANT_ADDING: &str = "overflow when adding duration to instant";

/// std's panic text for an `Instant` before its range.
const INSTANT_SUBTRACTING: &str = "overflow when subtracting duration from instant";

/// `instant` as nanoseconds from `now`, saturating at `i128`'s range,
/// which no two `Instant`s are apart.
#[must_use]
pub fn offset(instant: Instant, now: Instant) -> i128 {
    let nanos = |span: Duration| i128::try_from(span.as_nanos()).unwrap_or(i128::MAX);
    instant
        .checked_duration_since(now)
        .map_or_else(|| -nanos(now.duration_since(instant)), nanos)
}

/// The `Instant` `offset` nanoseconds from `now`.
///
/// # Errors
///
/// std's words for the panic, where `Instant` cannot hold it.
pub fn instant_after(now: Instant, offset: i128) -> Result<Instant, &'static str> {
    let whole = offset.unsigned_abs();
    let span = u64::try_from(whole / 1_000_000_000)
        .ok()
        .and_then(|seconds| {
            u32::try_from(whole % 1_000_000_000)
                .ok()
                .map(|rest| Duration::new(seconds, rest))
        });
    if offset >= 0 {
        span.and_then(|span| now.checked_add(span))
            .ok_or(INSTANT_ADDING)
    } else {
        span.and_then(|span| now.checked_sub(span))
            .ok_or(INSTANT_SUBTRACTING)
    }
}

/// `Native.line_delta_debug`: tao's derived `Debug` text of
/// `MouseScrollDelta::LineDelta(x, y)`, which prints each `f32` as Rust
/// does.
#[must_use]
pub fn line_delta_debug(x: f32, y: f32) -> String {
    format!("{:?}", MouseScrollDelta::LineDelta(x, y))
}

#[cfg(test)]
mod tests {
    use std::time::{Duration, Instant};

    use super::{line_delta_debug, offset, INSTANT_ADDING};

    /// The texts `lib/ferro/tao/mouse_button.rb` and `touch_phase.rb`
    /// build in Ruby are tao's derived `Debug`.
    #[test]
    fn the_button_and_phase_texts_are_taos() {
        use tao::event::{MouseButton, TouchPhase};
        assert_eq!(format!("{:?}", MouseButton::Other(4)), "Other(4)");
        assert_eq!(format!("{:?}", MouseButton::Middle), "Middle");
        assert_eq!(format!("{:?}", TouchPhase::Cancelled), "Cancelled");
    }

    /// The texts `lib/ferro/tao/mouse_scroll_delta.rb` builds in Ruby, and
    /// the `f32` text `line_delta_debug` writes, are tao's.
    #[test]
    fn the_mouse_scroll_delta_texts_are_taos() {
        use tao::dpi::PhysicalPosition;
        use tao::event::MouseScrollDelta;
        assert_eq!(line_delta_debug(0.1, -1.0), "LineDelta(0.1, -1.0)");
        assert_eq!(
            format!(
                "{:?}",
                MouseScrollDelta::PixelDelta(PhysicalPosition::new(0.0, 12.5))
            ),
            "PixelDelta(PhysicalPosition { x: 0.0, y: 12.5 })"
        );
    }

    #[test]
    fn an_offset_is_signed_nanoseconds_from_now() {
        let now = Instant::now();
        assert_eq!(offset(now + Duration::from_nanos(1_500), now), 1_500);
        assert_eq!(offset(now, now + Duration::from_millis(2)), -2_000_000);
    }

    #[test]
    fn the_overflow_text_is_stds() {
        let panic = std::panic::catch_unwind(|| Instant::now() + Duration::MAX)
            .expect_err("std panics past Instant's range");
        let message = panic
            .downcast_ref::<&str>()
            .map(|text| (*text).to_owned())
            .or_else(|| panic.downcast_ref::<String>().cloned())
            .unwrap();
        assert_eq!(message, INSTANT_ADDING);
    }
}
