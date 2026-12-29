// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The functions for `HotKey`, `Code`, and `Modifiers` (global-hotkey
//! 0.11.0 `src/hotkey.rs`, keyboard-types 0.8.3 `src/code.rs` and
//! `src/modifiers.rs`).
//!
//! A hotkey crosses as its parts, which `ferro_global_hotkey_core` turns
//! into the Rust literal and back.

use std::str::FromStr;

use ferro_global_hotkey_core::error::classify_parse;
use ferro_global_hotkey_core::guarded;
pub use ferro_global_hotkey_core::hotkey::{cmd_or_ctrl, code_count, hotkey, parts, Parts};
use ferro_global_hotkey_core::hotkey::{code, flag_table, flag_text, modifiers_text};
use ferro_global_hotkey_dylib::global_hotkey::hotkey::{HotKey, Modifiers};
use magnus::{Error, RArray, RString, Ruby};

use crate::error::settle;
use crate::shielded;

/// `HotKey::new_with_repeat(mods, key, repeat)` (`src/hotkey.rs:118-134`),
/// which `HotKey::new` (`:106-108`) calls with `false`: its parts.
pub fn hotkey_new(ruby: &Ruby, bits: Option<u32>, key: String, repeat: bool) -> RArray {
    settle(
        ruby,
        guarded(move || {
            Ok(parts(&HotKey::new_with_repeat(
                bits.map(Modifiers::from_bits_retain),
                code(&key)?,
                repeat,
            )))
        }),
    )
}

/// `HotKey::from_str` (`src/hotkey.rs:181-185`), which both `TryFrom`
/// impls share: the parts, or the `HotKeyParseError` it returned.
pub fn hotkey_parse(ruby: &Ruby, text: String) -> RArray {
    settle(
        ruby,
        guarded(move || {
            HotKey::from_str(&text)
                .map(|hotkey| parts(&hotkey))
                .map_err(|error| classify_parse(&error))
        }),
    )
}

/// `HotKey::matches(modifiers, key)` (`src/hotkey.rs:140-147`).
pub fn hotkey_matches(ruby: &Ruby, parts: Parts, bits: u32, key: String) -> RArray {
    settle(
        ruby,
        guarded(move || {
            let hotkey = hotkey(parts)?;
            Ok(hotkey.matches(Modifiers::from_bits_retain(bits), code(&key)?))
        }),
    )
}

/// `HotKey::into_string` (`src/hotkey.rs:149-166`), which `Display`
/// writes.
pub fn hotkey_into_string(ruby: &Ruby, parts: Parts) -> RArray {
    settle(ruby, guarded(move || Ok(hotkey(parts)?.into_string())))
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

/// The `Debug` keyboard-types derives for the `Code` named `name`
/// (`src/code.rs:22`): the variant's name.
pub fn code_debug(ruby: &Ruby, name: RString) -> Result<String, Error> {
    let name = name.to_string()?;
    shielded(ruby, || {
        code(&name)
            .map(|found| format!("{found:?}"))
            .map_err(|failure| Error::new(ruby.exception_type_error(), failure.message))
    })
}

/// The `Debug` global-hotkey derives for the `HotKey` literal `parts`
/// (`src/hotkey.rs:51`), which shows `repeat`.
pub fn hotkey_debug(ruby: &Ruby, parts: Parts) -> Result<String, Error> {
    shielded(ruby, || {
        hotkey(parts)
            .map(|found| format!("{found:?}"))
            .map_err(|failure| Error::new(ruby.exception_type_error(), failure.message))
    })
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
