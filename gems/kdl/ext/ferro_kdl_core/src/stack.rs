// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Gives kdl's recursion a large stack
//! (`gems/kdl/docs/contributors/design.md`, "Stack overflow").
//!
//! kdl recurses once for each level of a document in its parser, `Display`,
//! `PartialEq`, `Hash`, `Debug`, and `Drop`, and once for each `*`, `/`, or
//! run of other characters inside a `/* */` comment, with no limit. A stack
//! overflow ends the process, and `catch_unwind` cannot catch it. A Ruby
//! thread's stack is 1 MiB, an eighth of what a Rust program's main thread
//! gets on Linux and macOS, so a parse runs on a thread of its own with a
//! stack of `STACK_SIZE` bytes, and the calling thread waits for it.
//!
//! Starting a thread takes 40 to 85 microseconds, a hundred times what
//! printing, comparing, or hashing a small document takes, so those calls
//! run on the calling thread when the document nests no more than `SHALLOW`
//! levels, which `Tree` counts once, when the document is made.
//!
//! `Tree` takes its document or node apart without recursion when it is
//! dropped,
//! since Ruby frees a document on whichever thread its garbage collector
//! runs.
//!
//! A typed read can make kdl recurse on one node without end, and no stack
//! is large enough for that, so each level of the recursions the gem's serde
//! code takes part in asks `room` first, and stops with the text
//! `refuse` keeps when the thread the gem started for the call has less
//! than its margin left (`gems/kdl/docs/contributors/design.md`, "Stack
//! overflow").

use crate::{capture, panic_of, Panic};
use kdl::{KdlDocument, KdlEntry, KdlNode};
use std::cell::{Cell, RefCell};
use std::sync::Mutex;
use std::thread;

/// The stack, in bytes, of the thread each recursive call runs on.
const STACK_SIZE: usize = 256 << 20;

/// The most levels a document may nest for a call over it to run on the
/// calling thread. kdl's `Debug` takes the most stack of those calls, about
/// 1.4 KB a level on Windows, so 64 levels take under 100 KB.
pub(crate) const SHALLOW: usize = 64;

/// The most stack kept below the floor of a guarded recursion (`room`),
/// for what the floor's measure leaves out: the frames above the first one
/// the thread's work sees, what the system keeps in the stack's mapping
/// beside the frames, its guard pages, and the work a refusal does on its
/// way out.
const MARGIN: usize = 1 << 20;

thread_local! {
    /// The lowest address a guarded recursion may reach on this thread, or
    /// 0 on a thread the gem did not start, whose stack it cannot measure.
    static FLOOR: Cell<usize> = const { Cell::new(0) };

    /// What Ruby raises for the guarded recursion that stopped on this
    /// thread, kept from `refuse` until `refusal` takes it.
    static REFUSAL: RefCell<Option<String>> = const { RefCell::new(None) };
}

/// The address of a value in the caller's frame, which is where the stack
/// has reached. Every system the gem builds for grows a stack downward.
fn reached() -> usize {
    let probe = 0_u8;
    std::ptr::from_ref(std::hint::black_box(&probe)).addr()
}

/// Whether the calling thread may recurse one level more: false once a
/// thread the gem started for a call has used all of its stack but the
/// margin, and true on any other thread.
pub(crate) fn room() -> bool {
    let floor = FLOOR.with(Cell::get);
    floor == 0 || reached() > floor
}

/// Keeps `text` as what Ruby raises for a guarded recursion that `room`
/// stopped, and answers it, for the error that unwinds the recursion.
pub(crate) fn refuse(text: String) -> String {
    REFUSAL.with(|refusal| *refusal.borrow_mut() = Some(text.clone()));
    text
}

/// What `refuse` kept on this thread, taken.
#[must_use]
pub fn refusal() -> Option<String> {
    REFUSAL.with(|refusal| refusal.borrow_mut().take())
}

/// Runs `work` on a new thread with a `STACK_SIZE` stack and returns its
/// value, or its panic as `Err(Panic)`.
///
/// # Errors
///
/// The panic `work` raised.
pub fn deep<T: Send>(work: impl FnOnce() -> T + Send) -> Result<T, Panic> {
    on_stack(STACK_SIZE, work)
}

/// Runs `work`, which recurses once for each of `depth` levels, on the
/// calling thread when `depth` is `SHALLOW` or less, and otherwise as
/// `deep` does.
///
/// # Errors
///
/// The panic `work` raised.
pub fn over<T: Send>(depth: usize, work: impl FnOnce() -> T + Send) -> Result<T, Panic> {
    if depth <= SHALLOW {
        capture(work)
    } else {
        deep(work)
    }
}

/// Runs `work` on a new thread with a stack of `size` bytes, which first
/// records the floor of its stack for `room`. When no such
/// thread can start, it runs `work` on the calling thread, as kdl itself
/// would run, rather than fail a call kdl would make
/// (`docs/contributors/design/translation.md`, "The gem's own machinery is not a
/// source of errors").
pub(crate) fn on_stack<T: Send>(size: usize, work: impl FnOnce() -> T + Send) -> Result<T, Panic> {
    // The thread takes the work out of the slot, so the work stays here
    // when the thread never starts.
    let slot = Mutex::new(Some(work));
    let started = thread::scope(|scope| {
        let thread = thread::Builder::new()
            .stack_size(size)
            .spawn_scoped(scope, || {
                let margin = (size / 8).min(MARGIN);
                FLOOR.with(|floor| floor.set(reached().saturating_sub(size - margin)));
                let work = slot.lock().ok().and_then(|mut slot| slot.take());
                work.map(|work| work())
            });
        thread.map(thread::ScopedJoinHandle::join)
    });
    match started {
        Ok(Ok(Some(value))) => Ok(value),
        Ok(Ok(None)) => Err(Panic("the call did not run".to_owned())),
        Ok(Err(payload)) => Err(panic_of(&payload)),
        Err(_) => {
            let work = slot.into_inner().ok().flatten();
            capture(|| work.map(|work| work()))?
                .ok_or_else(|| Panic("the call did not run".to_owned()))
        }
    }
}

/// What a `Tree` holds: a document, or a node or an entry parsed alone.
pub enum Root {
    Document(KdlDocument),
    Node(KdlNode),
    Entry(KdlEntry),
}

/// A document, node, or entry, with the number of levels it nests, that
/// drops without recursion.
pub struct Tree {
    pub root: Root,
    pub depth: usize,
}

impl Tree {
    /// Holds `root`, counting its levels without recursion.
    #[must_use]
    pub fn new(root: Root) -> Self {
        let depth = count(&root);
        Self { root, depth }
    }

    /// The most levels of nodes the tree nests: 0 for a document with no
    /// nodes and for an entry, 1 for nodes without children.
    #[must_use]
    pub const fn depth(&self) -> usize {
        self.depth
    }

    /// What the tree holds.
    #[must_use]
    pub const fn root(&self) -> &Root {
        &self.root
    }

    /// What the tree holds, to change. A change that can alter how deeply
    /// it nests is followed by `recount`, or `depth` would be stale, and a
    /// call that trusts it could overflow the calling thread's stack.
    pub(crate) const fn root_mut(&mut self) -> &mut Root {
        &mut self.root
    }

    /// Counts the levels again, without recursion, after a change.
    pub(crate) fn recount(&mut self) {
        self.depth = count(&self.root);
    }

    /// The document the tree holds, taken out of it to be stored, or `None`
    /// when it holds a node or an entry, which the tree drops without
    /// recursion.
    #[must_use]
    pub fn into_document(mut self) -> Option<KdlDocument> {
        match &mut self.root {
            Root::Document(document) => Some(std::mem::take(document)),
            Root::Node(_) | Root::Entry(_) => None,
        }
    }

    /// The node the tree holds, taken out of it to be stored, or `None`
    /// when it holds a document or an entry, which the tree drops without
    /// recursion.
    #[must_use]
    pub fn into_node(mut self) -> Option<KdlNode> {
        match &mut self.root {
            Root::Node(node) => Some(std::mem::replace(node, KdlNode::new(""))),
            Root::Document(_) | Root::Entry(_) => None,
        }
    }
}

/// The most levels of nodes `root` nests.
pub fn count(root: &Root) -> usize {
    match root {
        Root::Document(document) => levels(document),
        Root::Node(node) => node.children().map_or(0, levels) + 1,
        Root::Entry(_) => 0,
    }
}

/// The most levels of nodes `document` nests, counted without recursion.
fn levels(document: &KdlDocument) -> usize {
    let mut depth = 0;
    let mut pending = vec![(document, 1)];
    while let Some((level, number)) = pending.pop() {
        for node in level.nodes() {
            depth = depth.max(number);
            pending.extend(node.children().map(|children| (children, number + 1)));
        }
    }
    depth
}

impl Drop for Tree {
    /// Takes every node's children out into a list before the node drops,
    /// so each document that drops has no children left to recurse into.
    fn drop(&mut self) {
        let mut pending = match &mut self.root {
            Root::Document(document) => vec![std::mem::take(document)],
            Root::Node(node) => node.children_mut().take().into_iter().collect(),
            Root::Entry(_) => Vec::new(),
        };
        while let Some(mut document) = pending.pop() {
            for node in document.nodes_mut() {
                pending.extend(node.children_mut().take());
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{deep, on_stack, over, refusal, refuse, room, Root, Tree, SHALLOW};
    use crate::Panic;
    use kdl::{KdlDocument, KdlEntry, KdlNode};
    use std::hint::black_box;
    use std::thread;

    /// Recurses, a KiB of stack a level, until `room` answers false, and
    /// answers how many levels it went.
    fn down(levels: usize) -> usize {
        if !room() {
            return levels;
        }
        let frame = black_box([0_u8; 1024]);
        down(levels + 1) + usize::from(frame[levels % 1024])
    }

    /// A thread the gem starts knows where its stack ends, so a recursion
    /// that asks for room stops short of the end, on a stack of any size,
    /// and goes most of the way down it first.
    #[test]
    fn a_recursion_that_asks_for_room_stops_before_its_stack_ends() {
        for size in [1 << 20, 2 << 20, 8 << 20] {
            let levels = on_stack(size, || down(0)).unwrap();
            assert!(
                levels > size / 4096,
                "{levels} levels of a KiB on {size} bytes"
            );
            assert!(
                levels < size / 1024,
                "{levels} levels of a KiB on {size} bytes"
            );
        }
    }

    /// The gem cannot measure a stack it did not start, so a thread of
    /// another's, such as the test's own, and the calling thread where no
    /// thread can start, always have room.
    #[test]
    fn a_thread_the_gem_did_not_start_has_room() {
        assert!(room());
        assert_eq!(on_stack(1 << 62, room), Ok(true));
    }

    /// The text of a refusal is kept for the thread's caller, once.
    #[test]
    fn a_refusal_is_kept_until_it_is_taken() {
        assert_eq!(refusal(), None);
        assert_eq!(refuse("short".to_owned()), "short");
        assert_eq!(refusal(), Some("short".to_owned()));
        assert_eq!(refusal(), None);
    }

    #[test]
    fn deep_work_runs_on_another_thread_and_keeps_its_value() {
        let caller = thread::current().id();
        assert_eq!(deep(|| thread::current().id() == caller), Ok(false));
    }

    #[test]
    fn deep_work_that_panics_answers_the_panic() {
        assert_eq!(
            deep(|| -> u8 { panic!("inside") }),
            Err(Panic("inside".to_owned()))
        );
    }

    #[test]
    fn work_over_a_shallow_document_runs_on_the_calling_thread() {
        let caller = thread::current().id();
        assert_eq!(over(SHALLOW, || thread::current().id()), Ok(caller));
        assert_ne!(over(SHALLOW + 1, || thread::current().id()), Ok(caller));
        assert_eq!(
            over(1, || -> u8 { panic!("near") }),
            Err(Panic("near".to_owned()))
        );
    }

    /// No system maps a stack of 4 EiB, so the thread never starts, and the
    /// work runs where kdl would have run it.
    #[test]
    fn work_runs_on_the_calling_thread_when_no_thread_can_start() {
        let caller = thread::current().id();
        assert_eq!(on_stack(1 << 62, || thread::current().id()), Ok(caller));
        assert_eq!(
            on_stack(1 << 62, || -> u8 { panic!("here") }),
            Err(Panic("here".to_owned()))
        );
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

    #[test]
    fn a_tree_counts_the_levels_its_document_nests() {
        assert_eq!(Tree::new(Root::Document(KdlDocument::new())).depth(), 0);
        assert_eq!(Tree::new(Root::Document(nested(1))).depth(), 1);
        let mut wide = nested(3);
        wide.nodes_mut().push(KdlNode::new("b"));
        wide.nodes_mut()[1].set_children(nested(5));
        assert_eq!(Tree::new(Root::Document(wide)).depth(), 6);
        let mut node = KdlNode::new("n");
        assert_eq!(Tree::new(Root::Node(node.clone())).depth(), 1);
        node.set_children(nested(4));
        assert_eq!(Tree::new(Root::Node(node)).depth(), 5);
        assert_eq!(Tree::new(Root::Entry(KdlEntry::new(1))).depth(), 0);
    }

    /// A change that nests the tree more deeply is counted again, so the
    /// shallow path never runs a deep tree's recursion on a small stack.
    #[test]
    fn a_tree_counts_its_levels_again_after_a_change() {
        let mut tree = Tree::new(Root::Document(nested(2)));
        assert_eq!(tree.depth(), 2);
        if let Root::Document(document) = tree.root_mut() {
            document.nodes_mut()[0].set_children(nested(SHALLOW + 5));
        }
        assert_eq!(tree.depth(), 2);
        tree.recount();
        assert_eq!(tree.depth(), SHALLOW + 6);
        if let Root::Document(document) = tree.root_mut() {
            document.nodes_mut()[0].clear_children();
        }
        tree.recount();
        assert_eq!(tree.depth(), 1);
    }

    /// A copy held in a tree comes out whole to be stored, and a tree asked
    /// for the other kind of value answers `None` and still drops without
    /// recursion, here on a thread with a 64 KiB stack.
    #[test]
    fn a_tree_gives_up_its_document_or_node_whole() {
        let document = Tree::new(Root::Document(nested(3))).into_document();
        assert_eq!(
            document.map(|document| Tree::new(Root::Document(document)).depth()),
            Some(3)
        );
        let mut node = KdlNode::new("n");
        node.set_children(nested(2));
        let node = Tree::new(Root::Node(node)).into_node();
        assert_eq!(
            node.map(|node| Tree::new(Root::Node(node)).depth()),
            Some(3)
        );
        let mut deep = KdlNode::new("n");
        deep.set_children(nested(100_000));
        let trees = [
            Tree::new(Root::Document(nested(100_000))),
            Tree::new(Root::Node(deep)),
        ];
        let refused = thread::Builder::new()
            .stack_size(64 << 10)
            .spawn(move || {
                let [document, node] = trees;
                (
                    document.into_node().is_none(),
                    node.into_document().is_none(),
                )
            })
            .unwrap()
            .join();
        assert_eq!(refused.ok(), Some((true, true)));
    }

    /// kdl's `Drop` recurses once per level, so a thread with a 64 KiB stack
    /// could not drop a document 100,000 levels deep.
    #[test]
    fn a_tree_drops_without_recursion() {
        let mut node = KdlNode::new("n");
        node.set_children(nested(100_000));
        for tree in [
            Tree::new(Root::Document(nested(100_000))),
            Tree::new(Root::Node(node)),
        ] {
            let dropped = thread::Builder::new()
                .stack_size(64 << 10)
                .spawn(move || drop(tree))
                .unwrap()
                .join();
            assert!(dropped.is_ok());
        }
    }
}
