// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Places in a `Tree`, and how a native object holds one
//! (`gems/kdl/docs/contributors/design.md`, "Readers" and "Changes").
//!
//! A reader answers its value's place in the tree it came from, a shared
//! `Arc` and a path, instead of a clone. A path is the index of a node in
//! each document on the way down, and the children of the node a path leads
//! to are the document at that path:
//!
//! - In a tree that holds a document, the document at `[]` is that
//!   document, and the node at `[i, j]` is node `j` of the children of node
//!   `i`.
//! - In a tree that holds a node, the node at `[]` is that node, and the
//!   document at `[]` is its children.
//!
//! An entry's place adds its index among the node's entries, or none for
//! the entry a tree holds.
//!
//! Nothing changes a tree that more than one place holds. A change runs on
//! the value of a tree its object holds alone, at the top: when the tree is
//! shared, or the object's place is inside it, the change first copies the
//! value at the place into a tree of its own (`Held::change`). So what a
//! reader answered keeps the value it read, and a print that runs without
//! the GVL, which holds the tree's `Arc` too, never sees a change.

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use kdl::{KdlDocument, KdlEntry, KdlNode};

use crate::stack::{self, Root, Tree};
use crate::{capture, Panic};

/// A tree, a path of node indices into it, and, for an entry, its index
/// in the node at the path.
#[derive(Clone)]
pub struct Spot {
    pub tree: Arc<Tree>,
    path: Box<[usize]>,
    pub entry: Option<usize>,
}

impl Spot {
    /// The top of `tree`: its document, or its node or entry.
    #[must_use]
    pub fn top(tree: Tree) -> Self {
        Self {
            tree: Arc::new(tree),
            path: Box::default(),
            entry: None,
        }
    }

    /// The spot of node `index` of the document at this spot.
    #[must_use]
    pub fn child(&self, index: usize) -> Self {
        let mut path = self.path.to_vec();
        path.push(index);
        Self {
            tree: Arc::clone(&self.tree),
            path: path.into_boxed_slice(),
            entry: None,
        }
    }

    /// The spot of entry `index` of the node at this spot.
    #[must_use]
    pub fn entry_at(&self, index: usize) -> Self {
        Self {
            tree: Arc::clone(&self.tree),
            path: self.path.clone(),
            entry: Some(index),
        }
    }

    /// The levels the whole tree nests, which bounds how deeply a call over
    /// any part of it recurses.
    #[must_use]
    pub fn depth(&self) -> usize {
        self.tree.depth()
    }

    /// The document at this spot.
    #[must_use]
    pub fn document(&self) -> Option<&KdlDocument> {
        document_in(&self.tree, &self.path)
    }

    /// The node at this spot.
    #[must_use]
    pub fn node(&self) -> Option<&KdlNode> {
        node_in(&self.tree, &self.path)
    }

    /// The entry at this spot: entry `entry` of the node at the path, or
    /// the entry the tree holds.
    #[must_use]
    pub fn entry(&self) -> Option<&KdlEntry> {
        entry_in(&self.tree, &self.path, self.entry)
    }

    /// Whether this spot is the top of its tree.
    fn is_top(&self) -> bool {
        self.path.is_empty() && self.entry.is_none()
    }
}

/// The document at `path` in `tree`.
fn document_in<'a>(tree: &'a Tree, path: &[usize]) -> Option<&'a KdlDocument> {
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
fn node_in<'a>(tree: &'a Tree, path: &[usize]) -> Option<&'a KdlNode> {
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
fn entry_in<'a>(tree: &'a Tree, path: &[usize], index: Option<usize>) -> Option<&'a KdlEntry> {
    match index {
        Some(index) => node_in(tree, path)?.entries().get(index),
        None => match tree.root() {
            Root::Entry(entry) => Some(entry),
            Root::Document(_) | Root::Node(_) => None,
        },
    }
}

/// What a change does to a tree, which decides where it runs and whether
/// the tree counts its levels again afterwards.
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum Reach {
    /// Changes one value and nothing it nests: no recursion, and the levels
    /// stay as they were.
    Flat,
    /// Recurses over the levels, or changes or drops what nests: it runs
    /// on a large stack when the tree is deep (`stack::over`), and the tree
    /// counts its levels again, whether the change finished or panicked.
    Deep,
}

/// Why a change or a read of a held place did not happen.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Fault {
    /// kdl panicked.
    Panic(Panic),
    /// The place's tree has no value there (`lost`).
    Lost,
    /// The object was allocated for a copy that has not given it a value.
    Uninitialized,
    /// The object lends a place to the block of the method this names, so
    /// it refuses every other change until the block ends.
    Lent(String),
}

/// The message of the `RuntimeError` a change raises while its receiver
/// lends a place to the block of `method`, as Ruby's `Hash` raises one for
/// a key added during its iteration.
#[must_use]
pub fn lent_message(method: &str) -> String {
    format!("can't change the receiver of {method} during its block")
}

/// How a change stands to a loan of the object's place to a block
/// (`gems/kdl/docs/contributors/design.md`, "Borrows").
#[derive(Clone, PartialEq, Eq)]
pub enum Loan {
    /// An ordinary change, which a loan refuses.
    Refused,
    /// The change that ends the loan, storing what the block had. The loan
    /// ends only once the change is done, so a store that fails leaves it
    /// to the lender to release, and no other loan can start between the
    /// two.
    Ends,
    /// A change that stores what one call of the block had and keeps the
    /// loan for the next, as the mutable iterators store each item.
    Kept,
    /// A change that starts a loan to the block of the method named, which
    /// a loan already running refuses.
    Starts(String),
}

/// What a native object holds: its place, and the method whose block the
/// place is lent to, if any.
#[derive(Default)]
struct State {
    pub spot: Option<Spot>,
    pub lent: Option<String>,
}

/// The value a native object holds: a place in a tree.
///
/// An object Ruby allocated for a copy holds none until the copy gives it
/// one, and reading it before then raises `TypeError`, as
/// `Time.allocate.year` raises one.
#[derive(Default)]
pub struct Held(Mutex<State>);

impl Held {
    /// Holds `spot`.
    #[must_use]
    pub const fn new(spot: Spot) -> Self {
        Self(Mutex::new(State {
            spot: Some(spot),
            lent: None,
        }))
    }

    /// The lock. Nothing panics while it is held: every call into kdl under
    /// it runs under `catch_unwind`, so a poisoned lock holds a whole value.
    /// Nothing of Ruby's runs under it either, so a Ruby thread never waits
    /// for it while another holds it and waits for the GVL.
    fn lock(&self) -> MutexGuard<'_, State> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The place, or `Fault::Uninitialized`.
    ///
    /// # Errors
    ///
    /// `Fault::Uninitialized` for an object that holds no place yet.
    pub fn place(&self) -> Result<Spot, Fault> {
        self.lock().spot.clone().ok_or(Fault::Uninitialized)
    }

    /// Holds `spot` in place of what it held. A copy that Ruby allocated is
    /// lent to no block.
    pub fn set(&self, spot: Spot) {
        let old = self.lock().spot.replace(spot);
        drop(old);
    }

    /// Lends the place to the block of `method`, so every other change
    /// raises until `release` or a change with `Loan::Ends`. A loan already
    /// running refuses another.
    ///
    /// # Errors
    ///
    /// `Fault::Uninitialized` for an object that holds no place, and
    /// `Fault::Lent` while a loan runs.
    pub fn lend(&self, method: String) -> Result<(), Fault> {
        let mut state = self.lock();
        if state.spot.is_none() {
            return Err(Fault::Uninitialized);
        }
        if let Some(lent) = &state.lent {
            return Err(Fault::Lent(lent.clone()));
        }
        state.lent = Some(method);
        drop(state);
        Ok(())
    }

    /// Ends a loan without a change, as when the block left nothing to
    /// store.
    pub fn release(&self) {
        self.lock().lent = None;
    }

    /// `change_document`, answering a `Fault`.
    ///
    /// # Errors
    ///
    /// The `Fault` that stops the change, as `change` answers it.
    pub fn document_changed<R: Send>(
        &self,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlDocument) -> R + Send,
    ) -> Result<R, Fault> {
        self.change(
            reach,
            loan,
            |spot| spot.document().cloned().map(Root::Document),
            |root| matches!(root, Root::Document(_)),
            |root| match root {
                Root::Document(document) => Some(change(document)),
                Root::Node(_) | Root::Entry(_) => None,
            },
        )
    }

    /// `change_node`, answering a `Fault`.
    ///
    /// # Errors
    ///
    /// The `Fault` that stops the change, as `change` answers it.
    pub fn node_changed<R: Send>(
        &self,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlNode) -> R + Send,
    ) -> Result<R, Fault> {
        self.change(
            reach,
            loan,
            |spot| spot.node().cloned().map(Root::Node),
            |root| matches!(root, Root::Node(_)),
            |root| match root {
                Root::Node(node) => Some(change(node)),
                Root::Document(_) | Root::Entry(_) => None,
            },
        )
    }

    /// `change_entry`, answering a `Fault`.
    ///
    /// # Errors
    ///
    /// The `Fault` that stops the change, as `change` answers it.
    pub fn entry_changed<R: Send>(
        &self,
        loan: Loan,
        change: impl FnOnce(&mut KdlEntry) -> R + Send,
    ) -> Result<R, Fault> {
        self.change(
            Reach::Flat,
            loan,
            |spot| spot.entry().cloned().map(Root::Entry),
            |root| matches!(root, Root::Entry(_)),
            |root| match root {
                Root::Entry(entry) => Some(change(entry)),
                Root::Document(_) | Root::Node(_) => None,
            },
        )
    }

    /// Runs `change` on what the tree holds at its top, after making the
    /// tree this object's alone: unless the object's place is the top of
    /// its tree, which holds the kind of value `fits` accepts, and nothing
    /// else holds the tree, `copy` clones the value at the place, on a large
    /// stack, into a tree of its own first.
    ///
    /// A loan of the place to a block refuses the change, unless the change
    /// stores what the block had, which ends the loan or keeps it once the
    /// change is done. A change that starts a loan starts it only once the
    /// change is done, under the same lock, so no other change comes
    /// between the two.
    ///
    /// # Errors
    ///
    /// `Fault::Lent` while a loan refuses the change, `Fault::Uninitialized`
    /// for an object that holds no place, `Fault::Lost` for a place with no
    /// value, and `Fault::Panic` for a panic inside kdl.
    pub fn change<R: Send>(
        &self,
        reach: Reach,
        loan: Loan,
        copy: fn(&Spot) -> Option<Root>,
        fits: fn(&Root) -> bool,
        change: impl FnOnce(&mut Root) -> Option<R> + Send,
    ) -> Result<R, Fault> {
        let mut guard = self.lock();
        let state = &mut *guard;
        let lent = match loan {
            Loan::Kept => state.lent.clone(),
            Loan::Refused | Loan::Starts(_) if state.lent.is_some() => {
                return Err(Fault::Lent(state.lent.clone().unwrap_or_default()));
            }
            Loan::Ends | Loan::Refused => None,
            Loan::Starts(method) => Some(method),
        };
        let spot = state.spot.as_mut().ok_or(Fault::Uninitialized)?;
        let alone =
            spot.is_top() && fits(spot.tree.root()) && Arc::get_mut(&mut spot.tree).is_some();
        if !alone {
            let shared = spot.clone();
            let root = stack::over(shared.depth(), move || copy(&shared))
                .map_err(Fault::Panic)?
                .ok_or(Fault::Lost)?;
            *spot = Spot::top(Tree::new(root));
        }
        let tree = Arc::get_mut(&mut spot.tree).ok_or(Fault::Lost)?;
        let outcome = run(tree, reach, change)
            .map_err(Fault::Panic)?
            .ok_or(Fault::Lost)?;
        state.lent = lent;
        drop(guard);
        Ok(outcome)
    }
}

/// Runs `change` on `tree`'s root, as `reach` says: on the calling thread,
/// or over the tree's levels and counting them again afterwards, whether
/// the change finished or panicked part of the way through.
///
/// # Errors
///
/// The panic the change raised.
pub fn run<R: Send>(
    tree: &mut Tree,
    reach: Reach,
    change: impl FnOnce(&mut Root) -> Option<R> + Send,
) -> Result<Option<R>, Panic> {
    match reach {
        Reach::Flat => capture(|| change(tree.root_mut())),
        Reach::Deep => {
            let depth = tree.depth();
            let outcome = stack::over(depth, || change(tree.root_mut()));
            tree.recount();
            outcome
        }
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::{document_in, entry_in, node_in, Fault, Held, Loan, Reach, Spot};
    use crate::stack::{Root, Tree, SHALLOW};
    use crate::Panic;
    use kdl::{KdlDocument, KdlNode};

    fn held(text: &str) -> Held {
        Held::new(Spot::top(Tree::new(Root::Document(text.parse().unwrap()))))
    }

    fn text(spot: &Spot) -> String {
        spot.document().unwrap().to_string()
    }

    /// A document of `depth` levels, one node at each, built without
    /// recursion.
    fn nested(depth: usize) -> KdlDocument {
        let mut document = KdlDocument::new();
        for _ in 0..depth {
            let mut node = KdlNode::new("a");
            node.set_children(document);
            document = KdlDocument::new();
            document.nodes_mut().push(node);
        }
        document
    }

    /// What a reader answered, or a print without the GVL holds, keeps the
    /// value it read: a change copies a tree anything else holds.
    #[test]
    fn a_change_copies_a_tree_something_else_holds() {
        let held = held("a 1");
        let before = held.place().unwrap();
        held.document_changed(Reach::Flat, Loan::Refused, |document| {
            document.nodes_mut().clear();
        })
        .unwrap();
        let after = held.place().unwrap();
        assert_eq!(text(&before), "a 1");
        assert_eq!(text(&after), "");
        assert!(!Arc::ptr_eq(&before.tree, &after.tree));
    }

    /// A change to a tree nothing else holds changes it in place, so a run
    /// of changes copies nothing.
    #[test]
    fn a_change_to_a_tree_held_alone_copies_nothing() {
        let held = held("a 1");
        let tree = Arc::as_ptr(&held.place().unwrap().tree);
        held.document_changed(Reach::Deep, Loan::Refused, KdlDocument::autoformat)
            .unwrap();
        assert_eq!(Arc::as_ptr(&held.place().unwrap().tree), tree);
        assert_eq!(text(&held.place().unwrap()), "a 1\n");
    }

    /// An object whose place is inside a tree changes a copy of the value
    /// there, in a tree of its own, and the tree it came from stays whole.
    #[test]
    fn a_place_inside_a_tree_changes_a_copy_of_its_value() {
        let document = held("a { b }\nc");
        let top = document.place().unwrap();
        let node = Held::new(top.child(0));
        node.node_changed(Reach::Flat, Loan::Refused, |node| node.set_name("z"))
            .unwrap();
        let changed = node.place().unwrap();
        assert!(changed.is_top());
        assert_eq!(changed.node().unwrap().to_string(), "z { b }\n");
        assert_eq!(text(&document.place().unwrap()), "a { b }\nc");
        let children = Held::new(changed);
        children
            .document_changed(Reach::Flat, Loan::Refused, |document| {
                document.nodes_mut().clear();
            })
            .unwrap();
        assert_eq!(
            children.place().unwrap().document().unwrap().nodes(),
            &[] as &[KdlNode]
        );
        assert_eq!(
            node.place().unwrap().node().unwrap().to_string(),
            "z { b }\n"
        );
    }

    /// A deep change counts the levels again, even when kdl panics part of
    /// the way through, so a call that trusts the count never runs a deep
    /// tree's recursion on the calling thread's small stack.
    #[test]
    fn a_deep_change_counts_the_levels_again_even_when_it_panics() {
        let held = Held::new(Spot::top(Tree::new(Root::Document(nested(2)))));
        let outcome = held.document_changed(Reach::Deep, Loan::Refused, |document| {
            document.nodes_mut()[0].set_children(nested(SHALLOW + 5));
            panic!("part of the way");
        });
        assert_eq!(
            outcome,
            Err(Fault::Panic(Panic("part of the way".to_owned())))
        );
        assert_eq!(held.place().unwrap().depth(), SHALLOW + 6);
        held.document_changed(Reach::Deep, Loan::Refused, |document| {
            document.nodes_mut().clear();
        })
        .unwrap();
        assert_eq!(held.place().unwrap().depth(), 0);
    }

    /// While the place is lent to a block, every other change is refused,
    /// and so is a second loan, until the change that stores the block's
    /// copy ends the loan, so no change made during the block is lost
    /// under the copy.
    #[test]
    fn a_loan_refuses_every_other_change_until_the_copy_is_stored() {
        let held = held("a 1");
        held.lend("KdlDocument#nodes_mut".to_owned()).unwrap();
        let refused = Fault::Lent("KdlDocument#nodes_mut".to_owned());
        assert_eq!(
            held.document_changed(Reach::Flat, Loan::Refused, KdlDocument::clear_format),
            Err(refused.clone())
        );
        assert_eq!(
            held.lend("KdlDocument#get_mut".to_owned()),
            Err(refused.clone())
        );
        assert_eq!(
            held.document_changed(Reach::Flat, Loan::Starts("m".to_owned()), |_| ()),
            Err(refused)
        );
        held.document_changed(Reach::Flat, Loan::Ends, |document| {
            document.nodes_mut().clear();
        })
        .unwrap();
        assert_eq!(text(&held.place().unwrap()), "");
        held.document_changed(Reach::Flat, Loan::Refused, KdlDocument::clear_format)
            .unwrap();
    }

    /// A store that fails leaves the loan running, for the lender to end
    /// with `release`, so no other loan can start before the lender knows
    /// its own has ended.
    #[test]
    fn a_loan_outlives_a_store_that_panics_until_it_is_released() {
        let held = held("a 1");
        held.lend("m".to_owned()).unwrap();
        let outcome = held.document_changed(Reach::Flat, Loan::Ends, |_| -> () {
            panic!("storing");
        });
        assert_eq!(outcome, Err(Fault::Panic(Panic("storing".to_owned()))));
        assert_eq!(held.lend("n".to_owned()), Err(Fault::Lent("m".to_owned())));
        held.release();
        held.document_changed(Reach::Flat, Loan::Refused, KdlDocument::clear_format)
            .unwrap();
    }

    /// A store that keeps the loan changes the place and leaves every other
    /// change refused, as the mutable iterators store each item.
    #[test]
    fn a_store_that_keeps_the_loan_leaves_other_changes_refused() {
        let held = held("a 1");
        held.lend("m".to_owned()).unwrap();
        held.document_changed(Reach::Flat, Loan::Kept, |document| {
            document.nodes_mut().clear();
        })
        .unwrap();
        assert_eq!(text(&held.place().unwrap()), "");
        assert_eq!(
            held.document_changed(Reach::Flat, Loan::Refused, KdlDocument::clear_format),
            Err(Fault::Lent("m".to_owned()))
        );
        held.document_changed(Reach::Flat, Loan::Ends, |_| ())
            .unwrap();
        held.document_changed(Reach::Flat, Loan::Refused, KdlDocument::clear_format)
            .unwrap();
    }

    /// A change that starts a loan starts it once the change is done, under
    /// the same lock, and not when the change fails.
    #[test]
    fn a_change_that_starts_a_loan_starts_it_after_the_change() {
        let held = held("a 1");
        let outcome = held.document_changed(Reach::Flat, Loan::Starts("m".to_owned()), |_| -> () {
            panic!("before");
        });
        assert!(matches!(outcome, Err(Fault::Panic(_))));
        held.document_changed(Reach::Flat, Loan::Starts("m".to_owned()), |_| ())
            .unwrap();
        assert_eq!(
            held.document_changed(Reach::Flat, Loan::Refused, KdlDocument::clear_format),
            Err(Fault::Lent("m".to_owned()))
        );
    }

    /// An object allocated for a copy holds nothing until the copy gives it
    /// a place.
    #[test]
    fn an_object_allocated_for_a_copy_holds_nothing() {
        let held = Held::default();
        assert!(matches!(held.place(), Err(Fault::Uninitialized)));
        assert_eq!(
            held.entry_changed(Loan::Refused, kdl::KdlEntry::clear_format),
            Err(Fault::Uninitialized)
        );
    }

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
