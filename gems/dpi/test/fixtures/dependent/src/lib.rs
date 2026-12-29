// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroDpiDependent` with magnus's code.
//! Its functions use dpi as a gem whose crate uses it would, and convert
//! values and raise panics by the shared library of dpi, so the extension
//! imports all of them from the library by name.

use std::fmt::Debug;

use dpi::{
    Insets, LogicalInsets, LogicalPosition, LogicalSize, LogicalUnit, PhysicalInsets,
    PhysicalPosition, PhysicalSize, PhysicalUnit, PixelUnit, Position, Size,
};
// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_bytes_dylib as _;
use ferro_dpi_dylib::{caught, RubyInto, RubyPixel, RubyValue};
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, Error, Ruby, Symbol, Value};

/// What dpi writes for the value a Ruby object stands for, and the Ruby
/// object this extension makes for that value.
fn crossed<T: RubyValue + Debug>(ruby: &Ruby, value: Value) -> Result<(String, Value), Error> {
    let taken = T::from_ruby(value)?;
    Ok((format!("{taken:?}"), taken.into_ruby(ruby)?))
}

/// `crossed` for the struct `name` with the pixel type `P`.
fn structure<P: RubyPixel + Debug>(
    ruby: &Ruby,
    name: &str,
    value: Value,
) -> Result<(String, Value), Error> {
    match name {
        "LogicalUnit" => crossed::<LogicalUnit<P>>(ruby, value),
        "PhysicalUnit" => crossed::<PhysicalUnit<P>>(ruby, value),
        "LogicalPosition" => crossed::<LogicalPosition<P>>(ruby, value),
        "PhysicalPosition" => crossed::<PhysicalPosition<P>>(ruby, value),
        "LogicalSize" => crossed::<LogicalSize<P>>(ruby, value),
        "PhysicalSize" => crossed::<PhysicalSize<P>>(ruby, value),
        "LogicalInsets" => crossed::<LogicalInsets<P>>(ruby, value),
        "PhysicalInsets" => crossed::<PhysicalInsets<P>>(ruby, value),
        other => Err(unknown(ruby, other)),
    }
}

fn unknown(ruby: &Ruby, name: &str) -> Error {
    Error::new(ruby.exception_arg_error(), format!("no such type {name}"))
}

/// The struct `name` with the pixel type `pixel`, taken from Ruby and given
/// back.
fn cross_struct(
    ruby: &Ruby,
    name: String,
    pixel: Symbol,
    value: Value,
) -> Result<(String, Value), Error> {
    match pixel.name()?.as_ref() {
        "u8" => structure::<u8>(ruby, &name, value),
        "u16" => structure::<u16>(ruby, &name, value),
        "u32" => structure::<u32>(ruby, &name, value),
        "i8" => structure::<i8>(ruby, &name, value),
        "i16" => structure::<i16>(ruby, &name, value),
        "i32" => structure::<i32>(ruby, &name, value),
        "f32" => structure::<f32>(ruby, &name, value),
        "f64" => structure::<f64>(ruby, &name, value),
        other => Err(unknown(ruby, other)),
    }
}

/// The enum `name`, taken from Ruby and given back.
fn cross_enum(ruby: &Ruby, name: String, value: Value) -> Result<(String, Value), Error> {
    match name.as_str() {
        "PixelUnit" => crossed::<PixelUnit>(ruby, value),
        "Position" => crossed::<Position>(ruby, value),
        "Size" => crossed::<Size>(ruby, value),
        "Insets" => crossed::<Insets>(ruby, value),
        other => Err(unknown(ruby, other)),
    }
}

/// What a parameter `impl Into<T>` for the enum `name` takes `value` as.
fn into_enum(ruby: &Ruby, name: String, value: Value) -> Result<String, Error> {
    Ok(match name.as_str() {
        "PixelUnit" => format!("{:?}", PixelUnit::from_ruby_into(value)?),
        "Position" => format!("{:?}", Position::from_ruby_into(value)?),
        "Size" => format!("{:?}", Size::from_ruby_into(value)?),
        "Insets" => format!("{:?}", Insets::from_ruby_into(value)?),
        other => return Err(unknown(ruby, other)),
    })
}

/// The physical size of `size` at `scale_factor`, which dpi panics for where
/// it refuses the factor.
fn to_physical(ruby: &Ruby, size: Value, scale_factor: f64) -> Result<Value, Error> {
    let size = Size::from_ruby_into(size)?;
    caught(ruby, || size.to_physical::<u32>(scale_factor))?.into_ruby(ruby)
}

/// Panics with `message` in a call that `caught` watches.
fn panics(ruby: &Ruby, message: String) -> Result<(), Error> {
    caught(ruby, || panic!("{message}"))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroDpiDependent")?;
    module.define_singleton_method("cross_struct", function!(cross_struct, 3))?;
    module.define_singleton_method("cross_enum", function!(cross_enum, 2))?;
    module.define_singleton_method("into_enum", function!(into_enum, 2))?;
    module.define_singleton_method("to_physical", function!(to_physical, 2))?;
    module.define_singleton_method("panics", function!(panics, 1))?;
    Ok(())
}
