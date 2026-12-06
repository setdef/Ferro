// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! An integer argument, taken as Rust's type checker takes one.
//!
//! magnus converts any Numeric to a Rust integer through Ruby's `to_int`,
//! which cuts a Float or a Rational toward zero, where Rust's compiler
//! would refuse the float. So the native layer refuses every Numeric that
//! is not an Integer with Ruby's `TypeError` first, and leaves the rest,
//! the range check included, to magnus. It is the one argument check the
//! native layer makes rather than the Ruby side, because every integer
//! argument crosses here, in a parameter's type (`Int<i32>`), where a
//! check in Ruby would be repeated in each of the hundred or so methods
//! that take one.

use magnus::{prelude::*, Error, Ruby, TryConvert, Value};

/// An integer parameter of a native function: `Int(year): Int<i32>`.
pub struct Int<T>(pub T);

impl<T: TryConvert> TryConvert for Int<T> {
    fn try_convert(value: Value) -> Result<Self, Error> {
        integer(value).map(Self)
    }
}

/// Converts `value` to the integer type `T`, refusing a Numeric that is
/// not an Integer, such as a Float or a Rational.
pub fn integer<T: TryConvert>(value: Value) -> Result<T, Error> {
    let ruby = Ruby::get_with(value);
    if value.is_kind_of(ruby.class_numeric()) && !value.is_kind_of(ruby.class_integer()) {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!(
                "no implicit conversion of {} into Integer",
                value.class().inspect()
            ),
        ));
    }
    T::try_convert(value)
}
