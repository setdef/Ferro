// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The native half of ferro-dpi: Ruby bindings for dpi 0.1.2.
//!
//! Ruby owns the public API (`lib/ferro/dpi`), whose structs are `Data`
//! values with Integer or Float fields. Every method of dpi reads a value's
//! fields through `Into<f64>` before it does anything else, and every integer
//! pixel type fits an `f64` exactly, so the functions here build each value
//! with `f64` fields and call dpi with the pixel type the caller names for
//! the result (`gems/dpi/docs/contributors/design.md`, "The pixel type is the
//! class of the fields"). They live on `Ferro::Dpi::Native`, a private
//! module. Every call into dpi that can panic runs under `catch_unwind`, by
//! `ferro_dpi_dylib::caught`.

use dpi::{
    validate_scale_factor, LogicalInsets, LogicalPosition, LogicalSize, LogicalUnit,
    PhysicalInsets, PhysicalPosition, PhysicalSize, PhysicalUnit, Pixel, Size,
};
use ferro_dpi_core::{check_clamp, BAD_SCALE_FACTOR};
use ferro_dpi_dylib::{caught, RubyInto, RubyValue};
// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, Error, IntoValue, RArray, Ruby, Symbol, Value};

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
    caught(ruby, || {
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
    })?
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
    caught(ruby, || {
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
    })?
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

/// `Native.dpi_size_clamp`: `Size::clamp` (dpi 0.1.2 `src/lib.rs:713-724`)
/// of three sizes, each a `Size` or one of the structs it converts from,
/// answering the result, a `Size::Physical`. `Size::clamp` panics where
/// `f64::clamp` does, so the native layer refuses those first.
fn dpi_size_clamp(
    ruby: &Ruby,
    input: Value,
    min: Value,
    max: Value,
    scale_factor: f64,
) -> Result<Value, Error> {
    check_scale_factor(ruby, scale_factor)?;
    let input = Size::from_ruby_into(input)?;
    let min = Size::from_ruby_into(min)?;
    let max = Size::from_ruby_into(max)?;
    let (low, high) = (
        min.to_physical::<f64>(scale_factor),
        max.to_physical::<f64>(scale_factor),
    );
    check_clamp(low.width, high.width)
        .and_then(|()| check_clamp(low.height, high.height))
        .map_err(|refusal| Error::new(ruby.exception_arg_error(), refusal))?;
    caught(ruby, || Size::clamp(input, min, max, scale_factor))?.into_ruby(ruby)
}

/// The platform the extension was built for.
const PLATFORM: &str = if cfg!(target_os = "macos") {
    "macos"
} else if cfg!(windows) {
    "windows"
} else {
    "linux"
};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable
    // object between Ractors and to be thread-safe, along with the libraries
    // it calls (doc/extension.rdoc:2207-2286 at Ruby v4.0.1). Neither this
    // crate nor the library keeps anything in a static, and neither wraps a
    // type. dpi's types are plain data, and its functions read nothing but
    // their arguments. Every value a function touches is an argument, which
    // Ruby guarantees is the calling Ractor's own or shareable
    // (extension.rdoc:2260-2261), or a constant of the gem's that is
    // shareable. `rb_ext_ractor_safe` takes a plain flag, called from `Init_`
    // as extension.rdoc:2218-2220 asks.
    #[allow(unsafe_code)]
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let gem = ruby.define_module("Ferro")?.define_module("Dpi")?;
    gem.const_set("PLATFORM", ruby.to_symbol(PLATFORM))?;
    let native = gem.define_module("Native")?;
    native.define_singleton_method(
        "dpi_validate_scale_factor",
        function!(dpi_validate_scale_factor, 1),
    )?;
    native.define_singleton_method("dpi_from_f64", function!(dpi_from_f64, 2))?;
    native.define_singleton_method("dpi_cast", function!(dpi_cast, 3))?;
    native.define_singleton_method("dpi_convert", function!(dpi_convert, 4))?;
    native.define_singleton_method("dpi_debug", function!(dpi_debug, 3))?;
    native.define_singleton_method("dpi_size_clamp", function!(dpi_size_clamp, 4))?;
    Ok(())
}
