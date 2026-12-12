// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The `dpi` crate, which tao re-exports as `tao::dpi` (tao 0.38.0
//! `src/lib.rs:170`), at the version tao locks, dpi 0.1.2.
//!
//! Ruby holds each of dpi's structs as a `Data` value whose fields are
//! Integers or Floats (`gems/tao/docs/contributors/design.md`, "The dpi
//! module"). Every method of dpi reads a value's fields through
//! `Into<f64>` before it does anything else, and every integer pixel type
//! fits an `f64` exactly, so the native layer builds each value with
//! `f64` fields and calls dpi with the pixel type the caller names for
//! the result.

use magnus::{prelude::*, Error, IntoValue, RArray, RModule, Ruby, Symbol, Value};
use tao::dpi::{
    validate_scale_factor, LogicalInsets, LogicalPosition, LogicalSize, LogicalUnit,
    PhysicalInsets, PhysicalPosition, PhysicalSize, PhysicalUnit, Pixel, Size,
};

use crate::panic::{capture, raised};

/// What dpi's scale conversions panic with for a scale factor that
/// `validate_scale_factor` refuses (dpi 0.1.2 `src/lib.rs:177`, `:268`,
/// `:411`, `:487`, `:563`, `:636`, `:815`, `:866`).
const BAD_SCALE_FACTOR: &str = "assertion failed: validate_scale_factor(scale_factor)";

/// A value of one of dpi's structs as the Ruby layer hands its fields
/// over, in the order the struct declares them.
trait Fields {
    /// The fields as Ruby values.
    fn fields(&self, ruby: &Ruby) -> RArray;
}

/// Implements `Fields` for a dpi struct with the named fields.
macro_rules! fields {
    ($($kind:ident { $($field:tt),+ }),+ $(,)?) => {$(
        impl<P: IntoValue + Copy> Fields for $kind<P> {
            fn fields(&self, ruby: &Ruby) -> RArray {
                ruby.ary_new_from_values(&[$(ruby.into_value(self.$field)),+])
            }
        }
    )+};
}

fields! {
    LogicalUnit { 0 },
    PhysicalUnit { 0 },
    LogicalPosition { x, y },
    PhysicalPosition { x, y },
    LogicalSize { width, height },
    PhysicalSize { width, height },
    LogicalInsets { top, left, bottom, right },
    PhysicalInsets { top, left, bottom, right },
}

/// Runs `$body` with `$pixel` standing for the pixel type the Symbol
/// `$to` names: one of the types dpi implements `Pixel` for (dpi 0.1.2
/// `src/lib.rs:87-126`).
macro_rules! with_pixel {
    ($ruby:expr, $to:expr, |$pixel:ident| $body:expr) => {
        match $to.name()?.as_ref() {
            "u8" => {
                type $pixel = u8;
                $body
            }
            "u16" => {
                type $pixel = u16;
                $body
            }
            "u32" => {
                type $pixel = u32;
                $body
            }
            "i8" => {
                type $pixel = i8;
                $body
            }
            "i16" => {
                type $pixel = i16;
                $body
            }
            "i32" => {
                type $pixel = i32;
                $body
            }
            "f32" => {
                type $pixel = f32;
                $body
            }
            "f64" => {
                type $pixel = f64;
                $body
            }
            other => return Err(no_pixel($ruby, other)),
        }
    };
}

/// `ArgumentError` for a Symbol that names no type dpi implements
/// `Pixel` for.
fn no_pixel(ruby: &Ruby, name: &str) -> Error {
    Error::new(ruby.exception_arg_error(), format!("no Pixel type :{name}"))
}

/// `ArgumentError` for a kind of value the native layer does not know.
fn no_kind(ruby: &Ruby, kind: &str) -> Error {
    Error::new(ruby.exception_arg_error(), format!("no dpi struct {kind}"))
}

/// The `N` fields of a value, or `ArgumentError` for another count.
fn take<const N: usize>(ruby: &Ruby, fields: &[f64]) -> Result<[f64; N], Error> {
    <[f64; N]>::try_from(fields).map_err(|_| {
        Error::new(
            ruby.exception_arg_error(),
            format!("wrong number of fields ({} for {N})", fields.len()),
        )
    })
}

/// Refuses a scale factor dpi would panic on, with dpi's text, before
/// the call (`docs/contributors/design/translation.md`, the error rule).
fn check_scale_factor(ruby: &Ruby, scale_factor: f64) -> Result<(), Error> {
    if validate_scale_factor(scale_factor) {
        Ok(())
    } else {
        Err(Error::new(ruby.exception_arg_error(), BAD_SCALE_FACTOR))
    }
}

/// `Native.dpi_validate_scale_factor`: `validate_scale_factor` (dpi 0.1.2
/// `src/lib.rs:142-145`).
fn dpi_validate_scale_factor(scale_factor: f64) -> bool {
    validate_scale_factor(scale_factor)
}

/// `Native.dpi_from_f64`: `Pixel::from_f64` of the pixel type `to`
/// (dpi 0.1.2 `src/lib.rs:80-126`).
fn dpi_from_f64(ruby: &Ruby, to: Symbol, value: f64) -> Result<Value, Error> {
    with_pixel!(ruby, to, |X| Ok(ruby.into_value(X::from_f64(value))))
}

/// `Native.dpi_cast`: the `cast` of the struct `kind`, with `fields`, to
/// the pixel type `to`, answering the result's fields.
fn dpi_cast(ruby: &Ruby, kind: Symbol, fields: RArray, to: Symbol) -> Result<RArray, Error> {
    let kind = kind.name()?;
    let fields = fields.to_vec::<f64>()?;
    capture(|| {
        with_pixel!(ruby, to, |X| Ok(match kind.as_ref() {
            "LogicalUnit" => {
                let [value] = take(ruby, &fields)?;
                LogicalUnit::new(value).cast::<X>().fields(ruby)
            }
            "PhysicalUnit" => {
                let [value] = take(ruby, &fields)?;
                PhysicalUnit::new(value).cast::<X>().fields(ruby)
            }
            "LogicalPosition" => {
                let [x, y] = take(ruby, &fields)?;
                LogicalPosition::new(x, y).cast::<X>().fields(ruby)
            }
            "PhysicalPosition" => {
                let [x, y] = take(ruby, &fields)?;
                PhysicalPosition::new(x, y).cast::<X>().fields(ruby)
            }
            "LogicalSize" => {
                let [width, height] = take(ruby, &fields)?;
                LogicalSize::new(width, height).cast::<X>().fields(ruby)
            }
            "PhysicalSize" => {
                let [width, height] = take(ruby, &fields)?;
                PhysicalSize::new(width, height).cast::<X>().fields(ruby)
            }
            "LogicalInsets" => {
                let [top, left, bottom, right] = take(ruby, &fields)?;
                LogicalInsets::new(top, left, bottom, right)
                    .cast::<X>()
                    .fields(ruby)
            }
            "PhysicalInsets" => {
                let [top, left, bottom, right] = take(ruby, &fields)?;
                PhysicalInsets::new(top, left, bottom, right)
                    .cast::<X>()
                    .fields(ruby)
            }
            other => return Err(no_kind(ruby, other)),
        }))
    })
    .map_err(|panic| raised(ruby, panic))?
}

/// `Native.dpi_convert`: the logical struct `kind`'s `to_physical`, or
/// the physical one's `to_logical`, with `fields`, to the pixel type
/// `to`, answering the result's fields.
fn dpi_convert(
    ruby: &Ruby,
    kind: Symbol,
    fields: RArray,
    to: Symbol,
    scale_factor: f64,
) -> Result<RArray, Error> {
    check_scale_factor(ruby, scale_factor)?;
    let kind = kind.name()?;
    let fields = fields.to_vec::<f64>()?;
    capture(|| {
        with_pixel!(ruby, to, |X| Ok(match kind.as_ref() {
            "LogicalUnit" => {
                let [value] = take(ruby, &fields)?;
                LogicalUnit::new(value)
                    .to_physical::<X>(scale_factor)
                    .fields(ruby)
            }
            "PhysicalUnit" => {
                let [value] = take(ruby, &fields)?;
                PhysicalUnit::new(value)
                    .to_logical::<X>(scale_factor)
                    .fields(ruby)
            }
            "LogicalPosition" => {
                let [x, y] = take(ruby, &fields)?;
                LogicalPosition::new(x, y)
                    .to_physical::<X>(scale_factor)
                    .fields(ruby)
            }
            "PhysicalPosition" => {
                let [x, y] = take(ruby, &fields)?;
                PhysicalPosition::new(x, y)
                    .to_logical::<X>(scale_factor)
                    .fields(ruby)
            }
            "LogicalSize" => {
                let [width, height] = take(ruby, &fields)?;
                LogicalSize::new(width, height)
                    .to_physical::<X>(scale_factor)
                    .fields(ruby)
            }
            "PhysicalSize" => {
                let [width, height] = take(ruby, &fields)?;
                PhysicalSize::new(width, height)
                    .to_logical::<X>(scale_factor)
                    .fields(ruby)
            }
            "LogicalInsets" => {
                let [top, left, bottom, right] = take(ruby, &fields)?;
                LogicalInsets::new(top, left, bottom, right)
                    .to_physical::<X>(scale_factor)
                    .fields(ruby)
            }
            "PhysicalInsets" => {
                let [top, left, bottom, right] = take(ruby, &fields)?;
                PhysicalInsets::new(top, left, bottom, right)
                    .to_logical::<X>(scale_factor)
                    .fields(ruby)
            }
            other => return Err(no_kind(ruby, other)),
        }))
    })
    .map_err(|panic| raised(ruby, panic))?
}

/// The `Debug` text of the struct `kind` with fields of type `P`.
fn debug_of<P: std::fmt::Debug + Copy>(
    ruby: &Ruby,
    kind: &str,
    fields: &[P],
) -> Result<String, Error> {
    let wrong = || {
        Error::new(
            ruby.exception_arg_error(),
            format!("wrong number of fields ({})", fields.len()),
        )
    };
    Ok(match (kind, fields) {
        ("LogicalUnit", [value]) => format!("{:?}", LogicalUnit::new(*value)),
        ("PhysicalUnit", [value]) => format!("{:?}", PhysicalUnit::new(*value)),
        ("LogicalPosition", [x, y]) => format!("{:?}", LogicalPosition::new(*x, *y)),
        ("PhysicalPosition", [x, y]) => format!("{:?}", PhysicalPosition::new(*x, *y)),
        ("LogicalSize", [width, height]) => format!("{:?}", LogicalSize::new(*width, *height)),
        ("PhysicalSize", [width, height]) => {
            format!("{:?}", PhysicalSize::new(*width, *height))
        }
        ("LogicalInsets", [top, left, bottom, right]) => {
            format!("{:?}", LogicalInsets::new(*top, *left, *bottom, *right))
        }
        ("PhysicalInsets", [top, left, bottom, right]) => {
            format!("{:?}", PhysicalInsets::new(*top, *left, *bottom, *right))
        }
        (
            "LogicalUnit" | "PhysicalUnit" | "LogicalPosition" | "PhysicalPosition" | "LogicalSize"
            | "PhysicalSize" | "LogicalInsets" | "PhysicalInsets",
            _,
        ) => return Err(wrong()),
        (other, _) => return Err(no_kind(ruby, other)),
    })
}

/// `Native.dpi_debug`: dpi's derived `Debug` text of the struct `kind`
/// with `fields`. Integer fields format as an integer pixel type does,
/// which writes the same digits whichever it is, and Float fields as
/// `f64` does.
fn dpi_debug(ruby: &Ruby, kind: Symbol, fields: RArray, integral: bool) -> Result<String, Error> {
    let kind = kind.name()?;
    if integral {
        debug_of(ruby, &kind, &fields.to_vec::<i64>()?)
    } else {
        debug_of(ruby, &kind, &fields.to_vec::<f64>()?)
    }
}

/// The `Size` (dpi 0.1.2 `src/lib.rs:687-692`) a variant's name and
/// fields stand for.
pub fn size(ruby: &Ruby, tagged: RArray) -> Result<Size, Error> {
    let variant: Symbol = tagged.entry(0)?;
    let fields: RArray = tagged.entry(1)?;
    let [width, height] = take(ruby, &fields.to_vec::<f64>()?)?;
    match variant.name()?.as_ref() {
        "Physical" => Ok(PhysicalSize::new(width, height).into()),
        "Logical" => Ok(LogicalSize::new(width, height).into()),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no Size variant {other}"),
        )),
    }
}

/// `f64::clamp`'s refusal of a `min` above its `max`, or of either NaN,
/// whose text this copies (library/core/src/num/f64.rs, `clamp`).
fn check_clamp(ruby: &Ruby, min: f64, max: f64) -> Result<(), Error> {
    if min <= max {
        Ok(())
    } else {
        Err(Error::new(
            ruby.exception_arg_error(),
            format!("min > max, or either was NaN. min = {min:?}, max = {max:?}"),
        ))
    }
}

/// `Native.dpi_size_clamp`: `Size::clamp` (dpi 0.1.2 `src/lib.rs:713-724`)
/// of three sizes, each an Array of a variant's name and its fields,
/// answering the
/// result's fields, which are a `Size::Physical`'s. `Size::clamp` panics
/// where `f64::clamp` does, so the native layer refuses those first.
fn dpi_size_clamp(
    ruby: &Ruby,
    input: RArray,
    min: RArray,
    max: RArray,
    scale_factor: f64,
) -> Result<RArray, Error> {
    check_scale_factor(ruby, scale_factor)?;
    let input = size(ruby, input)?;
    let min = size(ruby, min)?;
    let max = size(ruby, max)?;
    let (low, high) = (
        min.to_physical::<f64>(scale_factor),
        max.to_physical::<f64>(scale_factor),
    );
    check_clamp(ruby, low.width, high.width)?;
    check_clamp(ruby, low.height, high.height)?;
    let clamped = capture(|| Size::clamp(input, min, max, scale_factor))
        .map_err(|panic| raised(ruby, panic))?;
    Ok(clamped.to_physical::<u32>(scale_factor).fields(ruby))
}

/// Defines the native functions of the dpi module.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "dpi_validate_scale_factor",
        magnus::function!(dpi_validate_scale_factor, 1),
    )?;
    native.define_singleton_method("dpi_from_f64", magnus::function!(dpi_from_f64, 2))?;
    native.define_singleton_method("dpi_cast", magnus::function!(dpi_cast, 3))?;
    native.define_singleton_method("dpi_convert", magnus::function!(dpi_convert, 4))?;
    native.define_singleton_method("dpi_debug", magnus::function!(dpi_debug, 3))?;
    native.define_singleton_method("dpi_size_clamp", magnus::function!(dpi_size_clamp, 4))?;
    Ok(())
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
