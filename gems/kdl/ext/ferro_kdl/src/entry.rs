// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Entry`, a `KdlEntry` at its place in a tree, and the functions
//! that read one and find one in a node (kdl 6.7.1 `src/entry.rs`,
//! `src/node.rs`).
//!
//! An entry is one a node's reader answered, or one parsed alone, which is
//! the top of a tree of its own (`place.rs`). A parse runs as a document's
//! does, without the GVL and on a large stack, since the parser's recovery
//! from a bad entry reads a block comment after it recursively, as it does
//! after an identifier (`doc/contributors/design/gems/kdl.md`,
//! "Identifiers").

use kdl::{KdlEntry, KdlEntryFormat, KdlError, KdlValue};
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};

use crate::document::{failure, Document};
use crate::identifier::Identifier;
use crate::node::Node;
use crate::node_key::key_of;
use crate::place::{lost, Spot};
use crate::stack::{self, Root, Tree};
use crate::{capture, digest, gvl, value, Panic};

/// The text `KdlNode`'s `Index<usize>` panics with for an argument it does
/// not have (`src/node.rs:781-787`), which `KdlNode#[]` raises first.
pub const ARGUMENT_OUT_OF_RANGE: &str = "Argument out of range.";

/// The text `KdlNode`'s `Index<&str>` panics with for a property it does
/// not have (`src/node.rs:795-801`), which `KdlNode#[]` raises first.
pub const NO_SUCH_PROPERTY: &str = "No such property.";

/// An entry at its place in a tree: entry `index` of the node at the spot,
/// or, where `index` is `None`, the entry the tree holds. Nothing changes
/// the tree, and kdl's entry is `Send` and `Sync`, so a frozen one is
/// shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Entry",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Entry {
    spot: Spot,
    index: Option<usize>,
}

/// Fails to compile if kdl's entry stops being `Send` and `Sync`, which
/// `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlEntry>();

impl Entry {
    /// kdl's entry.
    fn kdl(&self, ruby: &Ruby) -> Result<&KdlEntry, Error> {
        self.spot.entry(self.index).ok_or_else(|| lost(ruby))
    }
}

/// Raises a caught panic as the gem's base `Error`.
fn raised<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic.into_error(ruby))
}

/// Runs a call into kdl, raising a caught panic as the gem's base `Error`.
fn guarded<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    raised(ruby, capture(call))
}

/// Parses `text` with `parser`, without the GVL, on a large stack.
fn parse_with(
    ruby: &Ruby,
    text: String,
    parser: fn(&str) -> Result<KdlEntry, KdlError>,
) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| parser(&text).map(|entry| Spot::top(Tree::new(Root::Entry(entry)))))
    })?;
    Ok(match raised(ruby, outcome.and_then(|outcome| outcome))? {
        Ok(spot) => ruby.obj_wrap(Entry { spot, index: None }).as_value(),
        Err(error) => failure(ruby, &error),
    })
}

fn parse_text(text: &str) -> Result<KdlEntry, KdlError> {
    KdlEntry::parse(text)
}

fn from_str_text(text: &str) -> Result<KdlEntry, KdlError> {
    text.parse()
}

/// `KdlEntry::parse` (`src/entry.rs:204`).
fn parse(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_text)
}

/// `KdlEntry`'s `FromStr` (`src/entry.rs:469-475`).
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, from_str_text)
}

/// `name` (`src/entry.rs:55`), a copy of the identifier.
fn name(ruby: &Ruby, entry: &Entry) -> Result<Option<Identifier>, Error> {
    Ok(entry.kdl(ruby)?.name().cloned().map(Identifier))
}

/// `ty` (`src/entry.rs:101`), a copy of the identifier.
fn ty(ruby: &Ruby, entry: &Entry) -> Result<Option<Identifier>, Error> {
    Ok(entry.kdl(ruby)?.ty().cloned().map(Identifier))
}

/// `value` (`src/entry.rs:70`), as `[tag, field]`.
fn entry_value(ruby: &Ruby, entry: &Entry) -> Result<Value, Error> {
    Ok(value::parts(ruby, entry.kdl(ruby)?.value()))
}

/// `span` (`src/entry.rs:90`), as the offset and the length miette's
/// `SourceSpan` holds.
fn span(ruby: &Ruby, entry: &Entry) -> Result<(usize, usize), Error> {
    let span = entry.kdl(ruby)?.span();
    Ok((span.offset(), span.len()))
}

/// `format` (`src/entry.rs:116`), as its eight text fields in the order the
/// crate declares them, and `autoformat_keep`.
fn format(ruby: &Ruby, entry: &Entry) -> Result<Option<(Vec<String>, bool)>, Error> {
    Ok(entry.kdl(ruby)?.format().map(|format| {
        let fields = vec![
            format.value_repr.clone(),
            format.leading.clone(),
            format.trailing.clone(),
            format.after_ty.clone(),
            format.before_ty_name.clone(),
            format.after_ty_name.clone(),
            format.after_key.clone(),
            format.after_eq.clone(),
        ];
        (fields, format.autoformat_keep)
    }))
}

/// `KdlEntryFormat`'s derived `Debug` (`src/entry.rs:478`), of the format
/// with these eight text fields and `autoformat_keep`.
fn format_debug(ruby: &Ruby, fields: Vec<String>, autoformat_keep: bool) -> Result<String, Error> {
    let [value_repr, leading, trailing, after_ty, before_ty_name, after_ty_name, after_key, after_eq] =
        <[String; 8]>::try_from(fields).map_err(|fields| {
            Error::new(
                ruby.exception_arg_error(),
                format!("an entry's format has 8 texts, not {}", fields.len()),
            )
        })?;
    let format = KdlEntryFormat {
        value_repr,
        leading,
        trailing,
        after_ty,
        before_ty_name,
        after_ty_name,
        after_key,
        after_eq,
        autoformat_keep,
    };
    Ok(format!("{format:?}"))
}

/// `len` (`src/entry.rs:155`): the bytes of the entry's text.
fn len(ruby: &Ruby, entry: &Entry) -> Result<usize, Error> {
    let kdl = entry.kdl(ruby)?;
    guarded(ruby, || kdl.len())
}

/// `is_empty` (`src/entry.rs:160`): whether the entry's text is empty.
fn is_empty(ruby: &Ruby, entry: &Entry) -> Result<bool, Error> {
    let kdl = entry.kdl(ruby)?;
    guarded(ruby, || kdl.is_empty())
}

/// `KdlEntry`'s `Display` (`src/entry.rs:404-448`).
fn to_s(ruby: &Ruby, entry: &Entry) -> Result<String, Error> {
    let kdl = entry.kdl(ruby)?;
    guarded(ruby, || kdl.to_string())
}

/// `KdlEntry`'s `Debug` (`src/entry.rs:11`).
fn debug(ruby: &Ruby, entry: &Entry) -> Result<String, Error> {
    let kdl = entry.kdl(ruby)?;
    guarded(ruby, || format!("{kdl:?}"))
}

/// `KdlEntry`'s `PartialEq` (`src/entry.rs:21-29`), which leaves the span
/// out.
fn eq(ruby: &Ruby, left: &Entry, right: &Entry) -> Result<bool, Error> {
    let (left, right) = (left.kdl(ruby)?, right.kdl(ruby)?);
    guarded(ruby, || left == right)
}

/// `KdlEntry`'s `Hash` (`src/entry.rs:31-39`), which leaves the span out,
/// through std's default hasher.
fn hash(ruby: &Ruby, entry: &Entry) -> Result<i64, Error> {
    let kdl = entry.kdl(ruby)?;
    guarded(ruby, || digest(kdl))
}

/// The entry at `found` among `node`'s entries, at its place, found by
/// address.
fn placed(node: &Node, entries: &[KdlEntry], found: Option<&KdlEntry>) -> Option<Entry> {
    let found = found?;
    entries
        .iter()
        .position(|entry| std::ptr::eq(entry, found))
        .map(|index| Entry {
            spot: node.0.clone(),
            index: Some(index),
        })
}

/// `KdlNode::entries` (`src/node.rs:118`): each entry at its place.
fn entries(ruby: &Ruby, node: &Node) -> Result<RArray, Error> {
    let count = node.kdl(ruby)?.entries().len();
    Ok(ruby.ary_from_iter((0..count).map(|index| Entry {
        spot: node.0.clone(),
        index: Some(index),
    })))
}

/// `KdlNode::entry` (`src/node.rs:154`): the entry the crate finds for
/// `key`, `[tag, field]` as `NodeKey` reads it, at its place.
fn entry(ruby: &Ruby, node: &Node, key: (usize, Value)) -> Result<Option<Entry>, Error> {
    let key = key_of(key)?;
    let kdl = node.kdl(ruby)?;
    let found = guarded(ruby, || kdl.entry(key))?;
    Ok(placed(node, kdl.entries(), found))
}

/// `KdlNode::get` (`src/node.rs:552`): the value the crate finds for `key`,
/// as `[tag, field]`.
fn get(ruby: &Ruby, node: &Node, key: (usize, Value)) -> Result<Option<Value>, Error> {
    let key = key_of(key)?;
    let kdl = node.kdl(ruby)?;
    let found = guarded(ruby, || kdl.get(key))?;
    Ok(found.map(|found| value::parts(ruby, found)))
}

/// The values of `values` as `[tag, field]` pairs.
fn all_parts<'a>(ruby: &Ruby, values: impl Iterator<Item = &'a KdlValue>) -> RArray {
    ruby.ary_from_iter(values.map(|found| value::parts(ruby, found)))
}

/// `KdlDocument::get_arg` (`src/document.rs:109`), as `[tag, field]`.
fn get_arg(ruby: &Ruby, document: &Document, name: String) -> Result<Option<Value>, Error> {
    let kdl = document.kdl(ruby)?;
    let found = guarded(ruby, move || kdl.get_arg(&name))?;
    Ok(found.map(|found| value::parts(ruby, found)))
}

/// What `KdlDocument::iter_args` yields (`src/document.rs:137`), each as
/// `[tag, field]`.
fn iter_args(ruby: &Ruby, document: &Document, name: String) -> Result<RArray, Error> {
    let kdl = document.kdl(ruby)?;
    let found = guarded(ruby, move || kdl.iter_args(&name).collect::<Vec<_>>())?;
    Ok(all_parts(ruby, found.into_iter()))
}

/// What `KdlDocument::iter_dash_args` yields (`src/document.rs:176`), each
/// as `[tag, field]`.
fn iter_dash_args(ruby: &Ruby, document: &Document, name: String) -> Result<RArray, Error> {
    let kdl = document.kdl(ruby)?;
    let found = guarded(ruby, move || kdl.iter_dash_args(&name).collect::<Vec<_>>())?;
    Ok(all_parts(ruby, found.into_iter()))
}

/// Defines `Native::Entry`, the functions on `Native` that read one, and
/// the texts of `KdlNode`'s `Index` panics.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby never allocates an entry: a parse or a reader makes one.
    native
        .define_class("Entry", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (doc/contributors/design/gems/kdl.md, "Ractors").
    let _ = <Entry as magnus::TypedData>::class(ruby);
    native.const_set("ARGUMENT_OUT_OF_RANGE", ARGUMENT_OUT_OF_RANGE)?;
    native.const_set("NO_SUCH_PROPERTY", NO_SUCH_PROPERTY)?;
    native.define_singleton_method("entry_parse", function!(parse, 1))?;
    native.define_singleton_method("entry_from_str", function!(from_str, 1))?;
    native.define_singleton_method("entry_name", function!(name, 1))?;
    native.define_singleton_method("entry_ty", function!(ty, 1))?;
    native.define_singleton_method("entry_value", function!(entry_value, 1))?;
    native.define_singleton_method("entry_span", function!(span, 1))?;
    native.define_singleton_method("entry_format", function!(format, 1))?;
    native.define_singleton_method("entry_format_debug", function!(format_debug, 2))?;
    native.define_singleton_method("entry_len", function!(len, 1))?;
    native.define_singleton_method("entry_is_empty", function!(is_empty, 1))?;
    native.define_singleton_method("entry_to_s", function!(to_s, 1))?;
    native.define_singleton_method("entry_debug", function!(debug, 1))?;
    native.define_singleton_method("entry_eq", function!(eq, 2))?;
    native.define_singleton_method("entry_hash", function!(hash, 1))?;
    native.define_singleton_method("node_entries", function!(entries, 1))?;
    native.define_singleton_method("node_entry", function!(entry, 2))?;
    native.define_singleton_method("node_get", function!(get, 2))?;
    native.define_singleton_method("document_get_arg", function!(get_arg, 2))?;
    native.define_singleton_method("document_iter_args", function!(iter_args, 2))?;
    native.define_singleton_method("document_iter_dash_args", function!(iter_dash_args, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::panic::{self, AssertUnwindSafe};

    use kdl::KdlNode;

    use super::{from_str_text, parse_text, ARGUMENT_OUT_OF_RANGE, NO_SUCH_PROPERTY};
    use crate::panic_of;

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

    /// Without `v1-fallback`, `KdlEntry::parse` and its `FromStr` are one
    /// parse (`src/entry.rs:204-216`, `:469-475`).
    #[test]
    fn parse_and_from_str_read_alike() {
        assert_eq!(parse_text(" a=1 "), from_str_text(" a=1 "));
        assert!(parse_text("1.").is_err());
        assert!(from_str_text("1.").is_err());
    }
}
