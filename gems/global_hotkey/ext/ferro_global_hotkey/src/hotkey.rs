// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! `HotKey`, `Code`, and `Modifiers` (global-hotkey 0.11.0
//! `src/hotkey.rs`, keyboard-types 0.8.3 `src/code.rs` and
//! `src/modifiers.rs`).
//!
//! The Ruby `HotKey` is a `Data` with the crate's four public fields, so
//! a hotkey crosses as its parts, `(mods bits, key name, repeat, id)`, and each
//! function here rebuilds the Rust literal from them
//! (`gems/global_hotkey/docs/contributors/design.md`, "How the halves divide the
//! work"). A `Code` crosses as its name, keyboard-types' `Display`
//! text, and `Modifiers` as its bits.

use std::str::FromStr;

use global_hotkey::hotkey::{Code, HotKey, Modifiers, CMD_OR_CTRL};
use magnus::{Error, RArray, RString, Ruby};

use crate::error::{classify_parse, settle, Failure};
use crate::{guarded, shielded};

/// A hotkey as Ruby holds it: its modifiers' bits, its key's name, its
/// `repeat`, and its id, in the order of the crate's fields
/// (`src/hotkey.rs:52-62`).
pub type Parts = (u32, String, bool, u32);

/// The parts of `hotkey`.
pub fn parts(hotkey: &HotKey) -> Parts {
    (
        hotkey.mods.bits(),
        hotkey.key.to_string(),
        hotkey.repeat,
        hotkey.id,
    )
}

/// The `Code` named `name`, by keyboard-types' `FromStr`, or its
/// `UnrecognizedCodeError` (keyboard-types `src/code.rs:716-954`), which
/// global-hotkey does not re-export.
fn code(name: &str) -> Result<Code, Failure> {
    Code::from_str(name)
        .map_err(|error| Failure::new("Hotkey::UnrecognizedCodeError", error.to_string()))
}

/// The Rust literal `HotKey { mods, key, id }` for `parts`.
pub fn hotkey(parts: Parts) -> Result<HotKey, Failure> {
    let (bits, key, repeat, id) = parts;
    Ok(HotKey {
        mods: Modifiers::from_bits_retain(bits),
        key: code(&key)?,
        repeat,
        id,
    })
}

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

/// `CMD_OR_CTRL`'s bits: `META` on macOS, `CONTROL` elsewhere
/// (`src/hotkey.rs:33-36`). The compiler evaluates them, so no crate code
/// runs when Ruby asks.
const CMD_OR_CTRL_BITS: u32 = CMD_OR_CTRL.bits();

/// `CMD_OR_CTRL_BITS`, for Ruby.
pub const fn cmd_or_ctrl() -> u32 {
    CMD_OR_CTRL_BITS
}

/// The discriminant of the `Code` named `name`, by keyboard-types'
/// `FromStr`, which is its place in keyboard-types' `Ord`.
pub fn code_from_str(ruby: &Ruby, name: String) -> RArray {
    settle(ruby, guarded(move || Ok(code(&name)? as u32)))
}

/// How many `Code` variants keyboard-types 0.8.3 has: one past the last
/// one's discriminant (`src/code.rs:488`), since a fieldless enum numbers
/// its variants from zero in order. A cast runs no crate code.
pub const fn code_count() -> u32 {
    Code::ZoomToggle as u32 + 1
}

/// Every named flag of `Modifiers`, in declaration order, with its bits:
/// bitflags' own table (keyboard-types `src/modifiers.rs:15-32`).
pub fn modifier_flags(ruby: &Ruby) -> Result<Vec<(String, u32)>, Error> {
    shielded(ruby, || Ok(flag_table()))
}

/// `modifier_flags`, without the guard.
fn flag_table() -> Vec<(String, u32)> {
    Modifiers::all()
        .iter_names()
        .map(|(name, flag)| (name.to_owned(), flag.bits()))
        .collect()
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

/// `modifiers_debug`, without the guard.
fn modifiers_text(bits: u32) -> String {
    format!("{:?}", Modifiers::from_bits_retain(bits))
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

/// `flag_debug` for a Rust string.
fn flag_text(name: &str, bits: u32) -> String {
    format!("{:?}", FlagText(name, Modifiers::from_bits_retain(bits)))
}

/// A flag's name and value, written as `#[derive(Debug)]` writes
/// `Flag { name, value }`.
struct FlagText<'a>(&'a str, Modifiers);

impl std::fmt::Debug for FlagText<'_> {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("Flag")
            .field("name", &self.0)
            .field("value", &self.1)
            .finish()
    }
}

#[cfg(test)]
mod tests {
    use super::{code, code_count, flag_table, flag_text, hotkey, modifiers_text, parts};
    use global_hotkey::hotkey::{Code, HotKey, Modifiers};

    #[test]
    fn flag_debug_is_bitflags_derived_debug() {
        use bitflags::Flags;
        for flag in Modifiers::FLAGS {
            assert_eq!(
                flag_text(flag.name(), flag.value().bits()),
                format!("{flag:?}")
            );
        }
        assert_eq!(
            flag_text("SHIFT", 0x200),
            "Flag { name: \"SHIFT\", value: Modifiers(SHIFT) }"
        );
    }

    #[test]
    fn a_hotkeys_debug_is_global_hotkeys() {
        let hotkey = HotKey::new(Some(Modifiers::SHIFT), Code::KeyD);
        assert_eq!(
            format!("{hotkey:?}"),
            "HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }"
        );
        assert_eq!(format!("{:?}", Code::KeyD), "KeyD");
    }

    #[test]
    fn parts_round_trip_to_the_same_literal() {
        let original = HotKey::new(Some(Modifiers::SHIFT | Modifiers::ALT), Code::F19);
        assert_eq!(hotkey(parts(&original)), Ok(original));
    }

    #[test]
    fn a_repeating_hotkeys_parts_round_trip() {
        let original = HotKey::new_with_repeat(Some(Modifiers::SHIFT), Code::KeyR, true);
        let rebuilt = hotkey(parts(&original)).expect("parts of a hotkey");
        assert!(rebuilt.repeat);
        assert_eq!(
            format!("{rebuilt:?}"),
            "HotKey { mods: Modifiers(SHIFT), key: KeyR, repeat: true, id: 33554468 }"
        );
    }

    #[test]
    fn a_literal_keeps_whatever_id_it_was_given() {
        let made = hotkey((0, "KeyA".to_owned(), false, 7)).expect("KeyA is a code");
        assert_eq!(made.id(), 7);
    }

    #[test]
    fn an_unknown_key_name_is_keyboard_types_error() {
        let failure = code("Nope").expect_err("no such code");
        assert_eq!(failure.path, "Hotkey::UnrecognizedCodeError");
        assert_eq!(failure.message, "Unrecognized code");
    }

    // keyboard-types' `Default for Code` (src/lib.rs:43-47), which
    // `Code.default` answers in Ruby.
    #[test]
    fn the_default_code_is_unidentified() {
        assert_eq!(Code::default(), Code::Unidentified);
        assert_eq!(format!("{:?}", Code::default()), "Unidentified");
    }

    #[test]
    fn codes_number_from_zero_to_the_last_variant() {
        assert_eq!(Code::Backquote as u32, 0);
        assert_eq!(code_count(), 216);
    }

    #[test]
    fn the_flag_table_lists_all_fourteen_flags() {
        let flags = flag_table();
        assert_eq!(flags.len(), 14);
        assert_eq!(flags.first(), Some(&("ALT".to_owned(), 0x1)));
        assert_eq!(flags.last(), Some(&("SUPER".to_owned(), 0x2000)));
    }

    #[test]
    fn debug_text_is_bitflags() {
        assert_eq!(modifiers_text(0), "Modifiers(0x0)");
        assert_eq!(modifiers_text(0x208), "Modifiers(CONTROL | SHIFT)");
        assert_eq!(modifiers_text(0x1_0001), "Modifiers(ALT | 0x10000)");
    }
}
