// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl's parsers for an identifier (kdl 6.7.1 `src/identifier.rs`).

use kdl::{KdlError, KdlIdentifier};

/// # Errors
///
/// kdl's `KdlError` for text that is not an identifier.
pub fn parse_text(text: &str) -> Result<KdlIdentifier, KdlError> {
    KdlIdentifier::parse(text)
}

/// # Errors
///
/// kdl's `KdlError` for text that is not an identifier.
pub fn from_str_text(text: &str) -> Result<KdlIdentifier, KdlError> {
    text.parse()
}

/// `KdlIdentifier::parse_v1` (`src/identifier.rs:109-114`).
///
/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 1 identifier.
#[cfg(feature = "v1")]
pub fn parse_v1_text(text: &str) -> Result<KdlIdentifier, KdlError> {
    KdlIdentifier::parse_v1(text)
}

#[cfg(test)]
mod tests {
    use kdl::KdlIdentifier;

    /// `parse_v1` reads KDL version 1 (`src/identifier.rs:109-114`).
    #[cfg(feature = "v1")]
    #[test]
    fn parse_v1_reads_kdl_1() {
        let parsed = super::parse_v1_text("\"foo bar\"").unwrap();
        assert_eq!(parsed.value(), "foo bar");
    }

    /// Without `v1-fallback`, `KdlIdentifier::parse` and its `FromStr` read
    /// KDL 2 only (`src/identifier.rs:91-107`, `:167-173`), and KDL 2 has no
    /// `#` in an identifier.
    #[cfg(not(feature = "v1-fallback"))]
    #[test]
    fn kdl_1_is_no_identifier_without_the_v1_fallback() {
        assert!(super::parse_text("foo#bar").is_err());
        assert!(super::from_str_text("foo#bar").is_err());
    }

    /// With `v1-fallback`, `parse` tries KDL 2 and then KDL 1
    /// (`src/identifier.rs:97-107`), and `FromStr` calls it (`:167-173`); an
    /// identifier that is neither raises KDL 2's errors.
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn parse_and_from_str_fall_back_to_kdl_1() {
        assert_eq!(
            super::parse_text("foo#bar"),
            super::parse_v1_text("foo#bar")
        );
        assert!(super::parse_text("foo#bar").is_ok());
        assert_eq!(
            super::from_str_text("foo#bar"),
            super::parse_text("foo#bar")
        );
        assert_eq!(super::parse_text("foo"), super::from_str_text("foo"));
        assert!(super::parse_text("1.").is_err());
        assert_eq!(super::parse_text("1."), super::from_str_text("1."));
        assert_ne!(super::parse_text("1."), super::parse_v1_text("1."));
    }

    /// The crate's `parsing` test (`src/identifier.rs:179-213`) reads an
    /// identifier whose span the gem reports as offset and length.
    #[test]
    fn a_parsed_identifier_has_its_span() {
        let parsed: KdlIdentifier = "foo".parse().unwrap();
        assert_eq!((parsed.span().offset(), parsed.span().len()), (0, 3));
    }
}
