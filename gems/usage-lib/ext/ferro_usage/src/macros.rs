// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! The two expressions of usage-lib 7.4.1's `spec_flag!` that can panic
//! (`src/macros.rs:57-58`, plan 026, decision 10). The rest of each macro
//! is the builder calls Ruby makes. A panic in either is caught and
//! raises the gem's base `Error`, as every panic inside usage does.

use magnus::{function, prelude::*, Error, RModule, Ruby};

use crate::on;

/// `$short.chars().nth(1).expect("short flag must be -X format")`
/// (`src/macros.rs:57`): the second character of a short flag's text.
fn short_of(text: &str) -> char {
    text.chars().nth(1).expect("short flag must be -X format")
}

/// `&$long[2..]` (`src/macros.rs:58`): a long flag's text without its
/// first two bytes.
fn long_of(text: &str) -> &str {
    &text[2..]
}

/// `Native.macro_short`.
fn macro_short(ruby: &Ruby, text: String) -> Result<String, Error> {
    on(ruby, move || short_of(&text).to_string())
}

/// `Native.macro_long`.
fn macro_long(ruby: &Ruby, text: String) -> Result<String, Error> {
    on(ruby, move || long_of(&text).to_owned())
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("macro_short", function!(macro_short, 1))?;
    native.define_singleton_method("macro_long", function!(macro_long, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{long_of, short_of};
    use crate::capture;

    #[test]
    fn a_short_is_the_second_character() {
        assert_eq!(short_of("-v"), 'v');
        assert_eq!(short_of("-xyz"), 'x');
        assert_eq!(short_of("-é"), 'é');
    }

    #[test]
    fn a_short_of_one_character_panics_with_the_macros_text() {
        let panic = capture(|| short_of("-")).unwrap_err();
        assert_eq!(panic.0, "short flag must be -X format");
    }

    #[test]
    fn a_long_drops_two_bytes() {
        assert_eq!(long_of("--verbose"), "verbose");
        assert_eq!(long_of("--"), "");
        assert_eq!(long_of("é-"), "-");
    }

    #[test]
    fn a_long_too_short_or_cut_inside_a_character_panics() {
        assert!(capture(|| long_of("-")).is_err());
        assert!(capture(|| long_of("-é")).is_err());
    }
}
