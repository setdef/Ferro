// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's `Debug` text for its errors, which every Ruby error class
//! answers as `debug` (`docs/contributors/design/translation.md`).
//!
//! A Ruby error class and its fields name exactly one time value: the
//! type the class stands for (`gems/time/docs/contributors/design.md`,
//! "Errors"), holding those fields. time builds most of those values only
//! inside the crate (`ComponentRange`'s fields are `pub(crate)`, and most
//! variants are `#[non_exhaustive]`), so this module formats a copy of each
//! type's shape, derived as time derives it, from the class's path and the
//! same arguments its `new` takes (`failure::Target`). `tests` compares every
//! variant's text with the `Debug` of a value time itself returned, so a
//! later time that changes a shape fails the build. The unit structs, which
//! any crate can build, are time's own values.

use magnus::{function, prelude::*, Error, Integer, RArray, RModule, RString, Ruby, Value};

use crate::failure::Arg;
use crate::memory;
use crate::{debug_text, guarded};

pub use ferro_time_core::error_debug::*;

/// An argument from Ruby, as the error's `new` took it: a String, `true`
/// or `false`, or an Integer that fits a `usize`; `None` for anything
/// else, which no time value holds, and for a String that is not UTF-8.
fn arg(ruby: &Ruby, value: Value) -> Result<Option<Arg>, Error> {
    if let Some(text) = RString::from_value(value) {
        return match memory::owned_text(ruby, text) {
            Ok(text) => Ok(Some(Arg::Str(text))),
            Err(error) if error.is_kind_of(ruby.exception_encoding_error()) => Ok(None),
            Err(error) => Err(error),
        };
    }
    if let Some(integer) = Integer::from_value(value) {
        return Ok(integer.to_usize().ok().map(Arg::Index));
    }
    if value.is_kind_of(ruby.class_true_class()) {
        return Ok(Some(Arg::Bool(true)));
    }
    Ok(value
        .is_kind_of(ruby.class_false_class())
        .then_some(Arg::Bool(false)))
}

/// `Native.error_debug`: time's `Debug` text for the error class at
/// `path` with `fields`, or `nil`.
fn error_debug(ruby: &Ruby, path: RString, fields: RArray) -> Result<Option<RString>, Error> {
    let path = memory::owned_text(ruby, path)?;
    let mut args = Vec::with_capacity(fields.len());
    for index in 0..fields.len() {
        let Some(value) = arg(ruby, fields.entry(index.cast_signed())?)? else {
            return Ok(None);
        };
        args.push(value);
    }
    guarded(ruby, || Ok(debug_of(&path, &args)))?
        .map(|debug| debug_text(ruby, &debug))
        .transpose()
}

/// Defines the function on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_debug", function!(error_debug, 2))?;
    Ok(())
}
