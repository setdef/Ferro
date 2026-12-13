// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! tao's keyboard values (tao 0.38.0 `src/keyboard.rs`) as the gem's Ruby
//! reads them. A `KeyCode` crosses as its variant's name, a Symbol, which
//! is its derived `Debug` text, or as `[:Unidentified, native]` for the one
//! variant with a field; a `NativeKeyCode` as `:Unidentified` or
//! `[:Gtk, 38]`. The Ruby side holds a constant for each unit variant
//! (`lib/ferro/tao/key_code/variants.rb`, written by
//! `tasks/tao_keyboard.rb`), so no table of names is kept here.

use magnus::{prelude::*, Error, Ruby, Symbol, Value};
use tao::keyboard::{KeyCode, NativeKeyCode};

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
    Ok(())
}

#[cfg(test)]
mod tests {
    use tao::event::{DeviceEvent, ElementState, RawKeyEvent};
    use tao::keyboard::{KeyCode, NativeKeyCode};

    /// The texts `lib/ferro/tao/key_code.rb`, `raw_key_event.rb`, and
    /// `device_event.rb` build in Ruby: tao's derived `Debug` and its
    /// `Display for KeyCode` (`src/keyboard.rs:824-831`), which quotes
    /// `"Unidentified"` as `Debug` prints a `&str`.
    #[test]
    fn the_keyboard_texts_the_ruby_side_copies_are_taos() {
        let unidentified = KeyCode::Unidentified(NativeKeyCode::Gtk(38));
        assert_eq!(format!("{unidentified:?}"), "Unidentified(Gtk(38))");
        assert_eq!(unidentified.to_string(), "\"Unidentified\"");
        assert_eq!(KeyCode::KeyA.to_string(), "KeyA");
        assert_eq!(format!("{:?}", KeyCode::Digit1), "Digit1");
        assert_eq!(format!("{:?}", NativeKeyCode::Unidentified), "Unidentified");
        let event = RawKeyEvent {
            physical_key: KeyCode::KeyA,
            state: ElementState::Pressed,
        };
        assert_eq!(
            format!("{event:?}"),
            "RawKeyEvent { physical_key: KeyA, state: Pressed }"
        );
        assert_eq!(
            format!("{:?}", DeviceEvent::Key(event)),
            "Key(RawKeyEvent { physical_key: KeyA, state: Pressed })"
        );
    }

    /// tao's `FromStr` reads names without regard to case and answers
    /// `Unidentified(Unidentified)` for anything else.
    #[test]
    fn from_str_never_fails() {
        assert_eq!("esc".parse::<KeyCode>().ok(), Some(KeyCode::Escape));
        assert_eq!(
            "KeyA".parse::<KeyCode>().ok(),
            Some(KeyCode::Unidentified(NativeKeyCode::Unidentified))
        );
    }
}
