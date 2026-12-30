// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The unit variants of `KeyCode` by name, the `Debug` texts of
//! `ModifiersState` (tao 0.38.0 `src/keyboard.rs:105-130`), and the tests of the texts the gem's Ruby
//! copies from tao.

mod units;

use tao::keyboard::{KeyCode, ModifiersState};

use units::UNITS;

/// The unit variant of `KeyCode` named `name`, which is its derived `Debug`
/// text. tao's `FromStr` reads other names (`src/keyboard.rs:672-822`).
#[must_use]
pub fn unit(name: &str) -> Option<KeyCode> {
    UNITS
        .iter()
        .find_map(|(each, code)| (*each == name).then_some(*code))
}

/// bitflags' `Debug` text of the `ModifiersState` that holds `bits`.
#[must_use]
pub fn modifiers_state_text(bits: u32) -> String {
    format!("{:?}", ModifiersState::from_bits_retain(bits))
}

/// The text of a flag of `ModifiersState` named `name` with `bits`, as
/// bitflags' derived `Debug` for its `Flag` writes it.
#[must_use]
pub fn flag_text(name: &str, bits: u32) -> String {
    format!(
        "{:?}",
        FlagText(name, ModifiersState::from_bits_retain(bits))
    )
}

/// A flag's name and value, written as `#[derive(Debug)]` writes
/// `Flag { name, value }`.
struct FlagText<'a>(&'a str, ModifiersState);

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
    use tao::event::{DeviceEvent, ElementState, RawKeyEvent};
    use tao::keyboard::{KeyCode, ModifiersState, NativeKeyCode};

    use super::{flag_text, modifiers_state_text, unit, units::UNITS};

    /// Each name in the generated table is the one Ruby has for the variant.
    #[test]
    fn every_unit_key_code_is_found_by_its_debug_text() {
        for (_, code) in UNITS {
            assert_eq!(unit(&format!("{code:?}")), Some(*code));
        }
        assert_eq!(unit("Unidentified"), None);
    }

    /// The flags `lib/ferro/tao/modifiers_state.rb` defines, with the bits
    /// it gives each, are tao's, in tao's order.
    #[test]
    fn the_ruby_side_s_flags_are_taos() {
        let table: Vec<(&str, u32)> = ModifiersState::all()
            .iter_names()
            .map(|(name, flag)| (name, flag.bits()))
            .collect();
        assert_eq!(
            table,
            [
                ("SHIFT", 0x4),
                ("CONTROL", 0x20),
                ("ALT", 0x100),
                ("SUPER", 0x800)
            ]
        );
    }

    /// bitflags' `Debug` for a value, which `modifiers_state_debug` answers.
    #[test]
    fn a_value_s_debug_text_is_bitflags() {
        assert_eq!(modifiers_state_text(0), "ModifiersState(0x0)");
        assert_eq!(
            modifiers_state_text(0x24),
            "ModifiersState(SHIFT | CONTROL)"
        );
        assert_eq!(
            modifiers_state_text(0x10004),
            "ModifiersState(SHIFT | 0x10000)"
        );
    }

    /// `flag_text` writes what bitflags' derived `Debug` for a `Flag`
    /// writes, for every flag.
    #[test]
    fn flag_text_is_bitflags_derived_debug() {
        for (name, flag) in ModifiersState::all().iter_names() {
            let derived = format!("{:?}", bitflags_flag(name, flag));
            assert_eq!(flag_text(name, flag.bits()), derived);
        }
        assert_eq!(
            flag_text("SHIFT", 0x4),
            "Flag { name: \"SHIFT\", value: ModifiersState(SHIFT) }"
        );
    }

    /// bitflags' own `Flag`, as `Flags::FLAGS` holds it.
    fn bitflags_flag(name: &str, value: ModifiersState) -> &'static bitflags::Flag<ModifiersState> {
        use bitflags::Flags;
        ModifiersState::FLAGS
            .iter()
            .find(|flag| flag.name() == name && flag.value().bits() == value.bits())
            .expect("a flag of the table")
    }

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
