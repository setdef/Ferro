// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's keyboard values (tao 0.38.0 `src/keyboard.rs`) as the gem's Ruby
//! reads them. A `KeyCode` crosses as its variant's name, a Symbol, which
//! is its derived `Debug` text, or as `[:Unidentified, native]` for the one
//! variant with a field; a `NativeKeyCode` as `:Unidentified` or
//! `[:Gtk, 38]`. The Ruby side holds a constant for each unit variant
//! (`lib/ferro/tao/key_code/variants.rb`, written by
//! `tasks/tao_keyboard.rb`), so no table of names is kept here.

use ferro_tao_core::keyboard::{flag_text, modifiers_state_text};
use magnus::{prelude::*, Error, RString, Ruby, Symbol, Value};
use tao::keyboard::{KeyCode, ModifiersState, NativeKeyCode};

use crate::panic::{capture, raised};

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
pub fn key_code(ruby: &Ruby, code: KeyCode) -> Result<Value, Error> {
    match code {
        KeyCode::Unidentified(native) => {
            Ok(pair(ruby, "Unidentified", native_key_code(ruby, native)?))
        }
        unit => Ok(ruby.to_symbol(format!("{unit:?}")).as_value()),
    }
}

/// `Native.key_code_from_str`: tao's `FromStr for KeyCode`
/// (`src/keyboard.rs:672-822`), which answers `Ok` for every string.
fn key_code_from_str(ruby: &Ruby, string: String) -> Result<Value, Error> {
    let code = capture(move || string.parse::<KeyCode>())
        .map_err(|panic| raised(ruby, panic))?
        .unwrap_or(KeyCode::Unidentified(NativeKeyCode::Unidentified));
    key_code(ruby, code)
}

/// `Native.key_code_from_scancode`: tao's `KeyCode::from_scancode`
/// (`src/keyboard.rs:666-668`), each platform's table.
fn key_code_from_scancode(ruby: &Ruby, scancode: u32) -> Result<Value, Error> {
    let code = capture(|| KeyCode::from_scancode(scancode)).map_err(|panic| raised(ruby, panic))?;
    key_code(ruby, code)
}

/// The `NativeKeyCode` that `name` and `code` stand for, converting `code`
/// through magnus, which raises `RangeError` past the field's type.
fn native_key_code_from(ruby: &Ruby, name: Symbol, code: Value) -> Result<NativeKeyCode, Error> {
    Ok(match &*name.name()? {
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

/// `Native.native_key_code_debug`: tao's derived `Debug` text of the
/// variant `name` holding `code`.
fn native_key_code_debug(ruby: &Ruby, name: Symbol, code: Value) -> Result<String, Error> {
    Ok(format!("{:?}", native_key_code_from(ruby, name, code)?))
}

/// `Native.u32`: `value` as a `u32`, converted by magnus, which raises
/// `RangeError` or `TypeError` for anything else: the bits a
/// `ModifiersState` holds.
const fn u32(value: u32) -> u32 {
    value
}

/// `Native.modifiers_state_debug`: bitflags' `Debug` text for `bits`
/// (tao 0.38.0 `src/keyboard.rs:105-130`), such as
/// `ModifiersState(SHIFT | CONTROL)`, `ModifiersState(0x0)`, or with
/// unknown bits in hex.
fn modifiers_state_debug(ruby: &Ruby, bits: u32) -> Result<String, Error> {
    capture(|| modifiers_state_text(bits)).map_err(|panic| raised(ruby, panic))
}

/// `Native.modifiers_state_from_name`: bitflags' `from_name`, the bits of
/// the flag named exactly `name`.
fn modifiers_state_from_name(ruby: &Ruby, name: RString) -> Result<Option<u32>, Error> {
    let name = name.to_string()?;
    capture(|| ModifiersState::from_name(&name).map(|flag| flag.bits()))
        .map_err(|panic| raised(ruby, panic))
}

/// `Native.modifiers_state_flag_debug`: the `Debug` bitflags derives for
/// its `Flag` (bitflags 2.13.2 `src/traits.rs:13`), for a flag of
/// `ModifiersState` named `name` with `bits`. `Flag::new` takes a
/// `&'static str`, which a Ruby string is not, so this writes the fields
/// with the formatter's `debug_struct`, as the derive does;
/// `flag_text_is_bitflags_derived_debug` checks the two agree.
fn modifiers_state_flag_debug(ruby: &Ruby, name: RString, bits: u32) -> Result<String, Error> {
    let name = name.to_string()?;
    capture(|| flag_text(&name, bits)).map_err(|panic| raised(ruby, panic))
}

/// Defines the native functions over tao's keyboard values.
pub fn define(native: magnus::RModule) -> Result<(), Error> {
    native.define_singleton_method("key_code_from_str", magnus::function!(key_code_from_str, 1))?;
    native.define_singleton_method(
        "key_code_from_scancode",
        magnus::function!(key_code_from_scancode, 1),
    )?;
    native.define_singleton_method(
        "native_key_code_debug",
        magnus::function!(native_key_code_debug, 2),
    )?;
    native.define_singleton_method("u32", magnus::function!(u32, 1))?;
    native.define_singleton_method(
        "modifiers_state_debug",
        magnus::function!(modifiers_state_debug, 1),
    )?;
    native.define_singleton_method(
        "modifiers_state_from_name",
        magnus::function!(modifiers_state_from_name, 1),
    )?;
    native.define_singleton_method(
        "modifiers_state_flag_debug",
        magnus::function!(modifiers_state_flag_debug, 2),
    )?;
    Ok(())
}
