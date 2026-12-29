// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The conversions, both ways, between dpi's values and the Ruby objects
//! that stand for them, which this gem's extension and every other gem's use
//! (`gems/dpi/docs/contributors/design.md`, "How a value crosses").
//!
//! The structs are generic over their pixel type, which a Ruby value holds as
//! the class of its fields: Integers for an integer type, Floats for a
//! floating-point one. A conversion asks the object for its fields by its
//! public methods and makes one by its class's `new`, so the checks in Ruby
//! hold for a value that any extension made. It looks each class up by its
//! constants every time, since a class kept in a static would be found first
//! by whichever Ractor asks first.

use std::fmt::Display;

use dpi::{
    Insets, LogicalInsets, LogicalPosition, LogicalSize, LogicalUnit, PhysicalInsets,
    PhysicalPosition, PhysicalSize, PhysicalUnit, Pixel, PixelUnit, Position, Size,
};
use ferro_magnus_dylib::magnus::{
    value::ReprValue, Error, Float, Integer, IntoValue, Module, RArray, RClass, RModule, Ruby,
    TryConvert, Value,
};

/// A value of dpi's whose Ruby counterpart is a plain Ruby object.
pub trait RubyValue: Sized {
    /// The value that `value` stands for, with its pixel type. An instance of
    /// a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, or with fields of the
    /// wrong class for the pixel type, and `RangeError` for an Integer the
    /// pixel type can't hold.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// An enum of dpi's that a `From` impl makes from each of its structs.
///
/// A parameter `impl Into<T>` takes each Ruby value those stand for
/// (`docs/contributors/design/translation.md`, "Values").
pub trait RubyInto: RubyValue {
    /// The variant that `value` stands for: a variant of the enum itself, or
    /// one of the structs dpi converts into it, converted as dpi converts it.
    ///
    /// # Errors
    ///
    /// `TypeError` for another object.
    fn from_ruby_into(value: Value) -> Result<Self, Error>;
}

/// A pixel type as a Ruby field holds it.
pub trait RubyPixel: Pixel {
    /// The type's name in Rust, as error messages give it.
    const NAME: &'static str;

    /// The field `value` holds, or `None` for an object of the other class
    /// of number, or of no number.
    ///
    /// # Errors
    ///
    /// `RangeError` for an Integer the type can't hold.
    fn field(value: Value) -> Result<Option<Self>, Error>;

    /// The Ruby number that holds `self`.
    fn into_field(self, ruby: &Ruby) -> Value;
}

/// Implements `RubyPixel` for the pixel types a Ruby class holds.
macro_rules! pixels {
    ($class:ty, $($pixel:ty),+) => {$(
        impl RubyPixel for $pixel {
            const NAME: &'static str = stringify!($pixel);

            fn field(value: Value) -> Result<Option<Self>, Error> {
                <$class>::from_value(value)
                    .map(|number| Self::try_convert(number.as_value()))
                    .transpose()
            }

            fn into_field(self, ruby: &Ruby) -> Value {
                self.into_value_with(ruby)
            }
        }
    )+};
}

pixels!(Integer, u8, u16, u32, i8, i16, i32);
pixels!(Float, f32, f64);

/// `Ferro::Dpi`, which `ferro/dpi` defines before any extension that uses
/// this library loads.
fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Dpi")
}

/// The class `name` of `Ferro::Dpi`.
fn class(ruby: &Ruby, name: &str) -> Result<RClass, Error> {
    gem(ruby)?.const_get(name)
}

/// The variant `name` of the enum `enumeration`.
fn variant_class(ruby: &Ruby, enumeration: &str, name: &str) -> Result<RClass, Error> {
    class(ruby, enumeration)?.const_get(name)
}

/// `TypeError` for `value`, worded as Ruby words a wrong argument's.
fn wrong_type(ruby: &Ruby, value: Value, expected: impl Display) -> Error {
    Error::new(
        ruby.exception_type_error(),
        format!(
            "wrong argument type {} (expected {expected})",
            value.class()
        ),
    )
}

/// The one item that `deconstruct` answers, of a unit or a variant.
fn item(value: Value) -> Result<Value, Error> {
    value
        .funcall_public::<_, _, RArray>("deconstruct", ())?
        .entry(0)
}

/// The number that `value` holds as a pixel of type `P`, or `TypeError` for
/// the other class of number, which names `whole`, of the class `expected`.
fn pixel<P: RubyPixel>(
    ruby: &Ruby,
    value: Value,
    whole: Value,
    expected: RClass,
) -> Result<P, Error> {
    P::field(value)?.ok_or_else(|| {
        Error::new(
            ruby.exception_type_error(),
            format!(
                "wrong argument type {} with {} fields (expected {expected}<{}>)",
                whole.class(),
                value.class(),
                P::NAME
            ),
        )
    })
}

/// Implements `RubyValue` for dpi's structs, each as its class's name, its
/// fields' Ruby methods, and the method that reads one.
macro_rules! structs {
    ($($kind:ident($($field:ident = $read:expr),+) => ($($made:tt),+);)+) => {$(
        impl<P: RubyPixel> RubyValue for $kind<P> {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                let ruby = Ruby::get_with(value);
                let expected = class(&ruby, stringify!($kind))?;
                if !value.is_kind_of(expected) {
                    return Err(wrong_type(&ruby, value, expected));
                }
                $(let $field: Value = $read(value)?;)+
                Ok(Self::new($(pixel::<P>(&ruby, $field, value, expected)?),+))
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                class(ruby, stringify!($kind))?
                    .funcall("new", ($(self.$made.into_field(ruby),)+))
            }
        }
    )+};
}

/// The reader of a `Data` struct's field `name`.
fn reader(name: &'static str) -> impl Fn(Value) -> Result<Value, Error> {
    move |value| value.funcall_public(name, ())
}

structs! {
    LogicalUnit(unit = item) => (0);
    PhysicalUnit(unit = item) => (0);
    LogicalPosition(x = reader("x"), y = reader("y")) => (x, y);
    PhysicalPosition(x = reader("x"), y = reader("y")) => (x, y);
    LogicalSize(width = reader("width"), height = reader("height")) => (width, height);
    PhysicalSize(width = reader("width"), height = reader("height")) => (width, height);
    LogicalInsets(
        top = reader("top"), left = reader("left"),
        bottom = reader("bottom"), right = reader("right")
    ) => (top, left, bottom, right);
    PhysicalInsets(
        top = reader("top"), left = reader("left"),
        bottom = reader("bottom"), right = reader("right")
    ) => (top, left, bottom, right);
}

/// Implements `RubyValue` for dpi's enums, each variant as the Ruby class
/// of its name around the struct it holds.
macro_rules! enums {
    ($($kind:ident { Physical($physical:ty), Logical($logical:ty) })+) => {$(
        impl RubyValue for $kind {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                let ruby = Ruby::get_with(value);
                if value.is_kind_of(variant_class(&ruby, stringify!($kind), "Physical")?) {
                    return <$physical>::from_ruby(item(value)?).map(Self::Physical);
                }
                if value.is_kind_of(variant_class(&ruby, stringify!($kind), "Logical")?) {
                    return <$logical>::from_ruby(item(value)?).map(Self::Logical);
                }
                Err(wrong_type(&ruby, value, class(&ruby, stringify!($kind))?))
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                let (name, held) = match self {
                    Self::Physical(held) => ("Physical", held.into_ruby(ruby)?),
                    Self::Logical(held) => ("Logical", held.into_ruby(ruby)?),
                };
                variant_class(ruby, stringify!($kind), name)?.funcall("new", (held,))
            }
        }
    )+};
}

enums! {
    PixelUnit { Physical(PhysicalUnit<i32>), Logical(LogicalUnit<f64>) }
    Position { Physical(PhysicalPosition<i32>), Logical(LogicalPosition<f64>) }
    Size { Physical(PhysicalSize<u32>), Logical(LogicalSize<f64>) }
    Insets { Physical(PhysicalInsets<u32>), Logical(LogicalInsets<f64>) }
}

/// A field of either class of number, for a parameter `impl Into<T>`, whose
/// pixel type dpi's `From` impl casts to the enum's. Every integer pixel type
/// fits its `f64` exactly.
#[derive(Clone, Copy)]
struct Number(f64);

impl From<Number> for f64 {
    fn from(number: Number) -> Self {
        number.0
    }
}

impl Pixel for Number {
    fn from_f64(float: f64) -> Self {
        Self(float)
    }
}

impl RubyPixel for Number {
    const NAME: &'static str = "f64";

    fn field(value: Value) -> Result<Option<Self>, Error> {
        if Integer::from_value(value).is_none() && Float::from_value(value).is_none() {
            return Ok(None);
        }
        f64::try_convert(value).map(|float| Some(Self(float)))
    }

    fn into_field(self, ruby: &Ruby) -> Value {
        self.0.into_field(ruby)
    }
}

/// Implements `RubyInto` for each enum from the two structs dpi has a `From`
/// impl for.
macro_rules! intos {
    ($($kind:ident { $physical:ident, $logical:ident })+) => {$(
        impl RubyInto for $kind {
            fn from_ruby_into(value: Value) -> Result<Self, Error> {
                let ruby = Ruby::get_with(value);
                let own = class(&ruby, stringify!($kind))?;
                let physical = class(&ruby, stringify!($physical))?;
                let logical = class(&ruby, stringify!($logical))?;
                if value.is_kind_of(own) {
                    Self::from_ruby(value)
                } else if value.is_kind_of(physical) {
                    $physical::<Number>::from_ruby(value).map(Self::from)
                } else if value.is_kind_of(logical) {
                    $logical::<Number>::from_ruby(value).map(Self::from)
                } else {
                    let expected = format!("{own}, {physical}, or {logical}");
                    Err(wrong_type(&ruby, value, expected))
                }
            }
        }
    )+};
}

intos! {
    PixelUnit { PhysicalUnit, LogicalUnit }
    Position { PhysicalPosition, LogicalPosition }
    Size { PhysicalSize, LogicalSize }
    Insets { PhysicalInsets, LogicalInsets }
}
