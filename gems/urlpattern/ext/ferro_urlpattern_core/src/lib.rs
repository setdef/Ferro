// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The native layer's Rust that calls nothing in Ruby: catching
//! urlpattern's panics, the refusals of the inputs it panics on, reading
//! the `Debug` text of its private types, and what std's `Error` answers
//! (`docs/contributors/design.md`, "The crates"). The extension links it,
//! and its unit tests build a test binary of their own, which links
//! urlpattern and no Ruby.

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

use urlpattern::parser::{Options as ParserOptions, PartModifier, PartType};

pub mod std_error;

/// A panic inside urlpattern, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The `Panic` the operation raised.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation))
        .map_err(|payload| Panic(panic_message(payload.as_ref())))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
#[must_use]
pub fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// The message of the `Error` a panic raises
/// (`docs/contributors/design/translation.md`, the error rule).
#[must_use]
pub fn panicked(panic: &Panic) -> String {
    format!("urlpattern panicked: {}", panic.0)
}

/// A `Debug`-quoted string, unquoted: the text `str`'s `Debug` writes,
/// with each escape it uses read back as the character it stands for
/// (`\n`, `\r`, `\t`, `\0`, `\'`, `\"`, `\\`, and `\u{...}`).
#[must_use]
pub fn unquote(text: &str) -> String {
    let inner = text
        .strip_prefix('"')
        .and_then(|rest| rest.strip_suffix('"'))
        .unwrap_or(text);
    let mut unquoted = String::with_capacity(inner.len());
    let mut chars = inner.chars();
    while let Some(each) = chars.next() {
        if each != '\\' {
            unquoted.push(each);
            continue;
        }
        // A lone trailing backslash cannot come from `Debug`; it stays one.
        match chars.next().unwrap_or('\\') {
            'n' => unquoted.push('\n'),
            'r' => unquoted.push('\r'),
            't' => unquoted.push('\t'),
            '0' => unquoted.push('\0'),
            'u' => unquoted.push(unicode_escape(&mut chars)),
            other => unquoted.push(other),
        }
    }
    unquoted
}

/// The character of a `\u{...}` escape whose `\u` `chars` has read.
fn unicode_escape(chars: &mut std::str::Chars<'_>) -> char {
    // `Debug` writes only a valid scalar value here, so a malformed escape
    // cannot come from the crate; it stays as the replacement character.
    let digits: String = chars
        .skip_while(|each| *each == '{')
        .take_while(|each| *each != '}')
        .collect();
    u32::from_str_radix(&digits, 16)
        .ok()
        .and_then(char::from_u32)
        .unwrap_or(char::REPLACEMENT_CHARACTER)
}

/// The text of the crate's panic on input that is not ASCII.
///
/// `Options::escape_regexp_string` raises it (urlpattern 0.6.0
/// `src/parser.rs:77`), and `Options::generate_segment_wildcard_regexp` and
/// `parse_pattern_string` reach it through a delimiter that is not ASCII (`src/parser.rs:112`). Ruby gets
/// it as an `ArgumentError`, so that the call never panics
/// (`docs/contributors/design/translation.md`, the error rule).
pub const NOT_ASCII: &str = "assertion failed: input.is_ascii()";

/// The refusal for `text`, which the crate would panic on.
#[must_use]
pub fn non_ascii_refusal(text: &str) -> Option<&'static str> {
    (!text.is_ascii()).then_some(NOT_ASCII)
}

/// The refusal for `options`, whose delimiter the crate escapes.
#[must_use]
pub fn delimiter_refusal(options: &ParserOptions) -> Option<&'static str> {
    options
        .delimiter_code_point
        .and_then(|delimiter| non_ascii_refusal(delimiter.encode_utf8(&mut [0; 4])))
}

/// The name of `kind`'s variant.
#[must_use]
pub const fn part_type_name(kind: &PartType) -> &'static str {
    match kind {
        PartType::FixedText => "FixedText",
        PartType::Regexp => "Regexp",
        PartType::SegmentWildcard => "SegmentWildcard",
        PartType::FullWildcard => "FullWildcard",
    }
}

/// The name of `modifier`'s variant.
#[must_use]
pub const fn part_modifier_name(modifier: &PartModifier) -> &'static str {
    match modifier {
        PartModifier::None => "None",
        PartModifier::Optional => "Optional",
        PartModifier::ZeroOrMore => "ZeroOrMore",
        PartModifier::OneOrMore => "OneOrMore",
    }
}

#[cfg(test)]
mod tests {
    use regex::Regex;
    use urlpattern::parser::{PartModifier, PartType};
    use urlpattern::{UrlPattern, UrlPatternOptions};

    use super::{
        capture, delimiter_refusal, non_ascii_refusal, panicked, part_modifier_name,
        part_type_name, Panic, ParserOptions, NOT_ASCII,
    };

    #[test]
    fn unquote_reads_back_each_escape_that_str_debug_writes() {
        for text in [
            "plain",
            "a\nb\rc\td\0e",
            "it's \"quoted\" \\ back",
            "\\n is a backslash and an n",
            "e\u{301}",
            "\u{7f}\u{200b}\u{10ffff}",
            "",
        ] {
            assert_eq!(super::unquote(&format!("{text:?}")), text);
        }
    }

    #[test]
    fn unquote_keeps_a_lone_trailing_backslash() {
        assert_eq!(super::unquote("a\\"), "a\\");
    }

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 7), Ok(7));
    }

    #[test]
    fn capture_catches_a_panic_with_its_message() {
        assert_eq!(
            capture::<()>(|| panic!("the {} panicked", "crate")),
            Err(Panic("the crate panicked".to_owned()))
        );
    }

    #[test]
    fn capture_words_a_payload_that_is_not_text_as_rusts_hook_does() {
        assert_eq!(
            capture::<()>(|| std::panic::panic_any(7_u8)),
            Err(Panic("Box<dyn Any>".to_owned()))
        );
    }

    #[test]
    fn a_panic_raises_the_base_error_worded_for_the_crate() {
        assert_eq!(
            panicked(&Panic("boom".to_owned())),
            "urlpattern panicked: boom"
        );
    }

    /// The crate's error for an init it refuses.
    fn refused(init: urlpattern::UrlPatternInit) -> urlpattern::Error {
        UrlPattern::<Regex>::parse(init, UrlPatternOptions::default())
            .expect_err("the crate should refuse the pattern")
    }

    /// The crate's error for a pathname it refuses.
    fn refused_pathname(pathname: &str) -> urlpattern::Error {
        refused(urlpattern::UrlPatternInit {
            pathname: Some(pathname.to_owned()),
            ..Default::default()
        })
    }

    /// The text of the crate's error for a pathname it refuses.
    fn refusal(pathname: &str) -> String {
        refused_pathname(pathname).to_string()
    }

    // The `Display` texts that `lib/ferro/urlpattern/error.rb` copies, so
    // that a crate release that rewords one fails here.
    #[test]
    fn the_display_texts_the_ruby_side_copies_are_the_crates() {
        assert_eq!(
            refusal("/:"),
            "tokenizer error: invalid name; must be at least length 1 (at char 1)"
        );
        assert_eq!(
            refusal("/\\"),
            "tokenizer error: incomplete escape code (at char 1)"
        );
        assert_eq!(
            refusal("/(?:a)"),
            "tokenizer error: invalid regex: must not start with ?, and may only contain ascii (at char 1)"
        );
        assert_eq!(
            refusal("/:a/:a"),
            "parser error: pattern contains duplicate name a"
        );
        assert_eq!(
            refusal("/{"),
            "parser error: expected token Close, found '' of type End"
        );
        assert_eq!(refusal("/(\\1)"), "regexp error");
        assert_eq!(
            urlpattern::Error::BaseUrlRequired.to_string(),
            "a relative input without a base URL is not valid"
        );
        assert_eq!(
            urlpattern::Error::BaseUrlWithInit.to_string(),
            "specifying both an init object, and a separate base URL is not valid"
        );
    }

    // The `Debug` texts that `lib/ferro/urlpattern/error.rb` writes the
    // layout of, with Rust's quoting of each String, so that a crate
    // release that changes one fails here.
    #[test]
    fn the_debug_texts_the_ruby_side_writes_are_the_crates() {
        assert_eq!(
            format!("{:?}", refused_pathname("/:")),
            "Tokenizer(InvalidName, 1)"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/\\")),
            "Tokenizer(IncompleteEscapeCode, 1)"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/(?:a)")),
            "Tokenizer(InvalidRegex(\"must not start with ?, and may only contain ascii\"), 1)"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/:a/:a")),
            "Parser(DuplicateName(\"a\"))"
        );
        assert_eq!(
            format!("{:?}", refused_pathname("/{")),
            "Parser(ExpectedToken(Close, End, \"\"))"
        );
        assert_eq!(format!("{:?}", refused_pathname("/(\\1)")), "RegExp(())");
        assert_eq!(
            format!(
                "{:?}",
                refused(urlpattern::UrlPatternInit {
                    hostname: Some("a b".to_owned()),
                    ..Default::default()
                })
            ),
            "Url(InvalidDomainCharacter)"
        );
        assert_eq!(
            format!("{:?}", urlpattern::Error::BaseUrlRequired),
            "BaseUrlRequired"
        );
        assert_eq!(
            format!("{:?}", urlpattern::Error::BaseUrlWithInit),
            "BaseUrlWithInit"
        );
        assert_eq!(format!("{:?}", "a\"b#{"), "\"a\\\"b#{\"");
    }

    /// Texts on both sides of what `char::is_ascii` decides.
    const TEXTS: [&str; 7] = ["", "a", "/", "\0", "\u{7f}", "\u{80}", "\u{e9}"];

    // `Options::escape_regexp_string` asserts that its input is ASCII
    // (src/parser.rs:77), and the gem refuses text for which that fails,
    // with the assertion's own message.
    #[test]
    fn escape_regexp_string_panics_on_exactly_the_text_the_gem_refuses() {
        for text in TEXTS.into_iter().chain(["a\u{1f642}", "\u{65e5}\u{672c}"]) {
            let escaped = capture(|| ParserOptions::default().escape_regexp_string(text));
            match non_ascii_refusal(text) {
                Some(refusal) => {
                    assert_eq!(refusal, NOT_ASCII);
                    assert_eq!(escaped, Err(Panic(NOT_ASCII.to_owned())), "{text:?}");
                }
                None => assert!(escaped.is_ok(), "{text:?}"),
            }
        }
    }

    // `Options::generate_segment_wildcard_regexp` escapes the delimiter
    // (src/parser.rs:108-122), so a delimiter that is not ASCII reaches
    // the same assertion.
    #[test]
    fn generate_segment_wildcard_regexp_panics_on_exactly_the_delimiter_the_gem_refuses() {
        for delimiter in TEXTS.into_iter().filter_map(|text| text.chars().next()) {
            let options = ParserOptions {
                delimiter_code_point: Some(delimiter),
                ..ParserOptions::default()
            };
            let generated = capture(|| options.generate_segment_wildcard_regexp());
            match delimiter_refusal(&options) {
                Some(refusal) => {
                    assert_eq!(generated, Err(Panic(refusal.to_owned())), "{delimiter:?}");
                }
                None => assert!(generated.is_ok(), "{delimiter:?}"),
            }
        }
        assert_eq!(delimiter_refusal(&ParserOptions::default()), None);
    }

    // The Ruby side names the variants of the two enums as the crate's
    // `Debug` text does, which `Part`'s values cross as.
    #[test]
    fn the_variant_names_are_the_crates_debug_text() {
        for kind in [
            PartType::FixedText,
            PartType::Regexp,
            PartType::SegmentWildcard,
            PartType::FullWildcard,
        ] {
            assert_eq!(part_type_name(&kind), format!("{kind:?}"));
        }
        for modifier in [
            PartModifier::None,
            PartModifier::Optional,
            PartModifier::ZeroOrMore,
            PartModifier::OneOrMore,
        ] {
            assert_eq!(part_modifier_name(&modifier), format!("{modifier:?}"));
        }
    }

    // `RegexSyntax#debug` answers the variant's name, which the crate's
    // `Debug` text is.
    #[test]
    fn the_regex_syntax_names_are_the_crates_debug_text() {
        assert_eq!(format!("{:?}", urlpattern::RegexSyntax::Rust), "Rust");
        assert_eq!(
            format!("{:?}", urlpattern::RegexSyntax::EcmaScript),
            "EcmaScript"
        );
    }

    // `parse_pattern_string` builds its segment wildcard from the
    // delimiter (src/parser.rs:385), so a delimiter that is not ASCII
    // reaches the assertion there too.
    #[test]
    fn parse_pattern_string_panics_on_the_delimiter_the_gem_refuses() {
        let options = ParserOptions {
            delimiter_code_point: Some('\u{e9}'),
            ..ParserOptions::default()
        };
        let parsed = capture(|| {
            urlpattern::parser::parse_pattern_string("/a", &options, |text| Ok(text.to_owned()))
        });

        assert_eq!(parsed.map(|_| ()), Err(Panic(NOT_ASCII.to_owned())));
        assert_eq!(delimiter_refusal(&options), Some(NOT_ASCII));
    }
}
