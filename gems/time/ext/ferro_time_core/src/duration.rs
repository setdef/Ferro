// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `duration` module does without calling Ruby.

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic messages and conditions of time 0.3.55's
//   SignedDuration (src/signed_duration.rs:443-861, :1457-1716)

// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `SignedDuration` (time 0.3.55 `src/signed_duration.rs`).
//!
//! Every operation time documents as panicking is refused first, with
//! `RangeError` and the message time's `expect` or `panic!` carries, by
//! checking the condition time checks
//! (`gems/time/docs/contributors/design.md`, "Panics"). The tests drive each
//! real operation into its panic and compare messages.

use std::fmt;

use time::SignedDuration;

use crate::calendar::unknown;
use crate::Failure;

/// The message of every constructor's overflow.
pub const CONSTRUCTING: &str = "overflow constructing `time::SignedDuration`";

/// `SignedDuration::new` (`:443-466`), refusing its overflow.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn new(seconds: i64, nanoseconds: i32) -> Result<SignedDuration, Failure> {
    seconds
        .checked_add(i64::from(nanoseconds) / 1_000_000_000)
        .ok_or_else(|| Failure::Range(CONSTRUCTING.to_owned()))?;
    Ok(SignedDuration::new(seconds, nanoseconds))
}

/// `weeks`, `days`, `hours`, `minutes` (`:490-565`), refusing the
/// overflow of their `checked_mul`; `seconds` to `nanoseconds` cannot
/// overflow (`:567-835`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn unit(name: &str, value: i64) -> Result<SignedDuration, Failure> {
    let per = |seconds: i64| {
        value
            .checked_mul(seconds)
            .map(|_| ())
            .ok_or_else(|| Failure::Range(CONSTRUCTING.to_owned()))
    };
    Ok(match name {
        "weeks" => {
            per(604_800)?;
            SignedDuration::weeks(value)
        }
        "days" => {
            per(86_400)?;
            SignedDuration::days(value)
        }
        "hours" => {
            per(3_600)?;
            SignedDuration::hours(value)
        }
        "minutes" => {
            per(60)?;
            SignedDuration::minutes(value)
        }
        "seconds" => SignedDuration::seconds(value),
        "milliseconds" => SignedDuration::milliseconds(value),
        "microseconds" => SignedDuration::microseconds(value),
        "nanoseconds" => SignedDuration::nanoseconds(value),
        other => return Err(unknown("SignedDuration", other)),
    })
}

/// `nanoseconds_i128` (`:844-861`), refusing seconds past `i64`.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn nanoseconds_i128(nanoseconds: i128) -> Result<SignedDuration, Failure> {
    i64::try_from(nanoseconds / 1_000_000_000)
        .map_err(|_| Failure::Range(CONSTRUCTING.to_owned()))?;
    Ok(SignedDuration::nanoseconds_i128(nanoseconds))
}

/// `seconds_f64` (`:612-633`), refusing NaN and overflow with its two
/// messages.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn seconds_f64(seconds: f64) -> Result<SignedDuration, Failure> {
    SignedDuration::checked_seconds_f64(seconds).ok_or_else(|| {
        Failure::Range(if seconds.is_nan() {
            "passed NaN to `time::SignedDuration::seconds_f64`".to_owned()
        } else {
            CONSTRUCTING.to_owned()
        })
    })
}

/// `seconds_f32` (`:635-659`), likewise.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn seconds_f32(seconds: f32) -> Result<SignedDuration, Failure> {
    SignedDuration::checked_seconds_f32(seconds).ok_or_else(|| {
        Failure::Range(if seconds.is_nan() {
            "passed NaN to `time::SignedDuration::seconds_f32`".to_owned()
        } else {
            CONSTRUCTING.to_owned()
        })
    })
}

/// `Add` (`:1457-1469`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn add(left: SignedDuration, right: SignedDuration) -> Result<SignedDuration, Failure> {
    left.checked_add(right)
        .ok_or_else(|| Failure::Range("overflow when adding durations".to_owned()))
}

/// `Sub` (`:1547-1559`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn sub(left: SignedDuration, right: SignedDuration) -> Result<SignedDuration, Failure> {
    left.checked_sub(right)
        .ok_or_else(|| Failure::Range("overflow when subtracting durations".to_owned()))
}

/// `Neg` (`:1534-1545`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn neg(value: SignedDuration) -> Result<SignedDuration, Failure> {
    value
        .checked_neg()
        .ok_or_else(|| Failure::Range("overflow when negating duration".to_owned()))
}

/// `Mul<i32>` (`:1640-1652`): the integer widens to `i128`, then
/// `nanoseconds_i128`.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn mul_int(value: SignedDuration, scalar: i128) -> Result<SignedDuration, Failure> {
    let product = value
        .whole_nanoseconds()
        .checked_mul(scalar)
        .ok_or_else(|| Failure::Range("overflow when multiplying duration".to_owned()))?;
    nanoseconds_i128(product)
}

/// The panic of Rust's own integer division by zero, which `Div<i32>`
/// reaches (`:1681-1694`); the error rule in
/// `docs/contributors/design/translation.md` refuses it with `RangeError` and this text.
pub const DIVIDE_BY_ZERO: &str = "attempt to divide by zero";

/// `Div<i32>` (`:1681-1694`), refusing a zero divisor with Rust's panic
/// text.
///
/// # Errors
///
/// `RangeError` with Rust's panic text for a zero divisor, and time's past
/// the range.
pub fn div_int(value: SignedDuration, scalar: i128) -> Result<SignedDuration, Failure> {
    if scalar == 0 {
        return Err(Failure::Range(DIVIDE_BY_ZERO.to_owned()));
    }
    nanoseconds_i128(value.whole_nanoseconds() / scalar)
}

/// `Mul<f64>` (`:1744-1755`), through `seconds_f64`.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn mul_float(value: SignedDuration, scalar: f64) -> Result<SignedDuration, Failure> {
    seconds_f64(value.as_seconds_f64() * scalar)
}

/// `Div<f64>` (`:1805-1816`), through `seconds_f64`.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn div_float(value: SignedDuration, scalar: f64) -> Result<SignedDuration, Failure> {
    seconds_f64(value.as_seconds_f64() / scalar)
}

// SPDX-SnippetEnd

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: The Rust Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic message of core::fmt::rt::Argument::from_usize
//   (library/core/src/fmt/rt.rs:130-135 at rust-lang/rust d8ef4f3)

/// What Rust's formatter panics with for a precision past 16 bits: core keeps a
/// runtime precision as a `u16` (`library/core/src/fmt/rt.rs:130-135` at
/// rust-lang/rust `d8ef4f3`).
///
/// The tests pin it against the toolchain the gem builds with.
pub const PRECISION_OUT_OF_RANGE: &str = "Formatting argument out of range";

// SPDX-SnippetEnd

/// A duration's `Display` with a precision, `format!("{:.*}", precision,
/// value)`: the concise, rounded form (`:1331-1381`).
pub struct Precise {
    value: SignedDuration,
    precision: usize,
}

impl Precise {
    /// `value` to display with `precision` digits. A precision past
    /// `u16::MAX` is refused with the panic Rust's formatter raises for it.
    ///
    /// # Errors
    ///
    /// `RangeError` with time's panic text where time would panic.
    pub fn new(value: SignedDuration, precision: usize) -> Result<Self, Failure> {
        if u16::try_from(precision).is_err() {
            return Err(Failure::Range(PRECISION_OUT_OF_RANGE.to_owned()));
        }
        Ok(Self { value, precision })
    }
}

impl fmt::Display for Precise {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{:.*}", self.precision, self.value)
    }
}

#[cfg(test)]
mod tests {
    use super::{
        add, div_float, div_int, mul_float, mul_int, nanoseconds_i128, neg, new, seconds_f32,
        seconds_f64, sub, unit, Precise, DIVIDE_BY_ZERO, PRECISION_OUT_OF_RANGE,
    };
    use crate::{capture, Failure, Panic};
    use time::SignedDuration;

    /// The message of the panic `operation` raises in time.
    fn panic_of(operation: impl FnOnce() -> SignedDuration) -> String {
        match capture(operation) {
            Err(Panic(message)) => message,
            Ok(value) => panic!("time did not panic: {value:?}"),
        }
    }

    /// The `RangeError` message a refusal carries.
    fn refusal(result: Result<SignedDuration, Failure>) -> String {
        match result {
            Err(Failure::Range(message)) => message,
            other => panic!("not refused: {other:?}"),
        }
    }

    #[test]
    fn each_refusal_is_times_own_panic() {
        let max = SignedDuration::MAX;
        let min = SignedDuration::MIN;
        let cases: Vec<(Result<SignedDuration, Failure>, String)> = vec![
            (
                new(i64::MAX, 1_000_000_000),
                panic_of(|| SignedDuration::new(i64::MAX, 1_000_000_000)),
            ),
            (
                unit("weeks", i64::MAX),
                panic_of(|| SignedDuration::weeks(i64::MAX)),
            ),
            (
                unit("days", i64::MIN),
                panic_of(|| SignedDuration::days(i64::MIN)),
            ),
            (
                unit("hours", i64::MAX),
                panic_of(|| SignedDuration::hours(i64::MAX)),
            ),
            (
                unit("minutes", i64::MAX),
                panic_of(|| SignedDuration::minutes(i64::MAX)),
            ),
            (
                nanoseconds_i128(i128::MAX),
                panic_of(|| SignedDuration::nanoseconds_i128(i128::MAX)),
            ),
            (
                seconds_f64(f64::NAN),
                panic_of(|| SignedDuration::seconds_f64(f64::NAN)),
            ),
            (
                seconds_f64(f64::INFINITY),
                panic_of(|| SignedDuration::seconds_f64(f64::INFINITY)),
            ),
            (
                seconds_f32(f32::NAN),
                panic_of(|| SignedDuration::seconds_f32(f32::NAN)),
            ),
            (
                seconds_f32(-1e30),
                panic_of(|| SignedDuration::seconds_f32(-1e30)),
            ),
            (
                add(max, SignedDuration::NANOSECOND),
                panic_of(|| max + SignedDuration::NANOSECOND),
            ),
            (
                sub(min, SignedDuration::NANOSECOND),
                panic_of(|| min - SignedDuration::NANOSECOND),
            ),
            (neg(min), panic_of(|| -min)),
            (mul_int(max, 2), panic_of(|| max * 2_i32)),
            (div_int(min, -1), panic_of(|| min / -1_i32)),
            (mul_float(max, 2.0), panic_of(|| max * 2.0_f64)),
            (
                div_float(SignedDuration::SECOND, 0.0),
                panic_of(|| SignedDuration::SECOND / 0.0_f64),
            ),
            (
                mul_float(SignedDuration::SECOND, f64::NAN),
                panic_of(|| SignedDuration::SECOND * f64::NAN),
            ),
        ];
        for (index, (result, message)) in cases.into_iter().enumerate() {
            assert_eq!(refusal(result), message, "case {index}");
        }
    }

    #[test]
    fn what_time_computes_passes_through() {
        assert_eq!(new(1, 2_000_000_000).unwrap(), SignedDuration::seconds(3));
        assert_eq!(unit("days", 2).unwrap(), SignedDuration::hours(48));
        assert_eq!(
            mul_int(SignedDuration::SECOND, i128::from(i32::MAX)).unwrap(),
            SignedDuration::SECOND * i32::MAX
        );
        // time's unsigned impls reinterpret the bits as signed
        // (`cast_signed`, `src/signed_duration.rs:1620-1660`), so a large
        // `u8`, `u16`, or `u32` multiplies as a negative number; Ruby's
        // Integer takes the `i32` impl and never meets them.
        assert_eq!(
            SignedDuration::SECOND * 200_u8,
            SignedDuration::SECOND * -56_i32
        );
        assert_eq!(
            div_int(SignedDuration::SECOND, 4).unwrap(),
            SignedDuration::SECOND / 4_i32
        );
        assert_eq!(
            mul_float(SignedDuration::SECOND, 1.5).unwrap(),
            SignedDuration::SECOND * 1.5_f64
        );
        assert_eq!(
            refusal(div_int(SignedDuration::SECOND, 0)),
            panic_of(|| SignedDuration::SECOND / std::hint::black_box(0_i32))
        );
        assert_eq!(refusal(div_int(SignedDuration::SECOND, 0)), DIVIDE_BY_ZERO);
    }

    #[test]
    fn a_precision_past_sixteen_bits_is_refused_with_rusts_panic() {
        let value = SignedDuration::new(93_784, 5);
        let precision = std::hint::black_box(usize::from(u16::MAX) + 1);
        assert_eq!(
            capture(|| format!("{value:.precision$}")),
            Err(Panic(PRECISION_OUT_OF_RANGE.to_owned()))
        );
        assert!(matches!(
            Precise::new(value, precision),
            Err(Failure::Range(message)) if message == PRECISION_OUT_OF_RANGE
        ));
        let widest = usize::from(u16::MAX);
        assert_eq!(
            Precise::new(value, widest).unwrap().to_string(),
            format!("{value:.widest$}")
        );
        assert_eq!(Precise::new(value, 3).unwrap().to_string(), "1.085d");
    }
}
