// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The functions for `HotKey`, `Code`, and `Modifiers` (global-hotkey
//! 0.11.0 `src/hotkey.rs`, keyboard-types 0.8.3 `src/code.rs` and
//! `src/modifiers.rs`).
//!
//! Each crosses by the library's conversions. `Hotkey::Modifiers` works out
//! its answers in Ruby, so it asks here only about its bits.

use std::str::FromStr;

use ferro_global_hotkey_core::error::classify_parse;
use ferro_global_hotkey_core::guarded;
pub use ferro_global_hotkey_core::hotkey::{cmd_or_ctrl, code_count, hotkey, Parts};
use ferro_global_hotkey_core::hotkey::{code, flag_table, flag_text, modifiers_text};
use ferro_global_hotkey_dylib::global_hotkey::hotkey::{Code, HotKey, Modifiers};
use magnus::{Error, RArray, RString, Ruby, Value};

use crate::error::settle;
use ferro_global_hotkey_dylib::error::shielded;
use ferro_global_hotkey_dylib::RubyValue;

/// `HotKey::new_with_repeat(mods, key, repeat)` (`src/hotkey.rs:118-134`),
/// which `HotKey::new` (`:106-108`) calls with `false`.
pub fn hotkey_new(
    ruby: &Ruby,
    mods: Option<Value>,
    key: Value,
    repeat: bool,
) -> Result<Value, Error> {
    let mods = mods.map(Modifiers::from_ruby).transpose()?;
    let key = Code::from_ruby(key)?;
    shielded(ruby, || Ok(HotKey::new_with_repeat(mods, key, repeat)))?.into_ruby(ruby)
}

/// `HotKey::from_str` (`src/hotkey.rs:181-185`), which both `TryFrom`
/// impls share: the hotkey, or the `HotKeyParseError` it returned.
pub fn hotkey_parse(ruby: &Ruby, text: RString) -> Result<RArray, Error> {
    let text = text.to_string()?;
    let parsed = guarded(|| HotKey::from_str(&text).map_err(|error| classify_parse(&error)));
    let hotkey = match parsed {
        Ok(found) => Ok(found.into_ruby(ruby)?),
        Err(failure) => Err(failure),
    };
    Ok(settle(ruby, hotkey))
}

/// `HotKey::matches(modifiers, key)` (`src/hotkey.rs:140-147`).
pub fn hotkey_matches(
    ruby: &Ruby,
    hotkey: Value,
    modifiers: Value,
    key: Value,
) -> Result<bool, Error> {
    let hotkey = HotKey::from_ruby(hotkey)?;
    let modifiers = Modifiers::from_ruby(modifiers)?;
    let key = Code::from_ruby(key)?;
    shielded(ruby, || Ok(hotkey.matches(modifiers, key)))
}

/// `HotKey::into_string` (`src/hotkey.rs:149-166`), which `Display`
/// writes.
pub fn hotkey_into_string(ruby: &Ruby, hotkey: Value) -> Result<String, Error> {
    let hotkey = HotKey::from_ruby(hotkey)?;
    shielded(ruby, || Ok(hotkey.into_string()))
}

/// The discriminant of the `Code` named `name`, by keyboard-types'
/// `FromStr`, which is its place in keyboard-types' `Ord`.
pub fn code_from_str(ruby: &Ruby, name: String) -> RArray {
    settle(ruby, guarded(move || Ok(code(&name)? as u32)))
}

/// Every named flag of `Modifiers`, in declaration order, with its bits:
/// bitflags' own table (keyboard-types `src/modifiers.rs:15-32`).
pub fn modifier_flags(ruby: &Ruby) -> Result<Vec<(String, u32)>, Error> {
    shielded(ruby, || Ok(flag_table()))
}

/// `value` as a `u32`, converted by magnus, which raises `RangeError` or
/// `TypeError` for anything else: the bits a `Modifiers` holds, and a
/// `HotKey`'s id.
pub const fn u32(value: u32) -> u32 {
    value
}

/// bitflags' `Debug` text for `bits`: `Modifiers(SHIFT | CONTROL)`,
/// `Modifiers(0x0)`, or with unknown bits in hex.
pub fn modifiers_debug(ruby: &Ruby, bits: u32) -> Result<String, Error> {
    shielded(ruby, || Ok(modifiers_text(bits)))
}

/// bitflags' `from_name`: the bits of the flag named exactly `name`.
pub fn modifiers_from_name(ruby: &Ruby, name: RString) -> Result<Option<u32>, Error> {
    let name = name.to_string()?;
    shielded(ruby, || {
        Ok(Modifiers::from_name(&name).map(|flag| flag.bits()))
    })
}

/// The `Debug` keyboard-types derives for a `Code` (`src/code.rs:22`): the
/// variant's name.
pub fn code_debug(ruby: &Ruby, code: Value) -> Result<String, Error> {
    let code = Code::from_ruby(code)?;
    shielded(ruby, || Ok(format!("{code:?}")))
}

/// The `Debug` global-hotkey derives for a `HotKey` (`src/hotkey.rs:51`),
/// which shows `repeat`.
pub fn hotkey_debug(ruby: &Ruby, hotkey: Value) -> Result<String, Error> {
    let hotkey = HotKey::from_ruby(hotkey)?;
    shielded(ruby, || Ok(format!("{hotkey:?}")))
}

/// The `Debug` bitflags derives for its `Flag` (bitflags 2.13.2
/// `src/traits.rs:13`), for a flag of `Modifiers` named `name` with
/// `bits`. `Flag::new` takes a `&'static str`, which a Ruby string is
/// not, so this writes the fields with the formatter's `debug_struct`, as
/// the derive does; `flag_debug_is_bitflags_derived_debug` checks the two
/// agree for every flag of the table.
pub fn flag_debug(ruby: &Ruby, name: RString, bits: u32) -> Result<String, Error> {
    let name = name.to_string()?;
    shielded(ruby, || Ok(flag_text(&name, bits)))
}
