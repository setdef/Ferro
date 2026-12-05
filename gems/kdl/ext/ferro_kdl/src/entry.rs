// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Entry`, a `KdlEntry` at its place in a tree, and the functions
//! that read and change one and find one in a node (kdl 6.7.1
//! `src/entry.rs`, `src/node.rs`).
//!
//! An entry is one a node's reader answered, or one parsed alone, which is
//! the top of a tree of its own (`place.rs`). A parse runs as a document's
//! does, without the GVL and on a large stack, since the parser's recovery
//! from a bad entry reads a block comment after it recursively, as it does
//! after an identifier (`gems/kdl/docs/contributors/design.md`,
//! "Identifiers").

use kdl::{KdlEntry, KdlEntryFormat, KdlError, KdlValue};
use magnus::{function, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, Value};

use crate::document::{self, failure, Document};
use crate::identifier::Identifier;
use crate::node::{self, Node};
use crate::node_key::key_of;
use crate::place::{define_copies, lost, Held, Holder, Loan, Spot};
use crate::span::{set_span, Span};
use crate::stack::{self, Root, Tree};
use crate::{capture, digest, gvl, value, Panic};

/// The text `KdlNode`'s `Index<usize>` panics with for an argument it does
/// not have (`src/node.rs:781-787`), which `KdlNode#[]` raises first.
pub const ARGUMENT_OUT_OF_RANGE: &str = "Argument out of range.";

/// The text `KdlNode`'s `Index<&str>` panics with for a property it does
/// not have (`src/node.rs:795-801`), which `KdlNode#[]` raises first.
pub const NO_SUCH_PROPERTY: &str = "No such property.";

/// An entry at its place in a tree: an entry of the node at the spot, or
/// the entry the tree holds. A change copies a tree that anything else
/// holds before it changes it, and kdl's entry is `Send` and `Sync`, so a
/// frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Entry",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct Entry(Held);

impl Holder for Entry {
    const CLASS: &'static str = "Ferro::Kdl::Native::Entry";

    fn held(&self) -> &Held {
        &self.0
    }

    fn holding(spot: Spot) -> Self {
        Self(Held::new(spot))
    }
}

/// Fails to compile if kdl's entry stops being `Send` and `Sync`, which
/// `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlEntry>();

/// kdl's entry at `spot`.
fn at<'a>(ruby: &Ruby, spot: &'a Spot) -> Result<&'a KdlEntry, Error> {
    spot.entry().ok_or_else(|| lost(ruby))
}

/// Raises a caught panic as the gem's base `Error`.
fn raised<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic.into_error(ruby))
}

/// Runs a call into kdl, raising a caught panic as the gem's base `Error`.
fn guarded<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    raised(ruby, capture(call))
}

/// Runs `read` on kdl's entry at `entry`'s place.
fn read<T>(ruby: &Ruby, entry: &Entry, read: impl FnOnce(&KdlEntry) -> T) -> Result<T, Error> {
    let spot = entry.0.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    guarded(ruby, || read(kdl))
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
        Ok(spot) => ruby.obj_wrap(Entry::holding(spot)).as_value(),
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

/// `KdlEntry::parse_v1` (`src/entry.rs:217-222`).
#[cfg(feature = "v1")]
fn parse_v1_text(text: &str) -> Result<KdlEntry, KdlError> {
    KdlEntry::parse_v1(text)
}

/// `KdlEntry.parse_v1`, only in a build with `v1`.
#[cfg(feature = "v1")]
fn parse_v1(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_v1_text)
}

/// `KdlEntry`'s `FromStr` (`src/entry.rs:469-475`).
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, from_str_text)
}

/// `name` (`src/entry.rs:55`), a copy of the identifier.
fn name(ruby: &Ruby, entry: &Entry) -> Result<Option<Identifier>, Error> {
    read(ruby, entry, |kdl| kdl.name().cloned().map(Identifier))
}

/// `ty` (`src/entry.rs:101`), a copy of the identifier.
fn ty(ruby: &Ruby, entry: &Entry) -> Result<Option<Identifier>, Error> {
    read(ruby, entry, |kdl| kdl.ty().cloned().map(Identifier))
}

/// `value` (`src/entry.rs:70`), as `[tag, field]`.
fn entry_value(ruby: &Ruby, entry: &Entry) -> Result<Value, Error> {
    let spot = entry.0.spot(ruby)?;
    Ok(value::parts(ruby, at(ruby, &spot)?.value()))
}

/// `span` (`src/entry.rs:90`), as the offset and the length miette's
/// `SourceSpan` holds.
fn span(ruby: &Ruby, entry: &Entry) -> Result<(usize, usize), Error> {
    read(ruby, entry, |kdl| (kdl.span().offset(), kdl.span().len()))
}

/// `format` (`src/entry.rs:116`), as its eight text fields in the order the
/// crate declares them, and `autoformat_keep`.
fn format(ruby: &Ruby, entry: &Entry) -> Result<Option<(Vec<String>, bool)>, Error> {
    read(ruby, entry, |kdl| {
        kdl.format().map(|format| {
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
        })
    })
}

/// The `KdlEntryFormat` with these eight text fields, in the order the
/// crate declares them, and `autoformat_keep`, or `ArgumentError` for
/// another number of texts.
fn format_of(
    ruby: &Ruby,
    fields: Vec<String>,
    autoformat_keep: bool,
) -> Result<KdlEntryFormat, Error> {
    let [value_repr, leading, trailing, after_ty, before_ty_name, after_ty_name, after_key, after_eq] =
        <[String; 8]>::try_from(fields).map_err(|fields| {
            Error::new(
                ruby.exception_arg_error(),
                format!("an entry's format has 8 texts, not {}", fields.len()),
            )
        })?;
    Ok(KdlEntryFormat {
        value_repr,
        leading,
        trailing,
        after_ty,
        before_ty_name,
        after_ty_name,
        after_key,
        after_eq,
        autoformat_keep,
    })
}

/// `KdlEntryFormat`'s derived `Debug` (`src/entry.rs:478`), of the format
/// with these eight text fields and `autoformat_keep`.
fn format_debug(ruby: &Ruby, fields: Vec<String>, autoformat_keep: bool) -> Result<String, Error> {
    let format = format_of(ruby, fields, autoformat_keep)?;
    guarded(ruby, || format!("{format:?}"))
}

/// `len` (`src/entry.rs:155`): the bytes of the entry's text.
fn len(ruby: &Ruby, entry: &Entry) -> Result<usize, Error> {
    read(ruby, entry, KdlEntry::len)
}

/// `is_empty` (`src/entry.rs:160`): whether the entry's text is empty.
fn is_empty(ruby: &Ruby, entry: &Entry) -> Result<bool, Error> {
    read(ruby, entry, KdlEntry::is_empty)
}

/// `KdlEntry`'s `Display` (`src/entry.rs:404-448`).
fn to_s(ruby: &Ruby, entry: &Entry) -> Result<String, Error> {
    read(ruby, entry, ToString::to_string)
}

/// `KdlEntry`'s `Debug` (`src/entry.rs:11`).
fn debug(ruby: &Ruby, entry: &Entry) -> Result<String, Error> {
    read(ruby, entry, |kdl| format!("{kdl:?}"))
}

/// `KdlEntry`'s `PartialEq` (`src/entry.rs:21-29`), which leaves the span
/// out.
fn eq(ruby: &Ruby, left: &Entry, right: &Entry) -> Result<bool, Error> {
    let (left, right) = (left.0.spot(ruby)?, right.0.spot(ruby)?);
    let (left, right) = (at(ruby, &left)?, at(ruby, &right)?);
    guarded(ruby, || left == right)
}

/// `KdlEntry`'s `Hash` (`src/entry.rs:31-39`), which leaves the span out,
/// through std's default hasher.
fn hash(ruby: &Ruby, entry: &Entry) -> Result<i64, Error> {
    read(ruby, entry, digest)
}

/// Runs `change` on the entry `entry` holds, which it makes its own first
/// (`place.rs`), refusing a frozen one as Ruby's `rb_check_frozen` does.
fn changed<R: Send>(
    ruby: &Ruby,
    entry: Obj<Entry>,
    change: impl FnOnce(&mut KdlEntry) -> R + Send,
) -> Result<R, Error> {
    entry.check_frozen()?;
    entry.0.change_entry(ruby, Loan::Refused, change)
}

/// `set_name` (`src/entry.rs:65`), with a copy of the identifier, or `None`
/// for `nil`.
fn set_name(ruby: &Ruby, entry: Obj<Entry>, name: Option<&Identifier>) -> Result<(), Error> {
    let name = name.map(|name| name.0.clone());
    changed(ruby, entry, |kdl| kdl.set_name(name))
}

/// `set_value` (`src/entry.rs:80`), of the value `[tag, field]` stands for.
fn set_value(ruby: &Ruby, entry: Obj<Entry>, parts: (usize, Value)) -> Result<(), Error> {
    let value: KdlValue = value::value_of(parts)?;
    changed(ruby, entry, |kdl| kdl.set_value(value))
}

/// `set_span` (`src/entry.rs:96`), with the `impl Into<SourceSpan>`
/// argument as miette converts it (`span.rs`).
fn entry_set_span(
    ruby: &Ruby,
    entry: Obj<Entry>,
    first: usize,
    second: usize,
    shape: usize,
) -> Result<(), Error> {
    let span = Span::of(ruby, first, second, shape)?;
    changed(ruby, entry, |kdl| set_span!(kdl, span))
}

/// `set_ty` (`src/entry.rs:111`), with a copy of the identifier.
fn set_ty(ruby: &Ruby, entry: Obj<Entry>, ty: &Identifier) -> Result<(), Error> {
    let ty = ty.0.clone();
    changed(ruby, entry, |kdl| kdl.set_ty(ty))
}

/// `set_format` (`src/entry.rs:126`), of a format with these eight text
/// fields and `autoformat_keep`.
fn set_format(
    ruby: &Ruby,
    entry: Obj<Entry>,
    fields: Vec<String>,
    autoformat_keep: bool,
) -> Result<(), Error> {
    let format = format_of(ruby, fields, autoformat_keep)?;
    changed(ruby, entry, |kdl| kdl.set_format(format))
}

/// `clear_format` (`src/entry.rs:144`).
fn clear_format(ruby: &Ruby, entry: Obj<Entry>) -> Result<(), Error> {
    changed(ruby, entry, KdlEntry::clear_format)
}

/// `keep_format` (`src/entry.rs:166`).
fn keep_format(ruby: &Ruby, entry: Obj<Entry>) -> Result<(), Error> {
    changed(ruby, entry, KdlEntry::keep_format)
}

/// `autoformat` (`src/entry.rs:173`).
fn autoformat(ruby: &Ruby, entry: Obj<Entry>) -> Result<(), Error> {
    changed(ruby, entry, KdlEntry::autoformat)
}

/// `ensure_v2` (`src/entry.rs:224`).
fn ensure_v2(ruby: &Ruby, entry: Obj<Entry>) -> Result<(), Error> {
    changed(ruby, entry, KdlEntry::ensure_v2)
}

/// `ensure_v1` (`src/entry.rs:291`).
#[cfg(feature = "v1")]
fn ensure_v1(ruby: &Ruby, entry: Obj<Entry>) -> Result<(), Error> {
    changed(ruby, entry, KdlEntry::ensure_v1)
}

/// Ends the loan of `entry`'s place to a block and runs `change`, which
/// stores what the block had through the crate's `&mut` accessor, under
/// one lock (`borrow.rs`).
fn returned<R: Send>(
    ruby: &Ruby,
    entry: Obj<Entry>,
    change: impl FnOnce(&mut KdlEntry) -> R + Send,
) -> Result<R, Error> {
    entry.check_frozen()?;
    entry.0.change_entry(ruby, Loan::Ends, change)
}

/// Stores the copy `name_mut`'s block had (`src/entry.rs:60`).
fn return_name(ruby: &Ruby, entry: Obj<Entry>, name: &Identifier) -> Result<(), Error> {
    let name = name.0.clone();
    returned(ruby, entry, |kdl| {
        if let Some(place) = kdl.name_mut() {
            *place = name;
        }
    })
}

/// Stores the value `value_mut`'s block answered (`src/entry.rs:75`).
fn return_value(ruby: &Ruby, entry: Obj<Entry>, parts: (usize, Value)) -> Result<(), Error> {
    let value = value::value_of(parts)?;
    returned(ruby, entry, |kdl| *kdl.value_mut() = value)
}

/// Stores the copy `ty_mut`'s block had (`src/entry.rs:106`).
fn return_ty(ruby: &Ruby, entry: Obj<Entry>, ty: &Identifier) -> Result<(), Error> {
    let ty = ty.0.clone();
    returned(ruby, entry, |kdl| {
        if let Some(place) = kdl.ty_mut() {
            *place = ty;
        }
    })
}

/// Stores the format `format_mut`'s block answered (`src/entry.rs:121`),
/// of these eight text fields and `autoformat_keep`.
fn return_format(
    ruby: &Ruby,
    entry: Obj<Entry>,
    fields: Vec<String>,
    autoformat_keep: bool,
) -> Result<(), Error> {
    let format = format_of(ruby, fields, autoformat_keep)?;
    returned(ruby, entry, |kdl| {
        if let Some(place) = kdl.format_mut() {
            *place = format;
        }
    })
}

/// The entry at `found` among `entries`, at its place in the node at
/// `spot`, found by address.
fn placed(spot: &Spot, entries: &[KdlEntry], found: Option<&KdlEntry>) -> Option<Entry> {
    let found = found?;
    entries
        .iter()
        .position(|entry| std::ptr::eq(entry, found))
        .map(|index| Entry::holding(spot.entry_at(index)))
}

/// `KdlNode::entries` (`src/node.rs:118`): each entry at its place.
fn entries(ruby: &Ruby, node: &Node) -> Result<RArray, Error> {
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    let count = raised(ruby, capture(|| kdl.entries().len()))?;
    Ok(ruby.ary_from_iter((0..count).map(|index| Entry::holding(spot.entry_at(index)))))
}

/// `KdlNode::entry` (`src/node.rs:154`): the entry the crate finds for
/// `key`, `[tag, field]` as `NodeKey` reads it, at its place.
fn entry(ruby: &Ruby, node: &Node, key: (usize, Value)) -> Result<Option<Entry>, Error> {
    let key = key_of(key)?;
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    let found = guarded(ruby, || kdl.entry(key))?;
    Ok(placed(&spot, kdl.entries(), found))
}

/// An entry in a tree of its own, holding a copy of `entry`: what a block
/// borrows, so that the node's tree is not shared while the block runs,
/// and storing the block's copy back changes the node in place.
fn owned(entry: &KdlEntry) -> Entry {
    Entry::holding(Spot::top(Tree::new(Root::Entry(entry.clone()))))
}

/// The node's entries as `entries_mut` lends them (`src/node.rs:124`): a
/// copy of each, in a tree of its own.
fn entries_owned(ruby: &Ruby, node: &Node) -> Result<RArray, Error> {
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    let copies = guarded(ruby, || kdl.entries().iter().map(owned).collect::<Vec<_>>())?;
    Ok(ruby.ary_from_iter(copies))
}

/// The entry `iter_mut` lends at `index` (`src/node.rs:534`), the `index`th
/// the crate's `EntryIterMut` yields (`:495-502`), as a copy in a tree of
/// its own, or `None` past the last.
fn entry_owned_at(ruby: &Ruby, node: &Node, index: usize) -> Result<Option<Entry>, Error> {
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    guarded(ruby, || kdl.entries().get(index).map(owned))
}

/// The entry `entry_mut` lends for `key` (`src/node.rs:188`), the one the
/// crate's `entry` finds, as a copy in a tree of its own.
fn entry_owned(ruby: &Ruby, node: &Node, key: (usize, Value)) -> Result<Option<Entry>, Error> {
    let key = key_of(key)?;
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    guarded(ruby, || kdl.entry(key).map(owned))
}

/// `KdlNode::get` (`src/node.rs:552`): the value the crate finds for `key`,
/// as `[tag, field]`.
fn get(ruby: &Ruby, node: &Node, key: (usize, Value)) -> Result<Option<Value>, Error> {
    let key = key_of(key)?;
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    let found = guarded(ruby, || kdl.get(key))?;
    Ok(found.map(|found| value::parts(ruby, found)))
}

/// The values of `values` as `[tag, field]` pairs.
fn all_parts<'a>(ruby: &Ruby, values: impl Iterator<Item = &'a KdlValue>) -> RArray {
    ruby.ary_from_iter(values.map(|found| value::parts(ruby, found)))
}

/// `KdlDocument::get_arg` (`src/document.rs:109`), as `[tag, field]`.
fn get_arg(ruby: &Ruby, document: &Document, name: String) -> Result<Option<Value>, Error> {
    let spot = document.spot(ruby)?;
    let kdl = document::at(ruby, &spot)?;
    let found = guarded(ruby, move || kdl.get_arg(&name))?;
    Ok(found.map(|found| value::parts(ruby, found)))
}

/// What `KdlDocument::iter_args` yields (`src/document.rs:137`), each as
/// `[tag, field]`.
fn iter_args(ruby: &Ruby, document: &Document, name: String) -> Result<RArray, Error> {
    let spot = document.spot(ruby)?;
    let kdl = document::at(ruby, &spot)?;
    let found = guarded(ruby, move || kdl.iter_args(&name).collect::<Vec<_>>())?;
    Ok(all_parts(ruby, found.into_iter()))
}

/// What `KdlDocument::iter_dash_args` yields (`src/document.rs:176`), each
/// as `[tag, field]`.
fn iter_dash_args(ruby: &Ruby, document: &Document, name: String) -> Result<RArray, Error> {
    let spot = document.spot(ruby)?;
    let kdl = document::at(ruby, &spot)?;
    let found = guarded(ruby, move || kdl.iter_dash_args(&name).collect::<Vec<_>>())?;
    Ok(all_parts(ruby, found.into_iter()))
}

/// Defines `Native::Entry`, the functions on `Native` that read and change
/// one, and the texts of `KdlNode`'s `Index` panics.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates an entry only for a copy, which holds no value until
    // the copy gives it one (`place.rs`).
    define_copies!(native.define_class("Entry", ruby.class_object())?, Entry);
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <Entry as magnus::TypedData>::class(ruby);
    native.const_set("ARGUMENT_OUT_OF_RANGE", ARGUMENT_OUT_OF_RANGE)?;
    native.const_set("NO_SUCH_PROPERTY", NO_SUCH_PROPERTY)?;
    native.define_singleton_method("entry_parse", function!(parse, 1))?;
    native.define_singleton_method("entry_from_str", function!(from_str, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("entry_parse_v1", function!(parse_v1, 1))?;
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
    native.define_singleton_method("entry_set_name", function!(set_name, 2))?;
    native.define_singleton_method("entry_set_value", function!(set_value, 2))?;
    native.define_singleton_method("entry_set_span", function!(entry_set_span, 4))?;
    native.define_singleton_method("entry_set_ty", function!(set_ty, 2))?;
    native.define_singleton_method("entry_set_format", function!(set_format, 3))?;
    native.define_singleton_method("entry_clear_format", function!(clear_format, 1))?;
    native.define_singleton_method("entry_keep_format", function!(keep_format, 1))?;
    native.define_singleton_method("entry_autoformat", function!(autoformat, 1))?;
    native.define_singleton_method("entry_ensure_v2", function!(ensure_v2, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("entry_ensure_v1", function!(ensure_v1, 1))?;
    native.define_singleton_method("entry_return_name", function!(return_name, 2))?;
    native.define_singleton_method("entry_return_value", function!(return_value, 2))?;
    native.define_singleton_method("entry_return_ty", function!(return_ty, 2))?;
    native.define_singleton_method("entry_return_format", function!(return_format, 3))?;
    native.define_singleton_method("node_entries", function!(entries, 1))?;
    native.define_singleton_method("node_entry", function!(entry, 2))?;
    native.define_singleton_method("node_entries_owned", function!(entries_owned, 1))?;
    native.define_singleton_method("node_entry_owned", function!(entry_owned, 2))?;
    native.define_singleton_method("node_entry_owned_at", function!(entry_owned_at, 2))?;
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
