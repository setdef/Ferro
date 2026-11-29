// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! The two expressions of usage-lib 7.4.1's `spec_flag!` that can panic
//! (`src/macros.rs:57-58`). The rest of each macro is the builder calls
//! Ruby makes. An input on which either panics is refused first, as the
//! error rule of `translation.md` has it, with `ArgumentError` and the
//! text of the panic, which a test drives for each refusal.

use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

/// What `$short.chars().nth(1).expect("short flag must be -X format")`
/// (`src/macros.rs:57`) answers: the second character of a short flag's
/// text, or the text of the panic.
fn short_of(text: &str) -> Result<char, String> {
    text.chars()
        .nth(1)
        .ok_or_else(|| "short flag must be -X format".to_owned())
}

/// What `&$long[2..]` (`src/macros.rs:58`) answers: a long flag's text
/// without its first two bytes, or the text of the panic that `str`'s
/// slicing raises (`library/core/src/str/mod.rs`, `slice_error_fail_rt`,
/// its first and fourth cases, the ones a start of 2 can reach).
fn long_of(text: &str) -> Result<&str, String> {
    let begin = 2;
    let len = text.len();
    if begin > len {
        return Err(format!(
            "start byte index {begin} is out of bounds for string of length {len}"
        ));
    }
    if !text.is_char_boundary(begin) {
        let floor = text.floor_char_boundary(begin);
        let ceil = text.ceil_char_boundary(begin);
        let range = floor..ceil;
        let character = text[floor..ceil].chars().next().unwrap_or_default();
        return Err(format!(
            "start byte index {begin} is not a char boundary; it is inside {character:?} (bytes {range:?} of string)"
        ));
    }
    Ok(&text[begin..])
}

/// The `ArgumentError` that refuses an input with the panic's text.
fn refusal(ruby: &Ruby, text: String) -> Error {
    Error::new(ruby.exception_arg_error(), text)
}

/// `Native.macro_short`.
fn macro_short(ruby: &Ruby, text: RString) -> Result<String, Error> {
    short_of(&text.to_string()?)
        .map(String::from)
        .map_err(|panic| refusal(ruby, panic))
}

/// `Native.macro_long`.
fn macro_long(ruby: &Ruby, text: RString) -> Result<String, Error> {
    long_of(&text.to_string()?)
        .map(str::to_owned)
        .map_err(|panic| refusal(ruby, panic))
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

    /// The inputs on which a short flag's expression panics, and on which
    /// not.
    const SHORTS: [&str; 6] = ["", "-", "x", "-v", "-xyz", "-é"];

    /// The inputs on which a long flag's expression panics, and on which
    /// not: shorter than two bytes, cut inside a character of two, three,
    /// and four bytes, and whole.
    const LONGS: [&str; 11] = [
        "",
        "-",
        "é",
        "--",
        "-é",
        "-€",
        "-😀",
        "😀",
        "é-",
        "--verbose",
        "---verbose",
    ];

    #[test]
    fn a_short_is_the_second_character() {
        assert_eq!(short_of("-v"), Ok('v'));
        assert_eq!(short_of("-xyz"), Ok('x'));
        assert_eq!(short_of("-é"), Ok('é'));
    }

    /// Each refusal has the text of the panic that the macro's own
    /// expression raises, so a Rust release that rewords it fails here.
    #[test]
    fn a_short_refused_has_the_panics_text() {
        for text in SHORTS {
            let real = capture(|| text.chars().nth(1).expect("short flag must be -X format"));
            match real {
                Ok(character) => assert_eq!(short_of(text), Ok(character), "{text:?}"),
                Err(panic) => assert_eq!(short_of(text), Err(panic.0), "{text:?}"),
            }
        }
        assert_eq!(
            short_of("-"),
            Err("short flag must be -X format".to_owned())
        );
    }

    #[test]
    fn a_long_drops_two_bytes() {
        assert_eq!(long_of("--verbose"), Ok("verbose"));
        assert_eq!(long_of("--"), Ok(""));
        assert_eq!(long_of("é-"), Ok("-"));
    }

    #[test]
    fn a_long_refused_has_the_panics_text() {
        for text in LONGS {
            let real = capture(|| text[2..].to_owned());
            match real {
                Ok(rest) => assert_eq!(long_of(text), Ok(rest.as_str()), "{text:?}"),
                Err(panic) => assert_eq!(long_of(text), Err(panic.0), "{text:?}"),
            }
        }
    }
}
