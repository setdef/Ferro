// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! Refuses the prints on which kdl 6.7.1 panics
//! (`gems/kdl/docs/contributors/design.md`, "Printing too deeply").
//!
//! `Display` for `KdlNode` writes a node that has no format data after four
//! columns for each level it nests, and writes a closing brace the same way
//! when the node's children have no format data (`src/node.rs:835` and
//! `:864`, called with the indent `src/document.rs:545` and `src/node.rs:862`
//! pass down). It writes the columns as `{:indent$}`, and Rust's format
//! width is 16 bits, so an indent past 65,535 panics in `core::fmt`. That is
//! a node 16,384 levels below the one printed, which is the 16,385th level.
//! A node with format data writes the text it kept, whatever its level.
//!
//! Every call that prints a document or a node runs the check first, and a
//! tree that nests no deeper than the indent fits skips it. The check
//! counts levels from the document or node being printed, as `Display`
//! does, not from the top of the tree it lies in. It walks the levels
//! without recursion, so it runs on any thread.

use kdl::{KdlDocument, KdlNode};
use magnus::{Error, Ruby};

/// The text of the panic, which `core::fmt` writes for a width past 16 bits.
pub const OUT_OF_RANGE: &str = "Formatting argument out of range";

/// The columns `Display` indents each level by (`src/node.rs:862`).
const COLUMNS: usize = 4;

/// The widest a `{:indent$}` can be: Rust's format width is 16 bits.
const WIDEST: usize = u16::MAX as usize;

/// The first level, counted from 0 at the node printed, whose indent no
/// longer fits.
const FIRST_LEVEL: usize = WIDEST / COLUMNS + 1;

/// The most levels a tree can nest and have every indent fit: those from
/// level 0 to the one before `FIRST_LEVEL`.
const LEVELS_THAT_FIT: usize = FIRST_LEVEL;

/// A print that kdl would panic on.
#[derive(Debug, PartialEq, Eq)]
pub struct Refused;

/// The `RangeError` that refuses a print, with the panic's text
/// (`docs/contributors/design/translation.md`, "The error rule").
pub fn refusal(ruby: &Ruby) -> Error {
    Error::new(ruby.exception_range_error(), OUT_OF_RANGE)
}

/// Prints `document` with `print`, or refuses when kdl would panic on it.
/// `levels` is how many levels the tree holding `document` nests, which
/// bounds how many `document` does.
pub fn document<T>(
    levels: usize,
    document: &KdlDocument,
    print: impl FnOnce(&KdlDocument) -> T,
) -> Result<T, Refused> {
    if levels > LEVELS_THAT_FIT && overflows(document.nodes()) {
        Err(Refused)
    } else {
        Ok(print(document))
    }
}

/// Prints `node` with `print`, or refuses when kdl would panic on it.
pub fn node<T>(
    levels: usize,
    node: &KdlNode,
    print: impl FnOnce(&KdlNode) -> T,
) -> Result<T, Refused> {
    if levels > LEVELS_THAT_FIT && overflows(std::slice::from_ref(node)) {
        Err(Refused)
    } else {
        Ok(print(node))
    }
}

/// Whether kdl writes a width past 16 bits when it prints `nodes`, the
/// nodes of one document at level 0.
fn overflows(nodes: &[KdlNode]) -> bool {
    let mut pending = vec![(nodes, 0)];
    while let Some((nodes, level)) = pending.pop() {
        for node in nodes {
            let children = node.children();
            if level >= FIRST_LEVEL
                && (node.format().is_none() || children.is_some_and(|c| c.format().is_none()))
            {
                return true;
            }
            pending.extend(children.map(|children| (children.nodes(), level + 1)));
        }
    }
    false
}

#[cfg(test)]
mod tests {
    use kdl::{KdlDocument, KdlDocumentFormat, KdlNode, KdlNodeFormat};

    use super::{document, node, Refused, FIRST_LEVEL, OUT_OF_RANGE};
    use crate::stack::deep;

    /// Where in the tower kdl finds no format data.
    #[derive(Clone, Copy)]
    enum Bare {
        /// The deepest node.
        Node,
        /// The deepest node's children, which the tower gives it.
        Children,
        /// Nothing: every node and document keeps its format.
        Nothing,
    }

    /// A document `levels` deep, one node a level, built without recursion.
    /// Each node and document has format data but what `bare` names, so
    /// that printing it writes only the one indent that decides the
    /// outcome, rather than 4 * levels columns for every level above it.
    fn tower(levels: usize, bare: Bare) -> KdlDocument {
        let mut document = KdlDocument::new();
        if !matches!(bare, Bare::Children) {
            document.set_format(KdlDocumentFormat::default());
        }
        for level in (0..levels).rev() {
            let mut parent = KdlNode::new("a");
            if level + 1 < levels || matches!(bare, Bare::Children) {
                parent.set_children(document);
            }
            if level + 1 == levels && matches!(bare, Bare::Node) {
                parent.clear_format();
            } else {
                parent.set_format(KdlNodeFormat::default());
            }
            document = KdlDocument::new();
            document.set_format(KdlDocumentFormat::default());
            document.nodes_mut().push(parent);
        }
        document
    }

    /// What kdl does printing `document`: its text's length, or its panic.
    fn printed(document: &KdlDocument) -> Result<usize, String> {
        crate::capture(|| document.to_string().len()).map_err(|panic| panic.0)
    }

    /// Runs `test` on the large stack, where a tower drops and prints.
    fn on_stack(test: impl FnOnce() + Send) {
        deep(test).unwrap();
    }

    /// The text kdl panics with is the one the gem raises, for the node
    /// kdl writes first, and for the closing brace it writes last.
    #[test]
    fn kdl_panics_with_the_text_the_gem_raises_one_level_past_the_indent() {
        on_stack(|| {
            for bare in [Bare::Node, Bare::Children] {
                assert_eq!(
                    printed(&tower(FIRST_LEVEL + 1, bare)),
                    Err(OUT_OF_RANGE.to_owned())
                );
            }
        });
    }

    /// One level less, kdl prints, so the gem must not refuse it.
    #[test]
    fn kdl_prints_the_level_before_the_indent_passes_16_bits() {
        on_stack(|| {
            for bare in [Bare::Node, Bare::Children] {
                assert!(printed(&tower(FIRST_LEVEL, bare)).is_ok());
            }
            assert!(printed(&tower(FIRST_LEVEL + 1, Bare::Nothing)).is_ok());
        });
    }

    /// The gem refuses where kdl panics and nowhere else, whatever the
    /// shape, for a document and for the node at its top.
    #[test]
    fn the_gem_refuses_a_print_when_kdl_panics_on_it() {
        on_stack(|| {
            for bare in [Bare::Node, Bare::Children, Bare::Nothing] {
                for levels in [1, FIRST_LEVEL, FIRST_LEVEL + 1, FIRST_LEVEL + 3] {
                    let tower = tower(levels, bare);
                    let panics = printed(&tower).is_err();
                    let refused = document(levels, &tower, |_| ()).is_err();
                    assert_eq!(refused, panics, "{levels} levels");
                    let refused = node(levels, &tower.nodes()[0], |_| ()).is_err();
                    assert_eq!(refused, panics, "{levels} levels, a node");
                }
            }
        });
    }

    /// A node prints from its own indent, so one that lies deep in a tree
    /// is refused only when the levels below it pass the width.
    #[test]
    fn the_levels_count_from_the_node_printed() {
        on_stack(|| {
            let tower = tower(FIRST_LEVEL + 1, Bare::Node);
            let below = tower.nodes()[0].children().unwrap();
            let read = &below.nodes()[0];
            assert_eq!(node(FIRST_LEVEL + 1, read, |_| ()), Ok(()));
            assert_eq!(document(FIRST_LEVEL + 1, below, |_| ()), Ok(()));
            assert_eq!(
                node(FIRST_LEVEL + 1, &tower.nodes()[0], |_| ()),
                Err(Refused)
            );
        });
    }

    /// A tree of 16,384 levels or fewer is printed as it is.
    #[test]
    fn a_tree_that_fits_is_printed() {
        let printed = document(FIRST_LEVEL, &KdlDocument::new(), |_| "printed");
        assert_eq!(printed, Ok("printed"));
    }
}
