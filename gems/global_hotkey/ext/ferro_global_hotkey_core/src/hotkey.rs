// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! What the crate and bitflags give for a hotkey's values, with nothing of
//! Ruby's (global-hotkey 0.11.0 `src/hotkey.rs`, keyboard-types 0.8.3
//! `src/code.rs` and `src/modifiers.rs`).

use std::str::FromStr;

use global_hotkey::hotkey::{Code, Modifiers, CMD_OR_CTRL};

use crate::error::Failure;

/// The `Code` named `name`, by keyboard-types' `FromStr`, or its
/// `UnrecognizedCodeError` (keyboard-types `src/code.rs:716-954`), which
/// global-hotkey does not re-export.
///
/// # Errors
///
/// keyboard-types' error for a name that is no `Code`.
pub fn code(name: &str) -> Result<Code, Failure> {
    Code::from_str(name)
        .map_err(|error| Failure::new("Hotkey::UnrecognizedCodeError", error.to_string()))
}

/// `CMD_OR_CTRL`'s bits: `META` on macOS, `CONTROL` elsewhere
/// (`src/hotkey.rs:33-36`). The compiler evaluates them, so no crate code
/// runs when Ruby asks.
const CMD_OR_CTRL_BITS: u32 = CMD_OR_CTRL.bits();

/// `CMD_OR_CTRL_BITS`, for Ruby.
#[must_use]
pub const fn cmd_or_ctrl() -> u32 {
    CMD_OR_CTRL_BITS
}

/// How many `Code` variants keyboard-types 0.8.3 has: one past the last
/// one's discriminant (`src/code.rs:488`), since a fieldless enum numbers
/// its variants from zero in order. A cast runs no crate code.
#[must_use]
pub const fn code_count() -> u32 {
    Code::ZoomToggle as u32 + 1
}

/// `modifier_flags`, without the guard.
#[must_use]
pub fn flag_table() -> Vec<(String, u32)> {
    Modifiers::all()
        .iter_names()
        .map(|(name, flag)| (name.to_owned(), flag.bits()))
        .collect()
}

/// `modifiers_debug`, without the guard.
#[must_use]
pub fn modifiers_text(bits: u32) -> String {
    format!("{:?}", Modifiers::from_bits_retain(bits))
}

/// `flag_debug` for a Rust string.
#[must_use]
pub fn flag_text(name: &str, bits: u32) -> String {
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
    use super::{code, code_count, flag_table, flag_text, modifiers_text};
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
    fn an_unknown_key_name_is_keyboard_types_error() {
        let failure = code("Nope").expect_err("no such code");
        assert_eq!(
            format!("{failure:?}"),
            "Fieldless { path: \"Hotkey::UnrecognizedCodeError\", message: \"Unrecognized code\" }"
        );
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
