// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Document`, which holds a parsed `KdlDocument`, and the functions
//! that parse and print one (kdl 6.7.1 `src/document.rs`).
//!
//! A parse answers the document, or `[input, diagnostics]` for the
//! `KdlError` kdl returns in `Err`, so Ruby builds the exception, where its
//! class is defined (`doc/contributors/design/gems/kdl.md`, "Errors").
//! Each diagnostic is `[message, label, help, severity, offset, length]`: the
//! three optional texts as Strings or `nil`, the severity as a Symbol named
//! for miette's variant, and the span as the byte offset and length miette's
//! `SourceSpan` holds.
//!
//! A parse runs on a thread with a large stack, as does every other call
//! that recurses over a document nested more than a few levels
//! (`stack.rs`), and the document is held in a `Tree`, which drops without
//! recursion.

use std::collections::hash_map::DefaultHasher;
use std::hash::{Hash, Hasher};
use std::sync::Arc;

use kdl::{KdlDiagnostic, KdlDocument, KdlError};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

use crate::stack::{self, Tree};
use crate::{gvl, Panic};

/// A parsed document. Nothing changes it after it is made, and kdl's
/// document is `Send` and `Sync`, so a frozen one is shareable
/// (`doc/contributors/design/gems/kdl.md`, "Ractors"). The `Arc` lets work
/// without the GVL keep the document it reads, whatever Ruby does with the
/// object meanwhile, and whichever of the two drops it last takes it apart
/// without recursion (`Tree`).
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Document",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Document(Arc<Tree>);

/// Fails to compile if kdl's document stops being `Send` and `Sync`, which
/// `frozen_shareable` and the extension's Ractor-safe mark rely on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlDocument>();
const _: () = assert_send_and_sync::<KdlError>();

impl Document {
    /// kdl's document.
    fn kdl(&self) -> &KdlDocument {
        &self.0
    }

    /// The levels the document nests.
    fn depth(&self) -> usize {
        self.0.depth()
    }
}

/// A parse function of kdl's: `KdlDocument::parse` (`src/document.rs:347`),
/// `parse_v2` (`:372`), or `from_str` (`:521`).
type Parser = fn(&str) -> Result<KdlDocument, KdlError>;

fn parse_text(text: &str) -> Result<KdlDocument, KdlError> {
    KdlDocument::parse(text)
}

fn parse_v2_text(text: &str) -> Result<KdlDocument, KdlError> {
    KdlDocument::parse_v2(text)
}

fn from_str_text(text: &str) -> Result<KdlDocument, KdlError> {
    text.parse()
}

/// Parses `text` with `parser`, without the GVL, on a large stack.
fn parse_with(ruby: &Ruby, text: String, parser: Parser) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| parser(&text).map(|document| Arc::new(Tree::new(document))))
    })?
    .and_then(|outcome| outcome)
    .map_err(|panic| panic.into_error(ruby))?;
    Ok(match outcome {
        Ok(document) => ruby.obj_wrap(Document(document)).as_value(),
        Err(error) => failure(ruby, &error),
    })
}

/// `KdlDocument.parse` (`src/document.rs:347`).
fn parse(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_text)
}

/// `KdlDocument.parse_v2` (`src/document.rs:372`).
fn parse_v2(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_v2_text)
}

/// `KdlDocument`'s `FromStr` (`src/document.rs:521`).
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, from_str_text)
}

/// `[input, diagnostics]` for the error kdl returned.
fn failure(ruby: &Ruby, error: &KdlError) -> Value {
    let diagnostics = ruby.ary_from_iter(error.diagnostics.iter().map(|d| diagnostic(ruby, d)));
    ruby.ary_new_from_values(&[
        ruby.str_new(&error.input).as_value(),
        diagnostics.as_value(),
    ])
    .as_value()
}

/// One diagnostic as its six fields, the span as an offset and a length.
fn diagnostic(ruby: &Ruby, diagnostic: &KdlDiagnostic) -> Value {
    let text = |field: &Option<String>| -> Value {
        field.as_deref().map_or_else(
            || ruby.qnil().as_value(),
            |text| ruby.str_new(text).as_value(),
        )
    };
    // miette's `Severity` is not re-exported by kdl, so it is read by its
    // `Debug` text, which for a fieldless enum is the variant's name
    // (miette 7.6.0 `src/protocol.rs:186-198`).
    let severity = ruby.to_symbol(format!("{:?}", diagnostic.severity));
    ruby.ary_new_from_values(&[
        text(&diagnostic.message),
        text(&diagnostic.label),
        text(&diagnostic.help),
        severity.as_value(),
        ruby.into_value(diagnostic.span.offset()),
        ruby.into_value(diagnostic.span.len()),
    ])
    .as_value()
}

/// Raises a caught panic as the gem's base `Error`.
fn raised<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic.into_error(ruby))
}

/// `KdlDocument`'s `Display` (`src/document.rs:529`), without the GVL, on a
/// large stack when the document is deep.
fn to_s(ruby: &Ruby, document: &Document) -> Result<String, Error> {
    let depth = document.depth();
    let document = Arc::clone(&document.0);
    let outcome = gvl::released(ruby, move || stack::over(depth, || document.to_string()))?;
    raised(ruby, outcome.and_then(|outcome| outcome))
}

/// `KdlDocument`'s `Debug` (`src/document.rs:31`), on a large stack when
/// the document is deep.
fn debug(ruby: &Ruby, document: &Document) -> Result<String, Error> {
    raised(
        ruby,
        stack::over(document.depth(), || format!("{:?}", document.kdl())),
    )
}

/// `KdlDocument`'s `PartialEq` (`src/document.rs:31-44`), which leaves the
/// span out, on a large stack when either document is deep.
fn eq(ruby: &Ruby, left: &Document, right: &Document) -> Result<bool, Error> {
    let depth = left.depth().max(right.depth());
    raised(ruby, stack::over(depth, || left.kdl() == right.kdl()))
}

/// `KdlDocument`'s `Hash` (`src/document.rs:31-44`), through std's default
/// hasher, whose keys are fixed so that equal documents hash alike. The
/// number has 62 bits, so a Ruby Integer holds it without a Bignum. It runs
/// on a large stack when the document is deep.
fn hash(ruby: &Ruby, document: &Document) -> Result<i64, Error> {
    raised(
        ruby,
        stack::over(document.depth(), || {
            let mut hasher = DefaultHasher::new();
            document.kdl().hash(&mut hasher);
            i64::from_ne_bytes((hasher.finish() >> 2).to_ne_bytes())
        }),
    )
}

/// Defines `Native::Document` and the functions on `Native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby never allocates a document: `parse` makes one, so no object
    // exists without a value.
    native
        .define_class("Document", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("parse", function!(parse, 1))?;
    native.define_singleton_method("parse_v2", function!(parse_v2, 1))?;
    native.define_singleton_method("from_str", function!(from_str, 1))?;
    native.define_singleton_method("document_to_s", function!(to_s, 1))?;
    native.define_singleton_method("document_debug", function!(debug, 1))?;
    native.define_singleton_method("document_eq", function!(eq, 2))?;
    native.define_singleton_method("document_hash", function!(hash, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{parse_text, parse_v2_text};

    /// kdl's `Display` writes a parsed document back as it was read, which
    /// the Ruby tests rely on.
    #[test]
    fn a_document_prints_as_it_was_parsed() {
        let text = "// a\nnode 1 \"two\" key=#true {\n    child\n}\n";
        assert_eq!(parse_text(text).unwrap().to_string(), text);
    }

    /// Without `v1-fallback`, `parse` is `parse_v2` (`src/document.rs:347`),
    /// which the gem's build never has.
    #[test]
    fn parse_is_parse_v2_without_the_v1_fallback() {
        assert_eq!(parse_text("a 1"), parse_v2_text("a 1"));
        assert_eq!(parse_text("a 1."), parse_v2_text("a 1."));
    }

    /// The `Debug` text of miette's `Severity` that `diagnostic` reads is
    /// the variant's name.
    #[test]
    fn a_parse_error_has_severity_error_by_its_debug_text() {
        let error = parse_text("a 1.").unwrap_err();
        assert_eq!(format!("{:?}", error.diagnostics[0].severity), "Error");
    }
}
