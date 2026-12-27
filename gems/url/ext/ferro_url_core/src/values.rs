// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The names of url's `ParseError` and `SyntaxViolation` variants, and what
//! std's `Error` answers for a `ParseError` (url 2.5.9 `src/parser.rs`).

use url::{ParseError, SyntaxViolation};

use crate::{debug_text, Panic};

/// The class path, under `Ferro::Url`, of url's `ParseError` variant
/// (`src/parser.rs:87-98`). A variant a later url adds goes to the base
/// class, since the enum is `#[non_exhaustive]`.
#[must_use]
pub const fn parse_error_path(error: ParseError) -> &'static str {
    match error {
        ParseError::EmptyHost => "ParseError::EmptyHost",
        ParseError::IdnaError => "ParseError::IdnaError",
        ParseError::InvalidPort => "ParseError::InvalidPort",
        ParseError::InvalidIpv4Address => "ParseError::InvalidIpv4Address",
        ParseError::InvalidIpv6Address => "ParseError::InvalidIpv6Address",
        ParseError::InvalidDomainCharacter => "ParseError::InvalidDomainCharacter",
        ParseError::RelativeUrlWithoutBase => "ParseError::RelativeUrlWithoutBase",
        ParseError::RelativeUrlWithCannotBeABaseBase => {
            "ParseError::RelativeUrlWithCannotBeABaseBase"
        }
        ParseError::SetHostOnCannotBeABaseUrl => "ParseError::SetHostOnCannotBeABaseUrl",
        ParseError::Overflow => "ParseError::Overflow",
        _ => "ParseError",
    }
}

/// url's `ParseError` variant named `name`, the last part of its Ruby
/// class's name (`src/parser.rs:49-98`).
#[must_use]
pub fn parse_error_named(name: &str) -> Option<ParseError> {
    Some(match name {
        "EmptyHost" => ParseError::EmptyHost,
        "IdnaError" => ParseError::IdnaError,
        "InvalidPort" => ParseError::InvalidPort,
        "InvalidIpv4Address" => ParseError::InvalidIpv4Address,
        "InvalidIpv6Address" => ParseError::InvalidIpv6Address,
        "InvalidDomainCharacter" => ParseError::InvalidDomainCharacter,
        "RelativeUrlWithoutBase" => ParseError::RelativeUrlWithoutBase,
        "RelativeUrlWithCannotBeABaseBase" => ParseError::RelativeUrlWithCannotBeABaseBase,
        "SetHostOnCannotBeABaseUrl" => ParseError::SetHostOnCannotBeABaseUrl,
        "Overflow" => ParseError::Overflow,
        _ => return None,
    })
}

/// What the three methods of std's `Error` answer for `error`, each error as
/// its `Display` text.
///
/// `description` and `cause` are deprecated, and bound all the same, as the
/// translation table's row for std's `Error` has it.
#[allow(deprecated)]
pub fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

/// The constant name of url's `SyntaxViolation` variant
/// (`src/parser.rs:106-150`), its derived `Debug` text (`src/parser.rs:112`).
///
/// # Errors
///
/// The panic url's `Debug` raised.
pub fn syntax_violation_name(violation: SyntaxViolation) -> Result<String, Panic> {
    debug_text(&violation)
}

/// The `SyntaxViolation` named `name`.
#[must_use]
pub fn syntax_violation(name: &str) -> Option<SyntaxViolation> {
    Some(match name {
        "Backslash" => SyntaxViolation::Backslash,
        "C0SpaceIgnored" => SyntaxViolation::C0SpaceIgnored,
        "EmbeddedCredentials" => SyntaxViolation::EmbeddedCredentials,
        "ExpectedDoubleSlash" => SyntaxViolation::ExpectedDoubleSlash,
        "ExpectedFileDoubleSlash" => SyntaxViolation::ExpectedFileDoubleSlash,
        "FileWithHostAndWindowsDrive" => SyntaxViolation::FileWithHostAndWindowsDrive,
        "NonUrlCodePoint" => SyntaxViolation::NonUrlCodePoint,
        "NullInFragment" => SyntaxViolation::NullInFragment,
        "PercentDecode" => SyntaxViolation::PercentDecode,
        "TabOrNewlineIgnored" => SyntaxViolation::TabOrNewlineIgnored,
        "UnencodedAtSign" => SyntaxViolation::UnencodedAtSign,
        _ => return None,
    })
}

#[cfg(test)]
mod tests {
    use super::{
        parse_error_named, parse_error_path, std_answers, syntax_violation, syntax_violation_name,
    };
    use std::net::{Ipv4Addr, Ipv6Addr};
    use url::{Host, Origin, ParseError, Position, SyntaxViolation};

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Display texts of url 2.5.9's ParseError and
    //   the descriptions of its SyntaxViolation (src/parser.rs:87-150),
    //   which these tests pin

    /// Both of url's impls of std's `Error` are empty (`src/parser.rs:82`,
    /// `:85`), so each variant answers the trait's defaults: std's
    /// `description` text, and no source or cause.
    #[test]
    fn every_parse_error_answers_the_defaults_of_stds_error() {
        for name in [
            "EmptyHost",
            "IdnaError",
            "InvalidPort",
            "InvalidIpv4Address",
            "InvalidIpv6Address",
            "InvalidDomainCharacter",
            "RelativeUrlWithoutBase",
            "RelativeUrlWithCannotBeABaseBase",
            "SetHostOnCannotBeABaseUrl",
            "Overflow",
        ] {
            let error = parse_error_named(name).unwrap();
            assert_eq!(
                std_answers(&error),
                (
                    "description() is deprecated; use Display".to_owned(),
                    None,
                    None
                ),
                "{name}"
            );
        }
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer;
        impl std::fmt::Display for Outer {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&ParseError::EmptyHost)
            }
        }
        let (_, source, cause) = std_answers(&Outer);
        assert_eq!(source.as_deref(), Some("empty host"));
        assert_eq!(cause, source);
    }

    #[test]
    fn each_parse_error_goes_to_its_class_with_urls_text() {
        let cases = [
            (ParseError::EmptyHost, "EmptyHost", "empty host"),
            (
                ParseError::IdnaError,
                "IdnaError",
                "invalid international domain name",
            ),
            (
                ParseError::InvalidPort,
                "InvalidPort",
                "invalid port number",
            ),
            (
                ParseError::InvalidIpv4Address,
                "InvalidIpv4Address",
                "invalid IPv4 address",
            ),
            (
                ParseError::InvalidIpv6Address,
                "InvalidIpv6Address",
                "invalid IPv6 address",
            ),
            (
                ParseError::InvalidDomainCharacter,
                "InvalidDomainCharacter",
                "invalid domain character",
            ),
            (
                ParseError::RelativeUrlWithoutBase,
                "RelativeUrlWithoutBase",
                "relative URL without a base",
            ),
            (
                ParseError::RelativeUrlWithCannotBeABaseBase,
                "RelativeUrlWithCannotBeABaseBase",
                "relative URL with a cannot-be-a-base base",
            ),
            (
                ParseError::SetHostOnCannotBeABaseUrl,
                "SetHostOnCannotBeABaseUrl",
                "a cannot-be-a-base URL doesn\u{2019}t have a host to set",
            ),
            (
                ParseError::Overflow,
                "Overflow",
                "URLs more than 4 GB are not supported",
            ),
        ];
        for (error, variant, text) in cases {
            assert_eq!(parse_error_path(error), format!("ParseError::{variant}"));
            assert_eq!(error.to_string(), text);
            assert_eq!(format!("{error:?}"), variant);
            assert_eq!(parse_error_named(variant), Some(error));
        }
        assert_eq!(parse_error_named("ParseError"), None);
    }

    #[test]
    fn each_syntax_violation_round_trips_by_name_with_its_description() {
        let cases = [
            (SyntaxViolation::Backslash, "backslash"),
            (
                SyntaxViolation::C0SpaceIgnored,
                "leading or trailing control or space character are ignored in URLs",
            ),
            (
                SyntaxViolation::EmbeddedCredentials,
                "embedding authentication information (username or password) in an URL is not recommended",
            ),
            (SyntaxViolation::ExpectedDoubleSlash, "expected //"),
            (SyntaxViolation::ExpectedFileDoubleSlash, "expected // after file:"),
            (
                SyntaxViolation::FileWithHostAndWindowsDrive,
                "file: with host and Windows drive letter",
            ),
            (SyntaxViolation::NonUrlCodePoint, "non-URL code point"),
            (
                SyntaxViolation::NullInFragment,
                "NULL characters are ignored in URL fragment identifiers",
            ),
            (SyntaxViolation::PercentDecode, "expected 2 hex digits after %"),
            (
                SyntaxViolation::TabOrNewlineIgnored,
                "tabs or newlines are ignored in URLs",
            ),
            (
                SyntaxViolation::UnencodedAtSign,
                "unencoded @ sign in username or password",
            ),
        ];
        for (violation, description) in cases {
            let name = syntax_violation_name(violation).expect("a name");
            assert_eq!(syntax_violation(&name), Some(violation));
            assert_eq!(violation.description(), description);
            assert_eq!(violation.to_string(), description);
        }
        assert_eq!(syntax_violation("Nope"), None);
    }

    #[test]
    fn the_values_debug_as_url_derives() {
        assert_eq!(
            format!("{:?}", Host::Domain("example.com".to_owned())),
            "Domain(\"example.com\")"
        );
        assert_eq!(
            format!("{:?}", Host::<String>::Ipv4(Ipv4Addr::new(1, 2, 3, 4))),
            "Ipv4(1.2.3.4)"
        );
        assert_eq!(
            format!("{:?}", Host::<String>::Ipv6(Ipv6Addr::LOCALHOST)),
            "Ipv6(::1)"
        );
        let tuple = Origin::Tuple(
            "https".to_owned(),
            Host::Domain("example.com".to_owned()),
            8443,
        );
        assert_eq!(
            format!("{tuple:?}"),
            "Tuple(\"https\", Domain(\"example.com\"), 8443)"
        );
        let opaque = format!("{:?}", Origin::new_opaque());
        assert!(opaque.starts_with("Opaque(OpaqueOrigin("), "{opaque}");
        assert_eq!(format!("{:?}", Position::BeforePath), "BeforePath");
    }

    // SPDX-SnippetEnd

    /// `Position as u8`, the integer value Ruby's `Position#to_i` answers,
    /// counts from 0 in url's declaration order (`src/slicing.rs:104-122`),
    /// so a url that reorders or adds a variant fails here.
    #[test]
    fn each_position_casts_to_its_place_in_urls_declaration() {
        let positions = [
            Position::BeforeScheme,
            Position::AfterScheme,
            Position::BeforeUsername,
            Position::AfterUsername,
            Position::BeforePassword,
            Position::AfterPassword,
            Position::BeforeHost,
            Position::AfterHost,
            Position::BeforePort,
            Position::AfterPort,
            Position::BeforePath,
            Position::AfterPath,
            Position::BeforeQuery,
            Position::AfterQuery,
            Position::BeforeFragment,
            Position::AfterFragment,
        ];
        for (value, position) in (0_u8..).zip(positions) {
            assert_eq!(position as u8, value, "{position:?}");
        }
    }
}
