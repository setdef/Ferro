// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! Places in a `Tree`: where a document, a node, or an entry that a reader
//! answered sits in the tree it came from
//! (`doc/contributors/design/gems/kdl.md`, "Readers").
//!
//! Nothing changes a tree once it is made, so a reader answers its value's
//! place in the tree, a shared `Arc` and a path, instead of a clone. A path
//! is the index of a node in each document on the way down, and the
//! children of the node a path leads to are the document at that path:
//!
//! - In a tree that holds a document, the document at `[]` is that
//!   document, and the node at `[i, j]` is node `j` of the children of node
//!   `i`.
//! - In a tree that holds a node, the node at `[]` is that node, and the
//!   document at `[]` is its children.

use std::sync::Arc;

use kdl::{KdlDocument, KdlEntry, KdlNode};
use magnus::{Error, Ruby};

use crate::base_error;
use crate::stack::{Root, Tree};

/// A tree, and a path of node indices into it.
#[derive(Clone)]
pub struct Spot {
    tree: Arc<Tree>,
    path: Box<[usize]>,
}

impl Spot {
    /// The top of `tree`: its document, or its node or entry.
    pub fn top(tree: Tree) -> Self {
        Self {
            tree: Arc::new(tree),
            path: Box::default(),
        }
    }

    /// The spot of node `index` of the document at this spot.
    pub fn child(&self, index: usize) -> Self {
        let mut path = self.path.to_vec();
        path.push(index);
        Self {
            tree: Arc::clone(&self.tree),
            path: path.into_boxed_slice(),
        }
    }

    /// The levels the whole tree nests, which bounds how deeply a call over
    /// any part of it recurses.
    pub fn depth(&self) -> usize {
        self.tree.depth()
    }

    /// The document at this spot.
    pub fn document(&self) -> Option<&KdlDocument> {
        document_in(&self.tree, &self.path)
    }

    /// The node at this spot.
    pub fn node(&self) -> Option<&KdlNode> {
        node_in(&self.tree, &self.path)
    }

    /// Entry `index` of the node at this spot, or the entry the tree holds
    /// where `index` is `None`.
    pub fn entry(&self, index: Option<usize>) -> Option<&KdlEntry> {
        entry_in(&self.tree, &self.path, index)
    }
}

/// The document at `path` in `tree`.
pub fn document_in<'a>(tree: &'a Tree, path: &[usize]) -> Option<&'a KdlDocument> {
    let mut document = match tree.root() {
        Root::Document(document) => document,
        Root::Node(node) => node.children()?,
        Root::Entry(_) => return None,
    };
    for &index in path {
        document = document.nodes().get(index)?.children()?;
    }
    Some(document)
}

/// The node at `path` in `tree`.
pub fn node_in<'a>(tree: &'a Tree, path: &[usize]) -> Option<&'a KdlNode> {
    match path.split_last() {
        Some((&last, rest)) => document_in(tree, rest)?.nodes().get(last),
        None => match tree.root() {
            Root::Node(node) => Some(node),
            Root::Document(_) | Root::Entry(_) => None,
        },
    }
}

/// The entry `index` of the node at `path` in `tree`, or the entry the
/// tree holds where `index` is `None`.
pub fn entry_in<'a>(tree: &'a Tree, path: &[usize], index: Option<usize>) -> Option<&'a KdlEntry> {
    match index {
        Some(index) => node_in(tree, path)?.entries().get(index),
        None => match tree.root() {
            Root::Entry(entry) => Some(entry),
            Root::Document(_) | Root::Node(_) => None,
        },
    }
}

/// The error for a place its tree does not have. The gem makes every path
/// from a tree that does not change, so no call raises it.
pub fn lost(ruby: &Ruby) -> Error {
    match base_error(ruby) {
        Ok(class) => Error::new(class, "ferro-kdl found no value at a place in its tree"),
        Err(error) => error,
    }
}

#[cfg(test)]
mod tests {
    use super::{document_in, entry_in, node_in};
    use crate::stack::{Root, Tree};
    use kdl::{KdlDocument, KdlNode};

    fn names(document: Option<&KdlDocument>) -> Vec<String> {
        document.map_or_else(Vec::new, |document| {
            document
                .nodes()
                .iter()
                .map(|node| node.name().value().to_owned())
                .collect()
        })
    }

    #[test]
    fn a_path_leads_through_the_children_of_each_node() {
        let document: KdlDocument = "a { b; c { d 1 2 } }\ne".parse().unwrap();
        let tree = Tree::new(Root::Document(document));
        assert_eq!(names(document_in(&tree, &[])), ["a", "e"]);
        assert_eq!(names(document_in(&tree, &[0])), ["b", "c"]);
        assert_eq!(names(document_in(&tree, &[0, 1])), ["d"]);
        assert_eq!(node_in(&tree, &[0, 1, 0]).unwrap().name().value(), "d");
        assert_eq!(
            entry_in(&tree, &[0, 1, 0], Some(1)).unwrap().to_string(),
            " 2"
        );
        assert!(document_in(&tree, &[1]).is_none());
        assert!(node_in(&tree, &[]).is_none());
        assert!(node_in(&tree, &[2]).is_none());
        assert!(entry_in(&tree, &[0, 1, 0], Some(2)).is_none());
        assert!(entry_in(&tree, &[0], None).is_none());
    }

    #[test]
    fn a_tree_that_holds_a_node_starts_at_the_node() {
        let node: KdlNode = "a { b { c } }".parse().unwrap();
        let tree = Tree::new(Root::Node(node));
        assert_eq!(node_in(&tree, &[]).unwrap().name().value(), "a");
        assert_eq!(names(document_in(&tree, &[])), ["b"]);
        assert_eq!(node_in(&tree, &[0, 0]).unwrap().name().value(), "c");
    }

    #[test]
    fn a_tree_that_holds_an_entry_holds_nothing_else() {
        let tree = Tree::new(Root::Entry("x=1".parse().unwrap()));
        assert_eq!(entry_in(&tree, &[], None).unwrap().to_string(), "x=1");
        assert!(document_in(&tree, &[]).is_none());
        assert!(node_in(&tree, &[]).is_none());
    }
}
