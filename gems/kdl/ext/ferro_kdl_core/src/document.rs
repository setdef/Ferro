// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl's parsers and conversions for a document (kdl 6.7.1
//! `src/document.rs`), one function for each the extension hands a text to.

use kdl::{KdlDocument, KdlError};

/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL document.
pub fn parse_text(text: &str) -> Result<KdlDocument, KdlError> {
    KdlDocument::parse(text)
}

/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 2 document.
pub fn parse_v2_text(text: &str) -> Result<KdlDocument, KdlError> {
    KdlDocument::parse_v2(text)
}

/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL document.
pub fn from_str_text(text: &str) -> Result<KdlDocument, KdlError> {
    text.parse()
}

/// `KdlDocument::parse_v1` (`src/document.rs:377-382`), which kdl 4.7.1
/// parses and kdl converts to its own tree.
///
/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 1 document.
#[cfg(feature = "v1")]
pub fn parse_v1_text(text: &str) -> Result<KdlDocument, KdlError> {
    KdlDocument::parse_v1(text)
}

/// `KdlDocument::v1_to_v2` (`src/document.rs:385-390`), which parses KDL 1
/// through kdl 4.7.1, rewrites the document as KDL 2, and prints it.
///
/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 1 document.
#[cfg(feature = "v1")]
pub fn v1_to_v2_text(text: &str) -> Result<String, KdlError> {
    KdlDocument::v1_to_v2(text)
}

/// `KdlDocument::v2_to_v1` (`src/document.rs:394-399`).
///
/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 2 document.
#[cfg(feature = "v1")]
pub fn v2_to_v1_text(text: &str) -> Result<String, KdlError> {
    KdlDocument::v2_to_v1(text)
}

#[cfg(test)]
mod tests {
    use super::{from_str_text, parse_text, parse_v2_text};

    /// `parse_v1` reads KDL version 1 through kdl 4.7.1, where `true` is a
    /// value, and a document prints back as it was read
    /// (`src/document.rs:377-382`).
    #[cfg(feature = "v1")]
    #[test]
    fn parse_v1_reads_kdl_1_and_prints_it_back() {
        let text = "// a\nnode \"two\" true null key=false {\n    child 0x10;\n}\n";
        assert_eq!(super::parse_v1_text(text).unwrap().to_string(), text);
        assert!(parse_v2_text("node true").is_err());
        assert!(super::parse_v1_text("node #true").is_err());
    }

    /// `v1_to_v2` and `v2_to_v1` (`src/document.rs:385-399`) rewrite a
    /// document in the other version's syntax and keep its comments and
    /// layout, and each refuses text in the other version's syntax with
    /// kdl's error.
    #[cfg(feature = "v1")]
    #[test]
    fn the_conversions_rewrite_a_document_in_the_other_versions_syntax() {
        let v1 = "// c\nnode \"plain\" true null key=false {\n    child 0x10;\n}\n";
        let v2 = "// c\nnode plain #true #null key=#false {\n    child 0x10;\n}\n";
        assert_eq!(super::v1_to_v2_text(v1).unwrap(), v2);
        assert_eq!(super::v2_to_v1_text(v2).unwrap(), v1);
        assert!(super::v1_to_v2_text("node #true").is_err());
        assert!(super::v2_to_v1_text("node true").is_err());
    }

    /// kdl's `Display` writes a parsed document back as it was read, which
    /// the Ruby tests rely on.
    #[test]
    fn a_document_prints_as_it_was_parsed() {
        let text = "// a\nnode 1 \"two\" key=#true {\n    child\n}\n";
        assert_eq!(parse_text(text).unwrap().to_string(), text);
    }

    /// Without `v1-fallback`, `parse` is `parse_v2` (`src/document.rs:347-351`),
    /// and so is `FromStr`, which calls it (`:521-527`).
    #[cfg(not(feature = "v1-fallback"))]
    #[test]
    fn parse_is_parse_v2_without_the_v1_fallback() {
        assert_eq!(parse_text("a 1"), parse_v2_text("a 1"));
        assert_eq!(parse_text("a 1."), parse_v2_text("a 1."));
        assert_eq!(from_str_text("a true"), parse_v2_text("a true"));
        assert!(from_str_text("a true").is_err());
    }

    /// With `v1-fallback`, `parse` tries KDL 2 and then KDL 1
    /// (`src/document.rs:352-368`), and `FromStr` calls it (`:521-527`); a
    /// document that is KDL 2 is read as KDL 2.
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn parse_and_from_str_fall_back_to_kdl_1() {
        assert!(parse_v2_text("a true").is_err());
        assert_eq!(parse_text("a true"), super::parse_v1_text("a true"));
        assert!(parse_text("a true").is_ok());
        assert_eq!(from_str_text("a true"), parse_text("a true"));
        assert_eq!(parse_text("a #true"), parse_v2_text("a #true"));
        assert_eq!(from_str_text("a #true"), parse_v2_text("a #true"));
    }

    /// A document that is neither KDL 2 nor KDL 1 raises the error of the
    /// version `detect_v1` says it was meant for: KDL 1's where the text has
    /// ` true` or a first line naming version 1 (`src/document.rs:507-519`),
    /// KDL 2's otherwise (`:355-364`). The two errors differ, so the choice
    /// shows.
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn a_document_that_is_neither_raises_the_error_of_the_version_it_looks_like() {
        let like_v1 = "a true 1.";
        assert!(parse_text(like_v1).is_err());
        assert_eq!(parse_text(like_v1), super::parse_v1_text(like_v1));
        assert_ne!(parse_text(like_v1), parse_v2_text(like_v1));
        assert_eq!(from_str_text(like_v1), parse_text(like_v1));

        let like_neither = "a 1.";
        assert!(parse_text(like_neither).is_err());
        assert_eq!(parse_text(like_neither), parse_v2_text(like_neither));
        assert_ne!(parse_text(like_neither), super::parse_v1_text(like_neither));
        assert_eq!(from_str_text(like_neither), parse_text(like_neither));

        let marked = "// kdl-version 1\na 1.";
        assert_eq!(parse_text(marked), super::parse_v1_text(marked));
        assert_ne!(parse_text(marked), parse_v2_text(marked));
    }

    /// The `Debug` text of miette's `Severity` that `diagnostic` reads is
    /// the variant's name.
    #[test]
    fn a_parse_error_has_severity_error_by_its_debug_text() {
        let error = parse_text("a 1.").unwrap_err();
        assert_eq!(format!("{:?}", error.diagnostics[0].severity), "Error");
    }
}
