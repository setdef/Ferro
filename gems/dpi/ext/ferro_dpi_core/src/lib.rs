// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The part of ferro-dpi's shared library that calls nothing in Ruby:
//! catching dpi's panics, and telling which of them an argument causes, with
//! the texts dpi 0.1.2 and std give them
//! (`gems/dpi/docs/contributors/design.md`, "What would panic"). It links no
//! Ruby, so its unit tests build a test binary of their own.

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// What dpi's scale conversions panic with for a scale factor that
/// `validate_scale_factor` refuses (dpi 0.1.2 `src/lib.rs:177`, `:268`,
/// `:411`, `:487`, `:563`, `:636`, `:815`, `:866`).
pub const BAD_SCALE_FACTOR: &str = "assertion failed: validate_scale_factor(scale_factor)";

/// What std's `Ord::clamp`, which dpi's structs derive for an integer pixel
/// type, panics with for a `min` above its `max`.
pub const BAD_ORD_CLAMP: &str = "assertion failed: min <= max";

/// How `f64::clamp`, which `Size::clamp` calls, words its refusal of a `min`
/// above its `max`, or of either NaN, before the two numbers
/// (library/core/src/num/f64.rs, `clamp`).
const BAD_FLOAT_CLAMP: &str = "min > max, or either was NaN. min = ";

/// A panic, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

impl Panic {
    /// Whether an argument caused the panic, as far as its message says, so
    /// that Ruby raises `ArgumentError` with it.
    #[must_use]
    pub fn blames_an_argument(&self) -> bool {
        self.0 == BAD_SCALE_FACTOR || self.0 == BAD_ORD_CLAMP || self.0.starts_with(BAD_FLOAT_CLAMP)
    }
}

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic `operation` raised.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation))
        .map_err(|payload| Panic(panic_message(payload.as_ref())))
}

/// The message a panic carried, worded as Rust's default panic hook words a
/// payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// `f64::clamp`'s refusal of a `min` above its `max`, or of either NaN,
/// whose text this copies, for a check before the call.
///
/// # Errors
///
/// That text, for bounds `f64::clamp` would panic on.
pub fn check_clamp(min: f64, max: f64) -> Result<(), String> {
    if min <= max {
        Ok(())
    } else {
        Err(format!("{BAD_FLOAT_CLAMP}{min:?}, max = {max:?}"))
    }
}

#[cfg(test)]
mod tests {
    use super::{capture, check_clamp, Panic, BAD_ORD_CLAMP, BAD_SCALE_FACTOR};
    use dpi::{LogicalUnit, PhysicalSize, Size};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 3), Ok(3));
    }

    #[test]
    fn capture_catches_a_panic_with_its_message() {
        let caught = capture(|| -> () { panic!("boom {}", 1) });
        assert_eq!(caught, Err(Panic("boom 1".to_owned())));
    }

    #[test]
    fn a_scale_factor_dpi_refuses_blames_an_argument() {
        let panic = capture(|| LogicalUnit::new(1.0).to_physical::<f64>(0.0)).unwrap_err();
        assert_eq!(panic.0, BAD_SCALE_FACTOR);
        assert!(panic.blames_an_argument());
    }

    #[test]
    fn a_clamp_of_integers_out_of_order_blames_an_argument() {
        let panic = capture(|| {
            PhysicalSize::new(1, 1).clamp(PhysicalSize::new(2, 0), PhysicalSize::new(1, 0))
        })
        .unwrap_err();
        assert_eq!(panic.0, BAD_ORD_CLAMP);
        assert!(panic.blames_an_argument());
    }

    #[test]
    fn a_size_clamp_out_of_order_blames_an_argument() {
        let low = PhysicalSize::new(9.0, 1.0);
        let high = PhysicalSize::new(2.0, 5.0);
        let panic = capture(|| Size::clamp(low, low, high, 1.0)).unwrap_err();
        assert_eq!(Err(panic.0.clone()), check_clamp(9.0, 2.0));
        assert!(panic.blames_an_argument());
    }

    #[test]
    fn a_clamp_in_order_is_not_refused() {
        assert_eq!(check_clamp(1.0, 2.0), Ok(()));
    }

    #[test]
    fn another_panic_blames_no_argument() {
        assert!(!Panic("boom".to_owned()).blames_an_argument());
    }
}
