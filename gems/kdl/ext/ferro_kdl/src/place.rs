// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! Places in a `Tree`, and how a native object holds one
//! (`docs/contributors/design/gems/kdl.md`, "Readers" and "Changes").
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
use magnus::{method, prelude::*, typed_data::Obj, Error, RModule, Ruby, TypedData, Value};

use crate::stack::{self, Root, Tree};
use crate::{base_error, capture, Panic};

/// A tree, a path of node indices into it, and, for an entry, its index
/// in the node at the path.
#[derive(Clone)]
pub struct Spot {
    tree: Arc<Tree>,
    path: Box<[usize]>,
    entry: Option<usize>,
}

impl Spot {
    /// The top of `tree`: its document, or its node or entry.
    pub fn top(tree: Tree) -> Self {
        Self {
            tree: Arc::new(tree),
            path: Box::default(),
            entry: None,
        }
    }

    /// The spot of node `index` of the document at this spot.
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
    pub fn entry_at(&self, index: usize) -> Self {
        Self {
            tree: Arc::clone(&self.tree),
            path: self.path.clone(),
            entry: Some(index),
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

    /// The entry at this spot: entry `entry` of the node at the path, or
    /// the entry the tree holds.
    pub fn entry(&self) -> Option<&KdlEntry> {
        entry_in(&self.tree, &self.path, self.entry)
    }

    /// Whether this spot is the top of its tree.
    fn is_top(&self) -> bool {
        self.path.is_empty() && self.entry.is_none()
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

impl Fault {
    /// The Ruby exception for this fault.
    pub fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Panic(panic) => panic.into_error(ruby),
            Self::Lost => lost(ruby),
            Self::Uninitialized => {
                Error::new(ruby.exception_type_error(), "uninitialized ferro-kdl value")
            }
            Self::Lent(method) => Error::new(ruby.exception_runtime_error(), lent_message(&method)),
        }
    }
}

/// The message of the `RuntimeError` a change raises while its receiver
/// lends a place to the block of `method`, as Ruby's `Hash` raises one for
/// a key added during its iteration.
fn lent_message(method: &str) -> String {
    format!("can't change the receiver of {method} during its block")
}

/// How a change stands to a loan of the object's place to a block
/// (`docs/contributors/design/gems/kdl.md`, "Borrows").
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
    spot: Option<Spot>,
    lent: Option<String>,
}

/// The value a native object holds: a place in a tree. An object Ruby
/// allocated for a copy holds none until the copy gives it one, and
/// reading it before then raises `TypeError`, as `Time.allocate.year`
/// raises one.
#[derive(Default)]
pub struct Held(Mutex<State>);

impl Held {
    /// Holds `spot`.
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

    /// The place, as it is now: a clone of the `Arc` and the path. A change
    /// never alters the tree a clone points to, so a reader, or a print
    /// that runs without the GVL, keeps reading the value it started with.
    pub fn spot(&self, ruby: &Ruby) -> Result<Spot, Error> {
        self.place().map_err(|fault| fault.into_error(ruby))
    }

    /// The place, or `Fault::Uninitialized`.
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

    /// Runs `change` on the document this object holds.
    pub fn change_document<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlDocument) -> R + Send,
    ) -> Result<R, Error> {
        self.document_changed(reach, loan, change)
            .map_err(|fault| fault.into_error(ruby))
    }

    /// Runs `change` on the node this object holds.
    pub fn change_node<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlNode) -> R + Send,
    ) -> Result<R, Error> {
        self.node_changed(reach, loan, change)
            .map_err(|fault| fault.into_error(ruby))
    }

    /// Runs `change` on the entry this object holds.
    pub fn change_entry<R: Send>(
        &self,
        ruby: &Ruby,
        loan: Loan,
        change: impl FnOnce(&mut KdlEntry) -> R + Send,
    ) -> Result<R, Error> {
        self.entry_changed(loan, change)
            .map_err(|fault| fault.into_error(ruby))
    }

    /// `change_document`, answering a `Fault`.
    fn document_changed<R: Send>(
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
    fn node_changed<R: Send>(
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
    fn entry_changed<R: Send>(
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
    fn change<R: Send>(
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
fn run<R: Send>(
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

/// A native class that holds a place: `Native::Document`, `Native::Node`,
/// or `Native::Entry`.
pub trait Holder: TypedData + Default + Sized {
    /// The class's full name.
    const CLASS: &'static str;

    /// The place the object holds.
    fn held(&self) -> &Held;

    /// An object that holds `spot`.
    fn holding(spot: Spot) -> Self;
}

/// `Ferro::Kdl::Native::Snapshot`: the place a native object held when
/// Ruby 4.1 copied it for another Ractor. Nothing changes a tree that two
/// places hold (`Held::change`), so it is frozen and shareable, and Ruby
/// hands it to the receiver as it is. It names the class it was taken from,
/// which the copy must have.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Snapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Snapshot {
    class: &'static str,
    spot: Spot,
}

/// `initialize_copy`, which `dup` and `clone` run on the object Ruby
/// allocated for a copy, and which Ruby 4.0 runs for another Ractor's copy
/// of an unfrozen object: the copy holds the original's place, and the two
/// share its tree until either changes (`Held::change`). It refuses a
/// frozen copy and an original of another class, as Ruby's own
/// `initialize_copy` does, in its words (`rb_obj_init_copy`, `object.c`).
pub fn initialize_copy<T: Holder>(
    ruby: &Ruby,
    copy: Obj<T>,
    original: Obj<T>,
) -> Result<(), Error> {
    copy.check_frozen()?;
    if !copy.class().equal(original.class())? {
        return Err(Error::new(
            ruby.exception_type_error(),
            "initialize_copy should take same class object",
        ));
    }
    copy.held().set(original.held().spot(ruby)?);
    Ok(())
}

/// `_dump_data`, which Ruby 4.1 calls to copy an unfrozen native value for
/// another Ractor: a frozen, shareable `Snapshot` of its place.
pub fn dump_data<T: Holder>(ruby: &Ruby, native: Obj<T>) -> Result<Obj<Snapshot>, Error> {
    let snapshot = ruby.obj_wrap(Snapshot {
        class: T::CLASS,
        spot: native.held().spot(ruby)?,
    });
    snapshot.freeze();
    Ok(snapshot)
}

/// `_load_data`, which Ruby 4.1 calls on the copy it allocated for another
/// Ractor: the place `snapshot` holds, as `initialize_copy` copies it,
/// refusing a frozen copy and a snapshot of another class.
pub fn load_data<T: Holder>(ruby: &Ruby, copy: Obj<T>, snapshot: &Snapshot) -> Result<(), Error> {
    if snapshot.class != T::CLASS {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!(
                "a snapshot of {} cannot load into {}",
                snapshot.class,
                T::CLASS
            ),
        ));
    }
    copy.check_frozen()?;
    copy.held().set(snapshot.spot.clone());
    Ok(())
}

/// `Snapshot#_dump_data`, which `Marshal.dump` calls on the snapshot the
/// native value's hook answered: `TypeError`, in the words Ruby used for
/// the native class before it had the hook (`marshal.c`, `w_object`),
/// since kdl has no format of its own for a tree but its text.
fn refuse_marshal(ruby: &Ruby, snapshot: &Snapshot) -> Result<Value, Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        format!("no _dump_data is defined for class {}", snapshot.class),
    ))
}

/// Defines `Native::Snapshot`, which Ruby never allocates.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Snapshot", ruby.class_object())?;
    class.undef_default_alloc_func();
    class.define_private_method("_dump_data", method!(refuse_marshal, 0))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (docs/contributors/design/gems/kdl.md, "Ractors").
    let _ = <Snapshot as TypedData>::class(ruby);
    Ok(())
}

/// Gives `$class`, which wraps a `$native`, an allocator, the
/// `initialize_copy` that `dup`, `clone`, and Ruby 4.0's copy for another
/// Ractor run, and the two hooks Ruby 4.1 copies an object with for another
/// Ractor. A macro, since `method!` defines a function of its own, which
/// cannot name a type parameter of the one around it.
macro_rules! define_copies {
    ($class:expr, $native:ty) => {{
        let class: magnus::RClass = $class;
        class.define_alloc_func::<$native>();
        class.define_private_method(
            "initialize_copy",
            magnus::method!($crate::place::initialize_copy::<$native>, 1),
        )?;
        class.define_private_method(
            "_dump_data",
            magnus::method!($crate::place::dump_data::<$native>, 0),
        )?;
        class.define_private_method(
            "_load_data",
            magnus::method!($crate::place::load_data::<$native>, 1),
        )?;
    }};
}
pub(crate) use define_copies;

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
