// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Node`, a `KdlNode` at its place in a tree, and the functions
//! that read and change one (kdl 6.7.1 `src/node.rs`).
//!
//! A node is one a document's reader answered, or one parsed alone, which
//! is the top of a tree of its own (`place.rs`). A parse answers the node,
//! or `[input, diagnostics]` for the `KdlError` kdl returns in `Err`, as
//! `document.rs` does, and runs as a document's parse does: without the GVL,
//! on a large stack.

use kdl::{KdlEntry, KdlError, KdlNode, KdlNodeFormat};
use magnus::{
    function, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, TryConvert, Value,
};

use crate::document::{failure, Document};
use crate::entry::Entry;
use crate::format_config::Config;
use crate::identifier::Identifier;
use crate::node_key::key_of;
use crate::place::{define_copies, lost, Held, Holder, Loan, Reach, Spot};
use crate::print::{self, Refused};
use crate::span::{set_span, Span};
use crate::stack::{self, Root, Tree};
use crate::{capture, digest, gvl, value, Panic};

/// A node at its place in a tree. A change copies a tree that anything else
/// holds before it changes it, and kdl's node is `Send` and `Sync`, so a
/// frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Node",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct Node(Held);

impl Holder for Node {
    const CLASS: &'static str = "Ferro::Kdl::Native::Node";

    fn held(&self) -> &Held {
        &self.0
    }

    fn holding(spot: Spot) -> Self {
        Self(Held::new(spot))
    }
}

/// Fails to compile if kdl's node stops being `Send` and `Sync`, which
/// `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlNode>();

impl Node {
    /// The node's place, as it is now.
    pub(crate) fn spot(&self, ruby: &Ruby) -> Result<Spot, Error> {
        self.0.spot(ruby)
    }
}

/// kdl's node at `spot`.
pub fn at<'a>(ruby: &Ruby, spot: &'a Spot) -> Result<&'a KdlNode, Error> {
    spot.node().ok_or_else(|| lost(ruby))
}

/// Raises a caught panic as the gem's base `Error`.
fn raised<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic.into_error(ruby))
}

/// Parses `text` with `parser`, without the GVL, on a large stack.
fn parse_with(
    ruby: &Ruby,
    text: String,
    parser: fn(&str) -> Result<KdlNode, KdlError>,
) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| parser(&text).map(|node| Spot::top(Tree::new(Root::Node(node)))))
    })?;
    Ok(match raised(ruby, outcome.and_then(|outcome| outcome))? {
        Ok(spot) => ruby.obj_wrap(Node::holding(spot)).as_value(),
        Err(error) => failure(ruby, &error),
    })
}

fn parse_text(text: &str) -> Result<KdlNode, KdlError> {
    KdlNode::parse(text)
}

fn from_str_text(text: &str) -> Result<KdlNode, KdlError> {
    text.parse()
}

/// `KdlNode::parse` (`src/node.rs:338`).
fn parse(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_text)
}

/// `KdlNode::parse_v1` (`src/node.rs:351-356`).
#[cfg(feature = "v1")]
fn parse_v1_text(text: &str) -> Result<KdlNode, KdlError> {
    KdlNode::parse_v1(text)
}

/// `KdlNode.parse_v1`, only in a build with `v1`.
#[cfg(feature = "v1")]
fn parse_v1(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_v1_text)
}

/// `KdlNode`'s `FromStr` (`src/node.rs:812-818`).
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, from_str_text)
}

/// `name` (`src/node.rs:72`), a copy of the identifier.
fn name(ruby: &Ruby, node: &Node) -> Result<Identifier, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, capture(|| Identifier(kdl.name().clone())))
}

/// `ty` (`src/node.rs:103`), a copy of the identifier.
fn ty(ruby: &Ruby, node: &Node) -> Result<Option<Identifier>, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, capture(|| kdl.ty().cloned().map(Identifier)))
}

/// `span` (`src/node.rs:92`), as the offset and the length miette's
/// `SourceSpan` holds.
fn span(ruby: &Ruby, node: &Node) -> Result<(usize, usize), Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        capture(|| {
            let span = kdl.span();
            (span.offset(), span.len())
        }),
    )
}

/// `children` (`src/node.rs:221`): the document at the node's own path.
fn children(ruby: &Ruby, node: &Node) -> Result<Option<Document>, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    let found = raised(ruby, capture(|| kdl.children().is_some()))?;
    Ok(found.then(|| Document::holding(spot)))
}

/// `format` (`src/node.rs:250`), as its eight fields in the order the crate
/// declares them.
fn format(ruby: &Ruby, node: &Node) -> Result<Option<Vec<String>>, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        capture(|| {
            kdl.format().map(|format| {
                vec![
                    format.leading.clone(),
                    format.before_ty_name.clone(),
                    format.after_ty_name.clone(),
                    format.after_ty.clone(),
                    format.before_children.clone(),
                    format.before_terminator.clone(),
                    format.terminator.clone(),
                    format.trailing.clone(),
                ]
            })
        }),
    )
}

/// The `KdlNodeFormat` with these eight fields, in the order the crate
/// declares them, or `ArgumentError` for another number of them.
fn format_of(ruby: &Ruby, fields: Vec<String>) -> Result<KdlNodeFormat, Error> {
    let [leading, before_ty_name, after_ty_name, after_ty, before_children, before_terminator, terminator, trailing] =
        <[String; 8]>::try_from(fields).map_err(|fields| {
            Error::new(
                ruby.exception_arg_error(),
                format!("a node's format has 8 fields, not {}", fields.len()),
            )
        })?;
    Ok(KdlNodeFormat {
        leading,
        before_ty_name,
        after_ty_name,
        after_ty,
        before_children,
        before_terminator,
        terminator,
        trailing,
    })
}

/// `KdlNodeFormat`'s derived `Debug` (`src/node.rs:882`), of the format
/// with these eight fields.
fn format_debug(ruby: &Ruby, fields: Vec<String>) -> Result<String, Error> {
    let format = format_of(ruby, fields)?;
    raised(ruby, capture(|| format!("{format:?}")))
}

/// `len` (`src/node.rs:563`): the number of entries.
fn len(ruby: &Ruby, node: &Node) -> Result<usize, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, capture(|| kdl.len()))
}

/// `is_empty` (`src/node.rs:568`): whether the node has no entries.
fn is_empty(ruby: &Ruby, node: &Node) -> Result<bool, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, capture(|| kdl.is_empty()))
}

/// `KdlNode`'s `Display` (`src/node.rs:820-824`), without the GVL, on a
/// large stack when the tree is deep, refused where kdl would panic
/// (`print.rs`).
fn to_s(ruby: &Ruby, node: &Node) -> Result<String, Error> {
    let spot = node.spot(ruby)?;
    let depth = spot.depth();
    let outcome = gvl::released(ruby, move || {
        stack::over(depth, || {
            spot.node()
                .map(|node| print::node(depth, node, ToString::to_string))
        })
    })?;
    raised(ruby, outcome.and_then(|outcome| outcome))?
        .ok_or_else(|| lost(ruby))?
        .map_err(|Refused| print::refusal(ruby))
}

/// `KdlNode`'s `Debug` (`src/node.rs:20`), on a large stack when the tree
/// is deep.
fn debug(ruby: &Ruby, node: &Node) -> Result<String, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, stack::over(spot.depth(), || format!("{kdl:?}")))
}

/// `KdlNode`'s `PartialEq` (`src/node.rs:32-41`), which leaves the span
/// out, on a large stack when either tree is deep.
fn eq(ruby: &Ruby, left: &Node, right: &Node) -> Result<bool, Error> {
    let (left, right) = (left.spot(ruby)?, right.spot(ruby)?);
    let depth = left.depth().max(right.depth());
    let (left, right) = (at(ruby, &left)?, at(ruby, &right)?);
    raised(ruby, stack::over(depth, || left == right))
}

/// `KdlNode`'s `Hash` (`src/node.rs:43-52`), which leaves the span out,
/// through std's default hasher, on a large stack when the tree is deep.
fn hash(ruby: &Ruby, node: &Node) -> Result<i64, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, stack::over(spot.depth(), || digest(kdl)))
}

/// `KdlNode::iter`'s `EntryIter` (`src/node.rs:482-491`, `:529`), advanced
/// past `position` entries: its derived `Debug` text.
fn entry_iter_debug(ruby: &Ruby, node: &Node, position: usize) -> Result<String, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        crate::capture(|| {
            let mut iter = kdl.iter();
            if let Some(skipped) = position.checked_sub(1) {
                iter.nth(skipped);
            }
            format!("{iter:?}")
        }),
    )
}

/// `KdlNode::iter_children`'s `ChildrenIter` (`src/node.rs:504-513`,
/// `:540`), advanced past `position` nodes: its derived `Debug` text, which
/// holds each child's, on a large stack when the tree is deep.
fn children_iter_debug(ruby: &Ruby, node: &Node, position: usize) -> Result<String, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        stack::over(spot.depth(), || {
            let mut iter = kdl.iter_children();
            if let Some(skipped) = position.checked_sub(1) {
                iter.nth(skipped);
            }
            format!("{iter:?}")
        }),
    )
}

/// The derived `Debug` text of `KdlNode::iter_mut`'s `EntryIterMut`
/// (`src/node.rs:493-502`, `:533-536`) over `kdl`'s entries, advanced past
/// `taken`. The crate's iterator borrows a node mutably, so it runs over a
/// node of its own that holds a copy of the entries, which are all the text
/// shows.
fn entry_iter_mut_text(kdl: &KdlNode, taken: usize) -> String {
    let mut holder = KdlNode::new(kdl.name().clone());
    *holder.entries_mut() = kdl.entries().to_vec();
    let mut iter = holder.iter_mut();
    if let Some(skipped) = taken.checked_sub(1) {
        iter.nth(skipped);
    }
    format!("{iter:?}")
}

/// The derived `Debug` text of `KdlNode::iter_children_mut`'s
/// `ChildrenIterMut` (`src/node.rs:515-524`, `:544-548`) over `kdl`'s
/// children, advanced past `taken`, over a node of its own that holds a
/// copy of the children, as `entry_iter_mut_text` does for the entries.
fn children_iter_mut_text(kdl: &KdlNode, taken: usize) -> String {
    let mut holder = KdlNode::new(kdl.name().clone());
    *holder.children_mut() = kdl.children().cloned();
    let mut iter = holder.iter_children_mut();
    if let Some(skipped) = taken.checked_sub(1) {
        iter.nth(skipped);
    }
    format!("{iter:?}")
}

/// `EntryIterMut`'s `Debug` text where Ruby's iterator stands, past the
/// `taken` entries it has lent.
fn entry_iter_mut_debug(ruby: &Ruby, node: &Node, taken: usize) -> Result<String, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(ruby, crate::capture(|| entry_iter_mut_text(kdl, taken)))
}

/// `ChildrenIterMut`'s `Debug` text where Ruby's iterator stands, past the
/// `taken` children it has lent. The copy, its text, and its drop recurse
/// over the children's levels, so they run on a large stack when the tree
/// is deep.
fn children_iter_mut_debug(ruby: &Ruby, node: &Node, taken: usize) -> Result<String, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    raised(
        ruby,
        stack::over(spot.depth(), || children_iter_mut_text(kdl, taken)),
    )
}

/// Runs `change` on the node `node` holds, which it makes its own first
/// (`place.rs`), refusing a frozen one as Ruby's `rb_check_frozen` does.
fn changed<R: Send>(
    ruby: &Ruby,
    node: Obj<Node>,
    reach: Reach,
    change: impl FnOnce(&mut KdlNode) -> R + Send,
) -> Result<R, Error> {
    node.check_frozen()?;
    node.0.change_node(ruby, reach, Loan::Refused, change)
}

/// `set_name` (`src/node.rs:82`), with a copy of the identifier, as Rust's
/// move leaves nothing aliased.
fn set_name(ruby: &Ruby, node: Obj<Node>, name: &Identifier) -> Result<(), Error> {
    let name = name.0.clone();
    changed(ruby, node, Reach::Flat, |kdl| kdl.set_name(name))
}

/// `set_span` (`src/node.rs:98`), with the `impl Into<SourceSpan>` argument
/// as miette converts it (`span.rs`).
fn set_span(
    ruby: &Ruby,
    node: Obj<Node>,
    first: usize,
    second: usize,
    shape: usize,
) -> Result<(), Error> {
    let span = Span::of(ruby, first, second, shape)?;
    changed(ruby, node, Reach::Flat, |kdl| set_span!(kdl, span))
}

/// `set_ty` (`src/node.rs:113`), with a copy of the identifier.
fn set_ty(ruby: &Ruby, node: Obj<Node>, ty: &Identifier) -> Result<(), Error> {
    let ty = ty.0.clone();
    changed(ruby, node, Reach::Flat, |kdl| kdl.set_ty(ty))
}

/// `clear_format` (`src/node.rs:134`).
fn clear_format(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Flat, KdlNode::clear_format)
}

/// `clear_format_recursive` (`src/node.rs:141`), which recurses over the
/// children.
fn clear_format_recursive(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, KdlNode::clear_format_recursive)
}

/// `set_children` (`src/node.rs:231`), with a copy of the document, made on
/// a large stack when its tree is deep. The children it replaces drop as
/// the crate drops them, recursively, so the change reaches deep.
fn set_children(ruby: &Ruby, node: Obj<Node>, children: &Document) -> Result<(), Error> {
    let copy = document_copy(ruby, children)?;
    changed(ruby, node, Reach::Deep, |kdl| {
        if let Some(copy) = copy.into_document() {
            kdl.set_children(copy);
        }
    })
}

/// `clear_children` (`src/node.rs:236`), which drops the children as the
/// crate drops them, recursively.
fn clear_children(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, KdlNode::clear_children)
}

/// `set_format` (`src/node.rs:260`), of a format with these eight fields.
fn set_format(ruby: &Ruby, node: Obj<Node>, fields: Vec<String>) -> Result<(), Error> {
    let format = format_of(ruby, fields)?;
    changed(ruby, node, Reach::Flat, |kdl| kdl.set_format(format))
}

/// `autoformat` (`src/node.rs:264`), which recurses over the children.
fn autoformat(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, KdlNode::autoformat)
}

/// `autoformat_no_comments` (`src/node.rs:269`), which recurses over the
/// children.
fn autoformat_no_comments(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, KdlNode::autoformat_no_comments)
}

/// `autoformat_config` (`src/node.rs:277`), which recurses over the
/// children. An `indent_level` that kdl cannot add one to is refused first,
/// with kdl's own text, as `RangeError` (`format_config.rs`).
fn autoformat_config(ruby: &Ruby, node: Obj<Node>, config: &Config) -> Result<(), Error> {
    let fields = config.0.clone();
    changed(ruby, node, Reach::Deep, move |kdl| fields.format_node(kdl))?
        .map_err(|refused| Error::new(ruby.exception_range_error(), refused))
}

/// `ensure_v2` (`src/node.rs:358`), which recurses over the children.
fn ensure_v2(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, KdlNode::ensure_v2)
}

/// `ensure_v1` (`src/node.rs:373`), which recurses over the children.
#[cfg(feature = "v1")]
fn ensure_v1(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, KdlNode::ensure_v1)
}

/// `clear` (`src/node.rs:573`), which empties the entries.
fn clear(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Flat, KdlNode::clear)
}

/// Ends the loan of `node`'s place to a block and runs `change`, which
/// stores what the block had through the crate's `&mut` accessor, under
/// one lock (`borrow.rs`).
fn returned<R: Send>(
    ruby: &Ruby,
    node: Obj<Node>,
    reach: Reach,
    change: impl FnOnce(&mut KdlNode) -> R + Send,
) -> Result<R, Error> {
    node.check_frozen()?;
    node.0.change_node(ruby, reach, Loan::Ends, change)
}

/// Runs `change`, which stores what one call of an iterator's block had,
/// keeping the loan of `node`'s place for the next call (`Loan::Kept`).
fn kept<R: Send>(
    ruby: &Ruby,
    node: Obj<Node>,
    reach: Reach,
    change: impl FnOnce(&mut KdlNode) -> R + Send,
) -> Result<R, Error> {
    node.check_frozen()?;
    node.0.change_node(ruby, reach, Loan::Kept, change)
}

/// A copy of the entry a native `Entry` holds.
fn entry_copy(ruby: &Ruby, entry: &Entry) -> Result<KdlEntry, Error> {
    let spot = entry.held().spot(ruby)?;
    let found = raised(ruby, crate::capture(|| spot.entry().cloned()))?;
    found.ok_or_else(|| lost(ruby))
}

/// A copy of the node a native `Node` holds, made on a large stack when
/// its tree is deep, since `Clone` recurses. The copy stays in a `Tree`
/// until the change that stores it takes it out, so a copy the change
/// never stores, as when it is refused, drops without recursion on the
/// calling thread.
pub fn node_copy(ruby: &Ruby, node: &Node) -> Result<Tree, Error> {
    let spot = node.spot(ruby)?;
    let found = raised(
        ruby,
        stack::over(spot.depth(), || {
            spot.node().cloned().map(|copy| Tree::new(Root::Node(copy)))
        }),
    )?;
    found.ok_or_else(|| lost(ruby))
}

/// A node in a tree of its own, holding `node`: what a block borrows, so
/// the document's tree is not shared while the block runs.
pub fn owned(node: KdlNode) -> Node {
    Node::holding(Spot::top(Tree::new(Root::Node(node))))
}

/// `KdlNode::new` (`src/node.rs:56`), named `name`, in a tree of its own.
fn new(ruby: &Ruby, name: &Identifier) -> Result<Node, Error> {
    raised(ruby, capture(|| owned(KdlNode::new(name.0.clone()))))
}

/// A copy of the document a native `Document` holds, made on a large stack
/// when its tree is deep, since `Clone` recurses, and held in a `Tree`
/// until it is stored, as `node_copy` holds one.
fn document_copy(ruby: &Ruby, document: &Document) -> Result<Tree, Error> {
    let spot = document.spot(ruby)?;
    let found = raised(
        ruby,
        stack::over(spot.depth(), || {
            spot.document()
                .cloned()
                .map(|copy| Tree::new(Root::Document(copy)))
        }),
    )?;
    found.ok_or_else(|| lost(ruby))
}

/// Stores the copy `name_mut`'s block had (`src/node.rs:77`).
fn return_name(ruby: &Ruby, node: Obj<Node>, name: &Identifier) -> Result<(), Error> {
    let name = name.0.clone();
    returned(ruby, node, Reach::Flat, |kdl| *kdl.name_mut() = name)
}

/// Stores the value `ty_mut`'s block answered (`src/node.rs:108`): an
/// identifier, or `None` for `nil`.
fn return_ty(ruby: &Ruby, node: Obj<Node>, ty: Option<&Identifier>) -> Result<(), Error> {
    let ty = ty.map(|ty| ty.0.clone());
    returned(ruby, node, Reach::Flat, |kdl| *kdl.ty_mut() = ty)
}

/// Stores the entries `entries_mut`'s block had (`src/node.rs:124`), a copy
/// of each.
fn return_entries(ruby: &Ruby, node: Obj<Node>, entries: RArray) -> Result<(), Error> {
    let entries = entries
        .into_iter()
        .map(|entry| entry_copy(ruby, &*Obj::<Entry>::try_convert(entry)?))
        .collect::<Result<Vec<_>, _>>()?;
    returned(ruby, node, Reach::Flat, |kdl| *kdl.entries_mut() = entries)
}

/// Stores the copy `entry_mut`'s block had in the entry the crate's
/// `entry_mut` finds for `key` (`src/node.rs:188`), which is the one it
/// found when the block began, since the loan refuses every other change.
fn return_entry(
    ruby: &Ruby,
    node: Obj<Node>,
    key: (usize, Value),
    entry: &Entry,
) -> Result<(), Error> {
    let key = key_of(key)?;
    let entry = entry_copy(ruby, entry)?;
    returned(ruby, node, Reach::Flat, |kdl| {
        if let Some(place) = kdl.entry_mut(key) {
            *place = entry;
        }
    })
}

/// Stores the copy one call of `iter_mut`'s block had in the entry at
/// `index` (`src/node.rs:534`), the one lent to that call, since the loan,
/// which lasts the whole iteration, refuses every other change.
fn return_entry_at(ruby: &Ruby, node: Obj<Node>, index: usize, entry: &Entry) -> Result<(), Error> {
    let entry = entry_copy(ruby, entry)?;
    kept(ruby, node, Reach::Flat, |kdl| {
        if let Some(place) = kdl.entries_mut().get_mut(index) {
            *place = entry;
        }
    })
}

/// The child `iter_children_mut` lends at `index` (`src/node.rs:546`), the
/// `index`th the crate's `ChildrenIterMut` yields (`:517-524`), as a copy
/// in a tree of its own, or `None` past the last.
fn child_owned_at(ruby: &Ruby, node: &Node, index: usize) -> Result<Option<Node>, Error> {
    let spot = node.spot(ruby)?;
    let kdl = at(ruby, &spot)?;
    let found = raised(
        ruby,
        stack::over(spot.depth(), || {
            kdl.children()
                .and_then(|children| children.nodes().get(index))
                .cloned()
        }),
    )?;
    Ok(found.map(owned))
}

/// Stores the copy one call of `iter_children_mut`'s block had in the
/// child at `index` (`src/node.rs:546`), keeping the loan, as
/// `return_entry_at` does. The child it replaces drops recursively, so the
/// change reaches deep.
fn return_child_at(ruby: &Ruby, node: Obj<Node>, index: usize, child: &Node) -> Result<(), Error> {
    let child = node_copy(ruby, child)?;
    kept(ruby, node, Reach::Deep, |kdl| {
        if let Some(place) = kdl
            .children_mut()
            .as_mut()
            .and_then(|children| children.nodes_mut().get_mut(index))
        {
            if let Some(child) = child.into_node() {
                *place = child;
            }
        }
    })
}

/// Stores the value `get_mut`'s block answered in the value the crate's
/// `get_mut` finds for `key` (`src/node.rs:558`).
fn return_value(
    ruby: &Ruby,
    node: Obj<Node>,
    key: (usize, Value),
    value: (usize, Value),
) -> Result<(), Error> {
    let key = key_of(key)?;
    let value = value::value_of(value)?;
    returned(ruby, node, Reach::Flat, |kdl| {
        if let Some(place) = kdl.get_mut(key) {
            *place = value;
        }
    })
}

/// Stores the value `children_mut`'s block answered (`src/node.rs:226`): a
/// copy of a document, or `None` for `nil`. The children it replaces drop
/// recursively, so the change reaches deep.
fn return_children(ruby: &Ruby, node: Obj<Node>, children: Option<&Document>) -> Result<(), Error> {
    let children = children
        .map(|children| document_copy(ruby, children))
        .transpose()?;
    returned(ruby, node, Reach::Deep, |kdl| {
        *kdl.children_mut() = children.and_then(Tree::into_document);
    })
}

/// `ensure_children` (`src/node.rs:242`), without a block: makes the
/// children a document when the node has none.
fn ensure_children(ruby: &Ruby, node: Obj<Node>) -> Result<(), Error> {
    changed(ruby, node, Reach::Deep, |kdl| {
        kdl.ensure_children();
    })
}

/// `ensure_children` (`src/node.rs:242`) with a block: makes the children a
/// document when the node has none and lends the place to the block of
/// `method` under the same lock, answering a copy of the children in a
/// tree of its own, which the change copies on the large stack as it
/// reaches deep, so the node's tree is not shared while the block runs.
fn lend_ensured_children(ruby: &Ruby, node: Obj<Node>, method: String) -> Result<Document, Error> {
    node.check_frozen()?;
    let copy = node
        .0
        .change_node(ruby, Reach::Deep, Loan::Starts(method), |kdl| {
            kdl.ensure_children().clone()
        })?;
    Ok(Document::holding(Spot::top(Tree::new(Root::Document(
        copy,
    )))))
}

/// Stores the copy `ensure_children`'s block had (`src/node.rs:242`).
fn return_ensured_children(ruby: &Ruby, node: Obj<Node>, children: &Document) -> Result<(), Error> {
    let children = document_copy(ruby, children)?;
    returned(ruby, node, Reach::Deep, |kdl| {
        if let Some(children) = children.into_document() {
            *kdl.ensure_children() = children;
        }
    })
}

/// Stores the format `format_mut`'s block answered (`src/node.rs:255`), of
/// these eight fields.
fn return_format(ruby: &Ruby, node: Obj<Node>, fields: Vec<String>) -> Result<(), Error> {
    let format = format_of(ruby, fields)?;
    returned(ruby, node, Reach::Flat, |kdl| {
        if let Some(place) = kdl.format_mut() {
            *place = format;
        }
    })
}

/// Defines `Native::Node` and the functions on `Native` that read and
/// change one.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby allocates a node only for a copy, which holds no value until the
    // copy gives it one (`place.rs`).
    define_copies!(native.define_class("Node", ruby.class_object())?, Node);
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <Node as magnus::TypedData>::class(ruby);
    native.define_singleton_method("node_new", function!(new, 1))?;
    native.define_singleton_method("node_parse", function!(parse, 1))?;
    native.define_singleton_method("node_from_str", function!(from_str, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("node_parse_v1", function!(parse_v1, 1))?;
    native.define_singleton_method("node_name", function!(name, 1))?;
    native.define_singleton_method("node_ty", function!(ty, 1))?;
    native.define_singleton_method("node_span", function!(span, 1))?;
    native.define_singleton_method("node_children", function!(children, 1))?;
    native.define_singleton_method("node_format", function!(format, 1))?;
    native.define_singleton_method("node_format_debug", function!(format_debug, 1))?;
    native.define_singleton_method("node_len", function!(len, 1))?;
    native.define_singleton_method("node_is_empty", function!(is_empty, 1))?;
    native.define_singleton_method("node_to_s", function!(to_s, 1))?;
    native.define_singleton_method("node_debug", function!(debug, 1))?;
    native.define_singleton_method("node_eq", function!(eq, 2))?;
    native.define_singleton_method("node_hash", function!(hash, 1))?;
    native.define_singleton_method("node_entry_iter_debug", function!(entry_iter_debug, 2))?;
    native.define_singleton_method(
        "node_children_iter_debug",
        function!(children_iter_debug, 2),
    )?;
    native.define_singleton_method(
        "node_entry_iter_mut_debug",
        function!(entry_iter_mut_debug, 2),
    )?;
    native.define_singleton_method(
        "node_children_iter_mut_debug",
        function!(children_iter_mut_debug, 2),
    )?;
    native.define_singleton_method("node_set_name", function!(set_name, 2))?;
    native.define_singleton_method("node_set_span", function!(set_span, 4))?;
    native.define_singleton_method("node_set_ty", function!(set_ty, 2))?;
    native.define_singleton_method("node_clear_format", function!(clear_format, 1))?;
    native.define_singleton_method(
        "node_clear_format_recursive",
        function!(clear_format_recursive, 1),
    )?;
    native.define_singleton_method("node_set_children", function!(set_children, 2))?;
    native.define_singleton_method("node_clear_children", function!(clear_children, 1))?;
    native.define_singleton_method("node_set_format", function!(set_format, 2))?;
    native.define_singleton_method("node_autoformat", function!(autoformat, 1))?;
    native.define_singleton_method("node_autoformat_config", function!(autoformat_config, 2))?;
    native.define_singleton_method(
        "node_autoformat_no_comments",
        function!(autoformat_no_comments, 1),
    )?;
    native.define_singleton_method("node_ensure_v2", function!(ensure_v2, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("node_ensure_v1", function!(ensure_v1, 1))?;
    native.define_singleton_method("node_clear", function!(clear, 1))?;
    native.define_singleton_method("node_return_name", function!(return_name, 2))?;
    native.define_singleton_method("node_return_ty", function!(return_ty, 2))?;
    native.define_singleton_method("node_return_entries", function!(return_entries, 2))?;
    native.define_singleton_method("node_return_entry", function!(return_entry, 3))?;
    native.define_singleton_method("node_return_value", function!(return_value, 3))?;
    native.define_singleton_method("node_return_entry_at", function!(return_entry_at, 3))?;
    native.define_singleton_method("node_child_owned_at", function!(child_owned_at, 2))?;
    native.define_singleton_method("node_return_child_at", function!(return_child_at, 3))?;
    native.define_singleton_method("node_return_children", function!(return_children, 2))?;
    native.define_singleton_method("node_ensure_children", function!(ensure_children, 1))?;
    native.define_singleton_method(
        "node_lend_ensured_children",
        function!(lend_ensured_children, 2),
    )?;
    native.define_singleton_method(
        "node_return_ensured_children",
        function!(return_ensured_children, 2),
    )?;
    native.define_singleton_method("node_return_format", function!(return_format, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use kdl::KdlNode;

    use super::{from_str_text, parse_text};

    /// `parse_v1` reads KDL version 1 (`src/node.rs:351-356`).
    #[cfg(feature = "v1")]
    #[test]
    fn parse_v1_reads_kdl_1() {
        let node = super::parse_v1_text("a true key=null { b; }").unwrap();
        assert_eq!(node.get(0), Some(&true.into()));
        #[cfg(not(feature = "v1-fallback"))]
        assert!(parse_text("a true").is_err());
    }

    /// Without `v1-fallback`, `KdlNode::parse` and its `FromStr` both read
    /// KDL version 2 with the same parser (`src/node.rs:338-348`, `:812-818`).
    #[cfg(not(feature = "v1-fallback"))]
    #[test]
    fn parse_and_from_str_read_alike() {
        assert_eq!(parse_text("a 1 {\n b\n}"), from_str_text("a 1 {\n b\n}"));
        assert!(parse_text("a 1.").is_err());
        assert!(from_str_text("a 1.").is_err());
        assert!(parse_text("a true").is_err());
        assert_eq!(parse_text("a true"), from_str_text("a true"));
    }

    /// With `v1-fallback`, `KdlNode::parse` tries KDL 2 and then KDL 1
    /// (`src/node.rs:338-348`), while `FromStr` does not fall back
    /// (`:812-818`).
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn parse_falls_back_to_kdl_1_and_from_str_does_not() {
        assert_eq!(parse_text("a #true"), from_str_text("a #true"));
        assert_eq!(parse_text("a true"), super::parse_v1_text("a true"));
        assert!(parse_text("a true").is_ok());
        assert!(from_str_text("a true").is_err());
    }

    /// A node that is neither KDL 2 nor KDL 1 raises KDL 2's errors, even
    /// where the text looks like KDL 1 (`src/node.rs:345-346`), the same
    /// that `FromStr` raises.
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn a_node_that_is_neither_raises_the_error_of_kdl_2() {
        for text in ["a true 1.", "a 1."] {
            assert!(parse_text(text).is_err());
            assert_eq!(parse_text(text), from_str_text(text));
            assert_ne!(parse_text(text), super::parse_v1_text(text));
        }
    }

    /// The iterators' `Debug` texts name the slice iterator they wrap, over
    /// the items left, and a node without children wraps `None`.
    #[test]
    fn an_iterator_debugs_as_what_it_has_left() {
        let node: KdlNode = "a 1 2 { b; c; }".parse().unwrap();
        let mut entries = node.iter();
        entries.next();
        let left = format!("{entries:?}");
        assert!(left.starts_with("EntryIter(Iter([KdlEntry {"), "{left}");
        assert_eq!(left.matches("KdlEntry {").count(), 1);
        let mut children = node.iter_children();
        children.nth(1);
        assert_eq!(format!("{children:?}"), "ChildrenIter(Some(Iter([])))");
        let lone: KdlNode = "a".parse().unwrap();
        assert_eq!(format!("{:?}", lone.iter_children()), "ChildrenIter(None)");
    }

    /// The mutable iterators' texts, which Ruby's `debug` answers, are what
    /// the crate's own iterators over the node print, advanced as far, and
    /// name the mutable slice iterator they wrap.
    #[test]
    fn a_mutable_iterator_debugs_as_the_crates_does() {
        for text in ["a 1 key=2 { b 1; c; }", "a {}", "a"] {
            let node: KdlNode = text.parse().unwrap();
            for taken in 0_usize..=3 {
                let mut real = node.clone();
                let mut entries = real.iter_mut();
                if let Some(skipped) = taken.checked_sub(1) {
                    entries.nth(skipped);
                }
                assert_eq!(
                    super::entry_iter_mut_text(&node, taken),
                    format!("{entries:?}")
                );
                let mut real = node.clone();
                let mut children = real.iter_children_mut();
                if let Some(skipped) = taken.checked_sub(1) {
                    children.nth(skipped);
                }
                assert_eq!(
                    super::children_iter_mut_text(&node, taken),
                    format!("{children:?}")
                );
            }
        }
        let node: KdlNode = "a 1 2 { b; c; }".parse().unwrap();
        let left = super::entry_iter_mut_text(&node, 1);
        assert!(
            left.starts_with("EntryIterMut(IterMut([KdlEntry {"),
            "{left}"
        );
        assert_eq!(left.matches("KdlEntry {").count(), 1);
        assert_eq!(
            super::entry_iter_mut_text(&node, 2),
            "EntryIterMut(IterMut([]))"
        );
        assert_eq!(
            super::children_iter_mut_text(&node, 2),
            "ChildrenIterMut(Some(IterMut([])))"
        );
        let lone: KdlNode = "a".parse().unwrap();
        assert_eq!(
            super::children_iter_mut_text(&lone, 0),
            "ChildrenIterMut(None)"
        );
    }

    /// The crate's insert-node example (`examples/insert-node.rs`), with the
    /// node parsed rather than made by `KdlNode::new`, which this slice does
    /// not bind: what it prints, which the Ruby test of the same steps
    /// through the gem's blocks compares with.
    #[test]
    fn the_insert_node_example_prints_this() {
        let input = "\nwords {\n    apple  // one a day keeps the doctor away\n    orange\n}\n    ";
        let mut document: kdl::KdlDocument = input.parse().unwrap();
        let words = document.get_mut("words").unwrap();
        let nodes = words.children_mut().as_mut().unwrap().nodes_mut();
        nodes.push("banana".parse().unwrap());
        nodes.sort_by(|x, y| x.name().value().cmp(y.name().value()));
        words.autoformat();
        assert_eq!(
            document.to_string(),
            "words {\n    apple\n    banana\n    orange\n}\n    "
        );
    }
}
