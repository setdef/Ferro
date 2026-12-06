// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Document`, which holds a `KdlDocument` at its place in a tree,
//! and the functions that parse, print, and change one (kdl 6.7.1
//! `src/document.rs`).
//!
//! A parse answers the document, or `[input, diagnostics]` for the
//! `KdlError` kdl returns in `Err`, so Ruby builds the exception, where its
//! class is defined (`gems/kdl/docs/contributors/design.md`,
//! "How the halves divide the work").
//! Each diagnostic is `[message, label, help, severity, offset, length]`: the
//! three optional texts as Strings or `nil`, the severity as a Symbol named
//! for miette's variant, and the span as the byte offset and length miette's
//! `SourceSpan` holds.
//!
//! A parse runs on a thread with a large stack, as does every other call
//! that recurses over a document nested more than a few levels
//! (`stack.rs`), and the document is held in a `Tree`, which drops without
//! recursion. A reader answers the place of what it reads in that tree, and
//! a change makes the tree the object's own first (`place.rs`).

use kdl::{KdlDiagnostic, KdlDocument, KdlDocumentFormat, KdlError};
use magnus::{
    function, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, TryConvert, Value,
};

use crate::format_config::Config;
use crate::node::{self, Node};
use crate::place::{define_copies, lost, Held, Holder, Loan, Reach, Spot};
use crate::print::{self, Refused};
use crate::span::{set_span, Span};
use crate::stack::{self, Root, Tree};
use crate::{capture, digest, gvl, value, Panic};

/// A document: one that was parsed, or the children of a node, at its
/// place in the tree it came from (`place.rs`). A change copies a tree that
/// anything else holds before it changes it, and kdl's document is `Send`
/// and `Sync`, so a frozen one is shareable
/// (`gems/kdl/docs/contributors/design.md`, "Ractors"). The tree's `Arc`
/// lets work without the GVL keep the document it reads, whatever Ruby does
/// with the object meanwhile, and whichever of them drops it last takes it
/// apart without recursion (`Tree`).
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Document",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct Document(Held);

impl Holder for Document {
    const CLASS: &'static str = "Ferro::Kdl::Native::Document";

    fn held(&self) -> &Held {
        &self.0
    }

    fn holding(spot: Spot) -> Self {
        Self(Held::new(spot))
    }
}

/// Fails to compile if kdl's document stops being `Send` and `Sync`, which
/// `frozen_shareable` and the extension's Ractor-safe mark rely on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlDocument>();
const _: () = assert_send_and_sync::<KdlError>();

impl Document {
    /// The document's place, as it is now.
    pub(crate) fn spot(&self, ruby: &Ruby) -> Result<Spot, Error> {
        self.0.spot(ruby)
    }
}

/// kdl's document at `spot`.
pub fn at<'a>(ruby: &Ruby, spot: &'a Spot) -> Result<&'a KdlDocument, Error> {
    spot.document().ok_or_else(|| lost(ruby))
}

/// `KdlDocument::new` (`src/document.rs:59`), which is `Default::default`
/// (`:46`): an empty document in a tree of its own.
fn new(ruby: &Ruby) -> Result<Document, Error> {
    raised(
        ruby,
        capture(|| Document::holding(Spot::top(Tree::new(Root::Document(KdlDocument::new()))))),
    )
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

/// `KdlDocument::parse_v1` (`src/document.rs:377-382`), which kdl 4.7.1
/// parses and kdl converts to its own tree.
#[cfg(feature = "v1")]
fn parse_v1_text(text: &str) -> Result<KdlDocument, KdlError> {
    KdlDocument::parse_v1(text)
}

/// `KdlDocument.parse_v1`, only in a build with `v1`.
#[cfg(feature = "v1")]
fn parse_v1(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_v1_text)
}

/// A conversion function of kdl's: `KdlDocument::v1_to_v2` or `v2_to_v1`.
#[cfg(feature = "v1")]
type Converter = fn(&str) -> Result<String, KdlError>;

/// `KdlDocument::v1_to_v2` (`src/document.rs:385-390`), which parses KDL 1
/// through kdl 4.7.1, rewrites the document as KDL 2, and prints it.
#[cfg(feature = "v1")]
fn v1_to_v2_text(text: &str) -> Result<String, KdlError> {
    KdlDocument::v1_to_v2(text)
}

/// `KdlDocument::v2_to_v1` (`src/document.rs:394-399`).
#[cfg(feature = "v1")]
fn v2_to_v1_text(text: &str) -> Result<String, KdlError> {
    KdlDocument::v2_to_v1(text)
}

/// Converts `text` with `converter`, without the GVL, on a large stack, and
/// answers the converted text, or `[input, diagnostics]` for kdl's error.
#[cfg(feature = "v1")]
fn convert_with(ruby: &Ruby, text: String, converter: Converter) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || stack::deep(|| converter(&text)))?
        .and_then(|outcome| outcome)
        .map_err(|panic| panic.into_error(ruby))?;
    Ok(match outcome {
        Ok(answer) => ruby.str_new(&answer).as_value(),
        Err(error) => failure(ruby, &error),
    })
}

/// `KdlDocument.v1_to_v2`, only in a build with `v1`.
#[cfg(feature = "v1")]
fn v1_to_v2(ruby: &Ruby, text: String) -> Result<Value, Error> {
    convert_with(ruby, text, v1_to_v2_text)
}

/// `KdlDocument.v2_to_v1`, only in a build with `v1`.
#[cfg(feature = "v1")]
fn v2_to_v1(ruby: &Ruby, text: String) -> Result<Value, Error> {
    convert_with(ruby, text, v2_to_v1_text)
}

/// Parses `text` with `parser`, without the GVL, on a large stack.
fn parse_with(ruby: &Ruby, text: String, parser: Parser) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| parser(&text).map(|document| Spot::top(Tree::new(Root::Document(document)))))
    })?
    .and_then(|outcome| outcome)
    .map_err(|panic| panic.into_error(ruby))?;
    Ok(match outcome {
        Ok(spot) => ruby.obj_wrap(Document::holding(spot)).as_value(),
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
pub fn failure(ruby: &Ruby, error: &KdlError) -> Value {
    let diagnostics = ruby.ary_from_iter(error.diagnostics.iter().map(|d| diagnostic(ruby, d)));
    ruby.ary_new_from_values(&[
        ruby.str_new(&error.input).as_value(),
        diagnostics.as_value(),
    ])
    .as_value()
}

/// One diagnostic as its six fields, the span as an offset and a length.
pub fn diagnostic(ruby: &Ruby, diagnostic: &KdlDiagnostic) -> Value {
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

/// Runs `print` over the document without the GVL, on a large stack when
/// the tree is deep, and refuses a print on which kdl would panic
/// (`print.rs`).
fn printed<T: Send>(
    ruby: &Ruby,
    document: &Document,
    print: fn(&KdlDocument) -> T,
) -> Result<T, Error> {
    let spot = document.spot(ruby)?;
    let depth = spot.depth();
    let outcome = gvl::released(ruby, move || {
        stack::over(depth, || {
            spot.document()
                .map(|document| print::document(depth, document, print))
        })
    })?;
    raised(ruby, outcome.and_then(|outcome| outcome))?
        .ok_or_else(|| lost(ruby))?
        .map_err(|Refused| print::refusal(ruby))
}

/// `KdlDocument`'s `Display` (`src/document.rs:529`), without the GVL, on a
/// large stack when the tree is deep.
fn to_s(ruby: &Ruby, document: &Document) -> Result<String, Error> {
    printed(ruby, document, ToString::to_string)
}

/// `len` (`src/document.rs:212`), which prints the document, so it runs as
/// `to_s` does.
fn len(ruby: &Ruby, document: &Document) -> Result<usize, Error> {
    printed(ruby, document, KdlDocument::len)
}

/// `is_empty` (`src/document.rs:217`), which prints the document, so it runs
/// as `to_s` does.
fn is_empty(ruby: &Ruby, document: &Document) -> Result<bool, Error> {
    printed(ruby, document, KdlDocument::is_empty)
}

/// `KdlDocument`'s `Debug` (`src/document.rs:23`), on a large stack when
/// the tree is deep.
fn debug(ruby: &Ruby, document: &Document) -> Result<String, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, stack::over(spot.depth(), || format!("{kdl:?}")))
}

/// `KdlDocument`'s `PartialEq` (`src/document.rs:31-37`), which leaves the
/// span out, on a large stack when either tree is deep.
fn eq(ruby: &Ruby, left: &Document, right: &Document) -> Result<bool, Error> {
    let (left, right) = (left.spot(ruby)?, right.spot(ruby)?);
    let depth = left.depth().max(right.depth());
    let (left, right) = (at(ruby, &left)?, at(ruby, &right)?);
    raised(ruby, stack::over(depth, || left == right))
}

/// `KdlDocument`'s `Hash` (`src/document.rs:38-44`), through std's default
/// hasher, whose keys are fixed so that equal documents hash alike. The
/// number has 62 bits, so a Ruby Integer holds it without a Bignum. It runs
/// on a large stack when the tree is deep.
fn hash(ruby: &Ruby, document: &Document) -> Result<i64, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, stack::over(spot.depth(), || digest(kdl)))
}

/// `span` (`src/document.rs:69`), as the offset and the length miette's
/// `SourceSpan` holds.
fn span(ruby: &Ruby, document: &Document) -> Result<(usize, usize), Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        capture(|| {
            let span = kdl.span();
            (span.offset(), span.len())
        }),
    )
}

/// `nodes` (`src/document.rs:187`): each node at its place in the tree.
fn nodes(ruby: &Ruby, document: &Document) -> Result<RArray, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    let count = raised(ruby, capture(|| kdl.nodes().len()))?;
    Ok(ruby.ary_from_iter((0..count).map(|index| Node::holding(spot.child(index)))))
}

/// `get` (`src/document.rs:80`): the node the crate finds, at its place in
/// the tree, found by address among the document's nodes.
fn get(ruby: &Ruby, document: &Document, name: String) -> Result<Option<Node>, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    let found = raised(
        ruby,
        capture(move || {
            let found = kdl.get(&name)?;
            kdl.nodes()
                .iter()
                .position(|node| std::ptr::eq(node, found))
        }),
    )?;
    Ok(found.map(|index| Node::holding(spot.child(index))))
}

/// `format` (`src/document.rs:197`), as its two fields.
fn format(ruby: &Ruby, document: &Document) -> Result<Option<(String, String)>, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        capture(|| {
            kdl.format()
                .map(|format| (format.leading.clone(), format.trailing.clone()))
        }),
    )
}

/// `KdlDocumentFormat`'s derived `Debug` (`src/document.rs:564`), of the
/// format with these fields.
fn format_debug(ruby: &Ruby, leading: String, trailing: String) -> Result<String, Error> {
    raised(
        ruby,
        capture(|| format!("{:?}", KdlDocumentFormat { leading, trailing })),
    )
}

/// Runs `change` on the document `document` holds, which it makes its own
/// first (`place.rs`), refusing a frozen one as Ruby's `rb_check_frozen`
/// does.
fn changed<R: Send>(
    ruby: &Ruby,
    document: Obj<Document>,
    reach: Reach,
    change: impl FnOnce(&mut KdlDocument) -> R + Send,
) -> Result<R, Error> {
    document.check_frozen()?;
    document
        .0
        .change_document(ruby, reach, Loan::Refused, change)
}

/// `set_span` (`src/document.rs:75`), with the `impl Into<SourceSpan>`
/// argument as miette converts it (`span.rs`).
fn set_span(
    ruby: &Ruby,
    document: Obj<Document>,
    first: usize,
    second: usize,
    shape: usize,
) -> Result<(), Error> {
    let span = Span::of(ruby, first, second, shape)?;
    changed(ruby, document, Reach::Flat, |kdl| set_span!(kdl, span))
}

/// `set_format` (`src/document.rs:207`), of a format with these fields.
fn set_format(
    ruby: &Ruby,
    document: Obj<Document>,
    leading: String,
    trailing: String,
) -> Result<(), Error> {
    changed(ruby, document, Reach::Flat, |kdl| {
        kdl.set_format(KdlDocumentFormat { leading, trailing });
    })
}

/// `clear_format` (`src/document.rs:225`).
fn clear_format(ruby: &Ruby, document: Obj<Document>) -> Result<(), Error> {
    changed(ruby, document, Reach::Flat, KdlDocument::clear_format)
}

/// `clear_format_recursive` (`src/document.rs:231`), which recurses over
/// the nodes.
fn clear_format_recursive(ruby: &Ruby, document: Obj<Document>) -> Result<(), Error> {
    changed(
        ruby,
        document,
        Reach::Deep,
        KdlDocument::clear_format_recursive,
    )
}

/// `autoformat` (`src/document.rs:240`), which recurses over the nodes.
fn autoformat(ruby: &Ruby, document: Obj<Document>) -> Result<(), Error> {
    changed(ruby, document, Reach::Deep, KdlDocument::autoformat)
}

/// `autoformat_no_comments` (`src/document.rs:245`), which recurses over the
/// nodes.
fn autoformat_no_comments(ruby: &Ruby, document: Obj<Document>) -> Result<(), Error> {
    changed(
        ruby,
        document,
        Reach::Deep,
        KdlDocument::autoformat_no_comments,
    )
}

/// `autoformat_config` (`src/document.rs:253`), which recurses over the
/// nodes. An `indent_level` that kdl cannot add one to is refused first,
/// with kdl's own text, as `RangeError` (`format_config.rs`).
fn autoformat_config(ruby: &Ruby, document: Obj<Document>, config: &Config) -> Result<(), Error> {
    let fields = config.0.clone();
    changed(ruby, document, Reach::Deep, move |kdl| {
        fields.format_document(kdl)
    })?
    .map_err(|refused| Error::new(ruby.exception_range_error(), refused))
}

/// `ensure_v2` (`src/document.rs:402`), which recurses over the nodes.
fn ensure_v2(ruby: &Ruby, document: Obj<Document>) -> Result<(), Error> {
    changed(ruby, document, Reach::Deep, KdlDocument::ensure_v2)
}

/// `ensure_v1` (`src/document.rs:413`), which recurses over the nodes.
#[cfg(feature = "v1")]
fn ensure_v1(ruby: &Ruby, document: Obj<Document>) -> Result<(), Error> {
    changed(ruby, document, Reach::Deep, KdlDocument::ensure_v1)
}

/// Ends the loan of `document`'s place to a block and runs `change`, which
/// stores what the block had through the crate's `&mut` accessor, under
/// one lock (`borrow.rs`).
fn returned<R: Send>(
    ruby: &Ruby,
    document: Obj<Document>,
    reach: Reach,
    change: impl FnOnce(&mut KdlDocument) -> R + Send,
) -> Result<R, Error> {
    document.check_frozen()?;
    document.0.change_document(ruby, reach, Loan::Ends, change)
}

/// The node `get_mut` lends for `name` (`src/document.rs:85`), the one the
/// crate's `get` finds, as a copy in a tree of its own, made on a large
/// stack when the tree is deep.
fn get_owned(ruby: &Ruby, document: &Document, name: String) -> Result<Option<Node>, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    let found = raised(
        ruby,
        stack::over(spot.depth(), move || kdl.get(&name).cloned()),
    )?;
    Ok(found.map(node::owned))
}

/// The document's nodes as `nodes_mut` lends them (`src/document.rs:192`):
/// a copy of each, in a tree of its own.
fn nodes_owned(ruby: &Ruby, document: &Document) -> Result<RArray, Error> {
    let spot = document.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    let copies = raised(ruby, stack::over(spot.depth(), || kdl.nodes().to_vec()))?;
    Ok(ruby.ary_from_iter(copies.into_iter().map(node::owned)))
}

/// Stores the copy `get_mut`'s block had in the node the crate's `get_mut`
/// finds for `name` (`src/document.rs:85`), the one it found when the
/// block began, since the loan refuses every other change. The node it
/// replaces drops recursively, so the change reaches deep.
fn return_node(
    ruby: &Ruby,
    document: Obj<Document>,
    name: String,
    copy: &Node,
) -> Result<(), Error> {
    let copy = node::node_copy(ruby, copy)?;
    returned(ruby, document, Reach::Deep, move |kdl| {
        if let Some(place) = kdl.get_mut(&name) {
            if let Some(copy) = copy.into_node() {
                *place = copy;
            }
        }
    })
}

/// Stores the nodes `nodes_mut`'s block had (`src/document.rs:192`), a copy
/// of each.
fn return_nodes(ruby: &Ruby, document: Obj<Document>, nodes: RArray) -> Result<(), Error> {
    let nodes = nodes
        .into_iter()
        .map(|item| node::node_copy(ruby, &*Obj::<Node>::try_convert(item)?))
        .collect::<Result<Vec<_>, _>>()?;
    returned(ruby, document, Reach::Deep, |kdl| {
        *kdl.nodes_mut() = nodes.into_iter().filter_map(Tree::into_node).collect();
    })
}

/// Stores the value `get_arg_mut`'s block answered in the value the crate's
/// `get_arg_mut` finds for `name` (`src/document.rs:149`).
fn return_arg(
    ruby: &Ruby,
    document: Obj<Document>,
    name: String,
    value: (usize, Value),
) -> Result<(), Error> {
    let value = value::value_of(value)?;
    returned(ruby, document, Reach::Flat, move |kdl| {
        if let Some(place) = kdl.get_arg_mut(&name) {
            *place = value;
        }
    })
}

/// Stores the format `format_mut`'s block answered (`src/document.rs:202`).
fn return_format(
    ruby: &Ruby,
    document: Obj<Document>,
    leading: String,
    trailing: String,
) -> Result<(), Error> {
    returned(ruby, document, Reach::Flat, |kdl| {
        if let Some(place) = kdl.format_mut() {
            *place = KdlDocumentFormat { leading, trailing };
        }
    })
}

/// Defines `Native::Document` and the functions on `Native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates a document only for a copy, which holds no value until
    // the copy gives it one (`place.rs`).
    define_copies!(
        native.define_class("Document", ruby.class_object())?,
        Document
    );
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <Document as magnus::TypedData>::class(ruby);
    native.define_singleton_method("document_new", function!(new, 0))?;
    native.define_singleton_method("parse", function!(parse, 1))?;
    native.define_singleton_method("parse_v2", function!(parse_v2, 1))?;
    native.define_singleton_method("from_str", function!(from_str, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("parse_v1", function!(parse_v1, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("v1_to_v2", function!(v1_to_v2, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("v2_to_v1", function!(v2_to_v1, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("document_ensure_v1", function!(ensure_v1, 1))?;
    native.define_singleton_method("document_to_s", function!(to_s, 1))?;
    native.define_singleton_method("document_debug", function!(debug, 1))?;
    native.define_singleton_method("document_eq", function!(eq, 2))?;
    native.define_singleton_method("document_hash", function!(hash, 1))?;
    native.define_singleton_method("document_len", function!(len, 1))?;
    native.define_singleton_method("document_is_empty", function!(is_empty, 1))?;
    native.define_singleton_method("document_span", function!(span, 1))?;
    native.define_singleton_method("document_nodes", function!(nodes, 1))?;
    native.define_singleton_method("document_get", function!(get, 2))?;
    native.define_singleton_method("document_format", function!(format, 1))?;
    native.define_singleton_method("document_format_debug", function!(format_debug, 2))?;
    native.define_singleton_method("document_set_span", function!(set_span, 4))?;
    native.define_singleton_method("document_set_format", function!(set_format, 3))?;
    native.define_singleton_method("document_clear_format", function!(clear_format, 1))?;
    native.define_singleton_method(
        "document_clear_format_recursive",
        function!(clear_format_recursive, 1),
    )?;
    native.define_singleton_method("document_autoformat", function!(autoformat, 1))?;
    native.define_singleton_method(
        "document_autoformat_no_comments",
        function!(autoformat_no_comments, 1),
    )?;
    native.define_singleton_method(
        "document_autoformat_config",
        function!(autoformat_config, 2),
    )?;
    native.define_singleton_method("document_ensure_v2", function!(ensure_v2, 1))?;
    native.define_singleton_method("document_get_owned", function!(get_owned, 2))?;
    native.define_singleton_method("document_nodes_owned", function!(nodes_owned, 1))?;
    native.define_singleton_method("document_return_node", function!(return_node, 3))?;
    native.define_singleton_method("document_return_nodes", function!(return_nodes, 2))?;
    native.define_singleton_method("document_return_arg", function!(return_arg, 3))?;
    native.define_singleton_method("document_return_format", function!(return_format, 3))?;
    Ok(())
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
