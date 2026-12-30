// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's keyboard values (tao 0.38.0 `src/keyboard.rs`) as the gem's Ruby
//! reads them.
//!
//! A `KeyCode` crosses as its variant's name, a Symbol, which
//! is its derived `Debug` text, or as `[:Unidentified, native]` for the one
//! variant with a field; a `NativeKeyCode` as `:Unidentified` or
//! `[:Gtk, 38]`. The Ruby side holds a constant for each unit variant
//! (`lib/ferro/tao/key_code/variants.rb`, written by
//! `tasks/tao_keyboard.rb`), and `ferro_tao_core` a table of them for the way
//! back (`values.rs`).

use magnus::{prelude::*, Error, Ruby, TryConvert, Value};
use tao::keyboard::{KeyCode, NativeKeyCode};

/// A tagged Array of a name and one field.
fn pair(ruby: &Ruby, name: &str, field: Value) -> Value {
    let array = ruby.ary_new_capa(2);
    // Pushing onto a new Array of our own cannot fail: it is not frozen.
    let _ = array.push(ruby.to_symbol(name));
    let _ = array.push(field);
    array.as_value()
}

/// A `NativeKeyCode` (tao 0.38.0 `src/keyboard.rs:183-196`), or
/// `NotImplementedError` for a variant a later tao adds, since the enum is
/// `#[non_exhaustive]`.
///
/// # Errors
///
/// That one.
pub fn native_key_code(ruby: &Ruby, code: NativeKeyCode) -> Result<Value, Error> {
    Ok(match code {
        NativeKeyCode::Unidentified => ruby.to_symbol("Unidentified").as_value(),
        NativeKeyCode::Windows(code) => pair(ruby, "Windows", ruby.into_value(code)),
        NativeKeyCode::MacOS(code) => pair(ruby, "MacOS", ruby.into_value(code)),
        NativeKeyCode::Gtk(code) => pair(ruby, "Gtk", ruby.into_value(code)),
        NativeKeyCode::Android(code) => pair(ruby, "Android", ruby.into_value(code)),
        _ => {
            return Err(Error::new(
                ruby.exception_not_imp_error(),
                format!("ferro-tao does not bind NativeKeyCode::{code:?} yet"),
            ))
        }
    })
}

/// A `KeyCode` (tao 0.38.0 `src/keyboard.rs:198-659`). Every variant but
/// `Unidentified` has no field, so its derived `Debug` text is its name.
///
/// # Errors
///
/// As [`native_key_code`].
pub fn key_code(ruby: &Ruby, code: KeyCode) -> Result<Value, Error> {
    match code {
        KeyCode::Unidentified(native) => {
            Ok(pair(ruby, "Unidentified", native_key_code(ruby, native)?))
        }
        unit => Ok(ruby.to_symbol(format!("{unit:?}")).as_value()),
    }
}

/// The `NativeKeyCode` that `name` and `code` stand for, converting `code`
/// through magnus, which raises `RangeError` past the field's type.
///
/// # Errors
///
/// That one, and `ArgumentError` for a name no variant with a field has.
pub fn native_key_code_from(ruby: &Ruby, name: &str, code: Value) -> Result<NativeKeyCode, Error> {
    Ok(match name {
        "Windows" => NativeKeyCode::Windows(u16::try_convert(code)?),
        "MacOS" => NativeKeyCode::MacOS(u16::try_convert(code)?),
        "Gtk" => NativeKeyCode::Gtk(u16::try_convert(code)?),
        "Android" => NativeKeyCode::Android(i32::try_convert(code)?),
        other => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("no NativeKeyCode variant {other} with a field"),
            ))
        }
    })
}
