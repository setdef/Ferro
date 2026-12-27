// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl's parsers for an entry (kdl 6.7.1 `src/entry.rs`), and the texts it
//! panics with when a node is indexed for an entry it lacks
//! (`src/node.rs`).

use kdl::{KdlEntry, KdlError};

/// The text `KdlNode`'s `Index<usize>` panics with for an argument it does
/// not have (`src/node.rs:781-787`), which `KdlNode#[]` raises first.
pub const ARGUMENT_OUT_OF_RANGE: &str = "Argument out of range.";

/// The text `KdlNode`'s `Index<&str>` panics with for a property it does
/// not have (`src/node.rs:795-801`), which `KdlNode#[]` raises first.
pub const NO_SUCH_PROPERTY: &str = "No such property.";

/// # Errors
///
/// kdl's `KdlError` for text that is not an entry.
pub fn parse_text(text: &str) -> Result<KdlEntry, KdlError> {
    KdlEntry::parse(text)
}

/// # Errors
///
/// kdl's `KdlError` for text that is not an entry.
pub fn from_str_text(text: &str) -> Result<KdlEntry, KdlError> {
    text.parse()
}

/// `KdlEntry::parse_v1` (`src/entry.rs:217-222`).
///
/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 1 entry.
#[cfg(feature = "v1")]
pub fn parse_v1_text(text: &str) -> Result<KdlEntry, KdlError> {
    KdlEntry::parse_v1(text)
}

#[cfg(test)]
mod tests {
    use std::panic::{self, AssertUnwindSafe};

    use kdl::KdlNode;

    use super::{from_str_text, parse_text, ARGUMENT_OUT_OF_RANGE, NO_SUCH_PROPERTY};
    use crate::panic_of;

    /// `parse_v1` reads KDL version 1 (`src/entry.rs:217-222`).
    #[cfg(feature = "v1")]
    #[test]
    fn parse_v1_reads_kdl_1() {
        let entry = super::parse_v1_text("key=null").unwrap();
        assert_eq!(entry.name().map(kdl::KdlIdentifier::value), Some("key"));
        assert_eq!(entry.value(), &kdl::KdlValue::Null);
        #[cfg(not(feature = "v1-fallback"))]
        assert!(parse_text("key=null").is_err());
    }

    /// `ensure_v1` writes an entry that kept no format from its value, and
    /// cuts an Integer to an `i64` with `*i as i64` (`src/entry.rs:371`),
    /// which the gem keeps.
    #[cfg(feature = "v1")]
    #[test]
    fn ensure_v1_cuts_an_integer_without_a_format_to_an_i64() {
        for (integer, text) in [(1_i128 << 63, " -9223372036854775808"), (1 << 64, " 0")] {
            let mut entry = super::KdlEntry::new(kdl::KdlValue::Integer(integer));
            entry.ensure_v1();
            assert_eq!(entry.to_string(), text);
        }
    }

    /// The message of the panic `index` raises on `node`.
    fn panic_text(index: impl FnOnce() -> String) -> String {
        let payload = panic::catch_unwind(AssertUnwindSafe(index)).unwrap_err();
        panic_of(&payload).0
    }

    /// `KdlNode#[]` refuses an argument the node does not have with the text
    /// the crate's `Index<usize>` panics with.
    #[test]
    fn index_out_of_range_panics_with_the_text_the_gem_raises() {
        let node: KdlNode = "a 1 key=2".parse().unwrap();
        assert_eq!(node[0], 1.into());
        assert_eq!(panic_text(|| node[1].to_string()), ARGUMENT_OUT_OF_RANGE);
    }

    /// `KdlNode#[]` refuses a property the node does not have with the text
    /// the crate's `Index<&str>` panics with.
    #[test]
    fn a_missing_property_panics_with_the_text_the_gem_raises() {
        let node: KdlNode = "a 1 key=2".parse().unwrap();
        assert_eq!(node["key"], 2.into());
        assert_eq!(panic_text(|| node["other"].to_string()), NO_SUCH_PROPERTY);
    }

    /// `KdlEntry::parse` and its `FromStr` are one parse, with or without
    /// `v1-fallback` (`src/entry.rs:204-214`, `:469-475`).
    #[test]
    fn parse_and_from_str_read_alike() {
        assert_eq!(parse_text(" a=1 "), from_str_text(" a=1 "));
        assert!(parse_text("1.").is_err());
        assert!(from_str_text("1.").is_err());
        assert_eq!(parse_text("a=true"), from_str_text("a=true"));
    }

    /// Without `v1-fallback`, KDL 1's `true` is no entry.
    #[cfg(not(feature = "v1-fallback"))]
    #[test]
    fn kdl_1_is_no_entry_without_the_v1_fallback() {
        assert!(parse_text("a=true").is_err());
        assert!(from_str_text("a=true").is_err());
    }

    /// With `v1-fallback`, `parse` tries KDL 2 and then KDL 1
    /// (`src/entry.rs:204-214`), and `FromStr` calls it (`:469-475`); an
    /// entry that is neither raises KDL 2's errors, though the text looks
    /// like KDL 1.
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn parse_and_from_str_fall_back_to_kdl_1() {
        assert_eq!(parse_text("a=true"), super::parse_v1_text("a=true"));
        assert!(parse_text("a=true").is_ok());
        assert_eq!(from_str_text("a=true"), parse_text("a=true"));
        assert_eq!(parse_text("a=#true"), from_str_text("a=#true"));
        assert!(parse_text("a=true ").is_ok());
        for text in ["a=true=1", "1."] {
            assert!(parse_text(text).is_err());
            assert_eq!(parse_text(text), from_str_text(text));
            assert_ne!(parse_text(text), super::parse_v1_text(text));
        }
    }
}
