// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Node`, a `KdlNode` at its place in a tree, and the functions
//! that read one (kdl 6.7.1 `src/node.rs`).
//!
//! A node is one a document's reader answered, or one parsed alone, which
//! is the top of a tree of its own (`place.rs`). A parse answers the node,
//! or `[input, diagnostics]` for the `KdlError` kdl returns in `Err`, as
//! `document.rs` does, and runs as a document's parse does: without the GVL,
//! on a large stack.

use kdl::{KdlError, KdlNode, KdlNodeFormat};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

use crate::document::{failure, Document};
use crate::identifier::Identifier;
use crate::place::{lost, Spot};
use crate::stack::{self, Root, Tree};
use crate::{digest, gvl, Panic};

/// A node at its place in a tree. Nothing changes the tree, and kdl's node
/// is `Send` and `Sync`, so a frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Node",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Node(pub Spot);

/// Fails to compile if kdl's node stops being `Send` and `Sync`, which
/// `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlNode>();

impl Node {
    /// kdl's node.
    pub(crate) fn kdl(&self, ruby: &Ruby) -> Result<&KdlNode, Error> {
        self.0.node().ok_or_else(|| lost(ruby))
    }

    /// The levels the tree nests.
    fn depth(&self) -> usize {
        self.0.depth()
    }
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
        Ok(spot) => ruby.obj_wrap(Node(spot)).as_value(),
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

/// `KdlNode`'s `FromStr` (`src/node.rs:812-818`).
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, from_str_text)
}

/// `name` (`src/node.rs:72`), a copy of the identifier.
fn name(ruby: &Ruby, node: &Node) -> Result<Identifier, Error> {
    Ok(Identifier(node.kdl(ruby)?.name().clone()))
}

/// `ty` (`src/node.rs:103`), a copy of the identifier.
fn ty(ruby: &Ruby, node: &Node) -> Result<Option<Identifier>, Error> {
    Ok(node.kdl(ruby)?.ty().cloned().map(Identifier))
}

/// `span` (`src/node.rs:92`), as the offset and the length miette's
/// `SourceSpan` holds.
fn span(ruby: &Ruby, node: &Node) -> Result<(usize, usize), Error> {
    let span = node.kdl(ruby)?.span();
    Ok((span.offset(), span.len()))
}

/// `children` (`src/node.rs:221`): the document at the node's own path.
fn children(ruby: &Ruby, node: &Node) -> Result<Option<Document>, Error> {
    Ok(node.kdl(ruby)?.children().map(|_| Document(node.0.clone())))
}

/// `format` (`src/node.rs:250`), as its eight fields in the order the crate
/// declares them.
fn format(ruby: &Ruby, node: &Node) -> Result<Option<Vec<String>>, Error> {
    Ok(node.kdl(ruby)?.format().map(|format| {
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
    }))
}

/// `KdlNodeFormat`'s derived `Debug` (`src/node.rs:882`), of the format
/// with these eight fields.
fn format_debug(ruby: &Ruby, fields: Vec<String>) -> Result<String, Error> {
    let [leading, before_ty_name, after_ty_name, after_ty, before_children, before_terminator, terminator, trailing] =
        <[String; 8]>::try_from(fields).map_err(|fields| {
            Error::new(
                ruby.exception_arg_error(),
                format!("a node's format has 8 fields, not {}", fields.len()),
            )
        })?;
    let format = KdlNodeFormat {
        leading,
        before_ty_name,
        after_ty_name,
        after_ty,
        before_children,
        before_terminator,
        terminator,
        trailing,
    };
    Ok(format!("{format:?}"))
}

/// `len` (`src/node.rs:563`): the number of entries.
fn len(ruby: &Ruby, node: &Node) -> Result<usize, Error> {
    Ok(node.kdl(ruby)?.len())
}

/// `is_empty` (`src/node.rs:568`): whether the node has no entries.
fn is_empty(ruby: &Ruby, node: &Node) -> Result<bool, Error> {
    Ok(node.kdl(ruby)?.is_empty())
}

/// `KdlNode`'s `Display` (`src/node.rs:820-824`), without the GVL, on a
/// large stack when the tree is deep.
fn to_s(ruby: &Ruby, node: &Node) -> Result<String, Error> {
    let depth = node.depth();
    let spot = node.0.clone();
    let outcome = gvl::released(ruby, move || {
        stack::over(depth, || spot.node().map(ToString::to_string))
    })?;
    raised(ruby, outcome.and_then(|outcome| outcome))?.ok_or_else(|| lost(ruby))
}

/// `KdlNode`'s `Debug` (`src/node.rs:20`), on a large stack when the tree
/// is deep.
fn debug(ruby: &Ruby, node: &Node) -> Result<String, Error> {
    let kdl = node.kdl(ruby)?;
    raised(ruby, stack::over(node.depth(), || format!("{kdl:?}")))
}

/// `KdlNode`'s `PartialEq` (`src/node.rs:32-41`), which leaves the span
/// out, on a large stack when either tree is deep.
fn eq(ruby: &Ruby, left: &Node, right: &Node) -> Result<bool, Error> {
    let depth = left.depth().max(right.depth());
    let (left, right) = (left.kdl(ruby)?, right.kdl(ruby)?);
    raised(ruby, stack::over(depth, || left == right))
}

/// `KdlNode`'s `Hash` (`src/node.rs:43-52`), which leaves the span out,
/// through std's default hasher, on a large stack when the tree is deep.
fn hash(ruby: &Ruby, node: &Node) -> Result<i64, Error> {
    let kdl = node.kdl(ruby)?;
    raised(ruby, stack::over(node.depth(), || digest(kdl)))
}

/// `KdlNode::iter`'s `EntryIter` (`src/node.rs:482-491`, `:529`), advanced
/// past `position` entries: its derived `Debug` text.
fn entry_iter_debug(ruby: &Ruby, node: &Node, position: usize) -> Result<String, Error> {
    let kdl = node.kdl(ruby)?;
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
    let kdl = node.kdl(ruby)?;
    raised(
        ruby,
        stack::over(node.depth(), || {
            let mut iter = kdl.iter_children();
            if let Some(skipped) = position.checked_sub(1) {
                iter.nth(skipped);
            }
            format!("{iter:?}")
        }),
    )
}

/// Defines `Native::Node` and the functions on `Native` that read one.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby never allocates a node: a parse or a reader makes one.
    native
        .define_class("Node", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (doc/contributors/design/gems/kdl.md, "Ractors").
    let _ = <Node as magnus::TypedData>::class(ruby);
    native.define_singleton_method("node_parse", function!(parse, 1))?;
    native.define_singleton_method("node_from_str", function!(from_str, 1))?;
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
    Ok(())
}

#[cfg(test)]
mod tests {
    use kdl::KdlNode;

    use super::{from_str_text, parse_text};

    /// Without `v1-fallback`, `KdlNode::parse` and its `FromStr` both read
    /// KDL version 2 with the same parser (`src/node.rs:338-350`, `:812-818`).
    #[test]
    fn parse_and_from_str_read_alike() {
        assert_eq!(parse_text("a 1 {\n b\n}"), from_str_text("a 1 {\n b\n}"));
        assert!(parse_text("a 1.").is_err());
        assert!(from_str_text("a 1.").is_err());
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
}
