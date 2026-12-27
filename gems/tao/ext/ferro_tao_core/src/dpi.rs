// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The texts of dpi's panics, which the gem raises instead of calling into
//! one, as dpi 0.1.2 and std word them.

/// What dpi's scale conversions panic with for a scale factor that
/// `validate_scale_factor` refuses (dpi 0.1.2 `src/lib.rs:177`, `:268`,
/// `:411`, `:487`, `:563`, `:636`, `:815`, `:866`).
pub const BAD_SCALE_FACTOR: &str = "assertion failed: validate_scale_factor(scale_factor)";

/// `f64::clamp`'s refusal of a `min` above its `max`, or of either NaN,
/// whose text this copies (library/core/src/num/f64.rs, `clamp`).
///
/// # Errors
///
/// That text, for bounds `f64::clamp` would panic on.
pub fn check_clamp(min: f64, max: f64) -> Result<(), String> {
    if min <= max {
        Ok(())
    } else {
        Err(format!(
            "min > max, or either was NaN. min = {min:?}, max = {max:?}"
        ))
    }
}

#[cfg(test)]
mod tests {
    use super::BAD_SCALE_FACTOR;
    use crate::panic::{capture, Panic};
    use tao::dpi::{LogicalUnit, PhysicalSize, Size};

    #[test]
    fn the_scale_factor_refusal_is_dpis_text() {
        let refusal = capture(|| LogicalUnit::new(1.0).to_physical::<f64>(0.0)).err();
        assert_eq!(refusal, Some(Panic(BAD_SCALE_FACTOR.to_owned())));
    }

    /// The text `lib/ferro/tao/internal/dpi/record.rb` copies for
    /// `Ord::clamp`, which dpi's structs derive for an integer pixel type.
    #[test]
    fn the_ord_clamp_refusal_is_stds_text() {
        let refusal = capture(|| {
            PhysicalSize::new(1, 1).clamp(PhysicalSize::new(2, 0), PhysicalSize::new(1, 0))
        })
        .err();
        assert_eq!(
            refusal,
            Some(Panic("assertion failed: min <= max".to_owned()))
        );
    }

    #[test]
    fn the_clamp_refusal_is_stds_text() {
        let low = PhysicalSize::new(9.0, 1.0);
        let high = PhysicalSize::new(2.0, 5.0);
        let refusal = capture(|| Size::clamp(low, low, high, 1.0)).err();
        let expected = format!(
            "min > max, or either was NaN. min = {:?}, max = {:?}",
            9.0_f64, 2.0_f64
        );
        assert_eq!(refusal, Some(Panic(expected)));
    }
}
