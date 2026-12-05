// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! The methods that add, remove, keep, and sort a node's entries, its
//! `IndexMut`, and `KdlEntry`'s `From` impls (kdl 6.7.1
//! `src/node.rs:573-752`, `:789-810`; `src/entry.rs:450-467`), with the
//! inputs on which the crate panics refused first
//! (`gems/kdl/docs/contributors/design.md`, "Editing entries").
//!
//! `retain`, `sort_by`, and `sort_by_key` call Ruby's block. None of them
//! runs Ruby under a native value's lock: `retain` gets the block's answers
//! from Ruby first, since the crate's `retain` visits each entry once, in
//! order, and the sorts sort a copy of the entries in a node of their own
//! and answer it, for Ruby to store as `entries_mut`'s block stores its
//! Array (`borrow.rs`).

use std::cell::RefCell;
use std::cmp::Ordering;

use kdl::{KdlEntry, KdlNode, NodeKey};
use magnus::rb_sys::{protect, AsRawValue};
use magnus::{function, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, Value};

use crate::entry::{Entry, ARGUMENT_OUT_OF_RANGE};
use crate::identifier::Identifier;
use crate::node::{self, Node};
use crate::node_key::key_of;
use crate::place::{Holder, Loan, Reach, Spot};
use crate::stack::{Root, Tree};
use crate::{capture, loudly, quietly, value, Panic};

/// The text `KdlNode::insert` panics with for a property whose name is not
/// its key (`src/node.rs:603`).
const NAME_MISMATCH: &str = "Property name mismatch";

/// The text `KdlNode::insert` panics with for a property under an index
/// (`src/node.rs:615`).
const NAMED_UNDER_INDEX: &str = "Cannot insert property with name under a numerical key";

/// The text std's sort panics with for a comparison that is not a total
/// order (Rust's `core/src/slice/sort/shared/smallsort.rs`,
/// `panic_on_ord_violation`), which the crate's sorts reach.
pub const NOT_A_TOTAL_ORDER: &str =
    "user-provided comparison function does not correctly implement a total order";

/// An input the crate would panic on, refused first with the panic's
/// text, by the class Ruby raises for the same failure.
enum Refusal {
    /// A name that does not fit: `ArgumentError`.
    Argument(String),
    /// An index the node has not: `IndexError`.
    Index(String),
}

impl Refusal {
    fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Argument(text) => Error::new(ruby.exception_arg_error(), text),
            Self::Index(text) => Error::new(ruby.exception_index_error(), text),
        }
    }
}

/// How many of `node`'s entries are arguments.
fn arguments(node: &KdlNode) -> usize {
    node.entries()
        .iter()
        .filter(|entry| entry.name().is_none())
        .count()
}

/// Why `KdlNode::insert` would panic for `key` and `entry`
/// (`src/node.rs:596-631`), if it would.
fn insert_refusal(node: &KdlNode, key: &NodeKey, entry: &KdlEntry) -> Option<Refusal> {
    match key {
        NodeKey::Key(key) => entry
            .name()
            .filter(|name| name.value() != key.value())
            .map(|_| Refusal::Argument(NAME_MISMATCH.to_owned())),
        NodeKey::Index(_) if entry.name().is_some() => {
            Some(Refusal::Argument(NAMED_UNDER_INDEX.to_owned()))
        }
        NodeKey::Index(index) => {
            let count = arguments(node);
            (*index > count).then(|| {
                Refusal::Index(format!(
                    "Insertion index (is {index}) should be <= len (is {count})"
                ))
            })
        }
    }
}

/// Why `KdlNode::remove` would panic for `key` (`src/node.rs:707-721`), if
/// it would.
fn remove_refusal(node: &KdlNode, key: &NodeKey) -> Option<Refusal> {
    match key {
        NodeKey::Key(_) => None,
        NodeKey::Index(index) => {
            let count = arguments(node);
            (*index >= count).then(|| {
                Refusal::Index(format!(
                    "removal index (is {index}) should be < number of index entries (is {count})"
                ))
            })
        }
    }
}

/// A copy of the entry a native `Entry` holds.
fn entry_copy(ruby: &Ruby, entry: &Entry) -> Result<KdlEntry, Error> {
    let spot = entry.held().spot(ruby)?;
    let found = capture(|| spot.entry().cloned()).map_err(|panic| panic.into_error(ruby))?;
    found.ok_or_else(|| crate::place::lost(ruby))
}

/// An entry in a tree of its own, holding `entry`, which the caller owns.
fn owned(entry: KdlEntry) -> Entry {
    Entry::holding(Spot::top(Tree::new(Root::Entry(entry))))
}

/// Runs `change` on `node`'s node, refusing a frozen one.
fn changed<R: Send>(
    ruby: &Ruby,
    node: Obj<Node>,
    loan: Loan,
    change: impl FnOnce(&mut KdlNode) -> R + Send,
) -> Result<R, Error> {
    node.check_frozen()?;
    node.held().change_node(ruby, Reach::Flat, loan, change)
}

/// Runs a change that the crate may refuse, raising the refusal.
fn refusable<R: Send>(
    ruby: &Ruby,
    node: Obj<Node>,
    change: impl FnOnce(&mut KdlNode) -> Result<R, Refusal> + Send,
) -> Result<R, Error> {
    changed(ruby, node, Loan::Refused, change)?.map_err(|refusal| refusal.into_error(ruby))
}

/// `KdlEntry`'s `From<T: Into<KdlValue>>` (`src/entry.rs:450-457`): an
/// argument holding the value `[tag, field]` stands for.
fn entry_new(ruby: &Ruby, parts: (usize, Value)) -> Result<Entry, Error> {
    let value = value::value_of(parts)?;
    capture(|| owned(KdlEntry::from(value))).map_err(|panic| panic.into_error(ruby))
}

/// `KdlEntry`'s `From<(K, V)>` (`src/entry.rs:459-467`): a property named
/// `key` holding the value `[tag, field]` stands for.
fn entry_new_prop(ruby: &Ruby, key: &Identifier, parts: (usize, Value)) -> Result<Entry, Error> {
    let value = value::value_of(parts)?;
    capture(|| owned(KdlEntry::from((key.0.clone(), value))))
        .map_err(|panic| panic.into_error(ruby))
}

/// `KdlNode::push` (`src/node.rs:578`), with a copy of the entry.
fn push(ruby: &Ruby, node: Obj<Node>, entry: &Entry) -> Result<(), Error> {
    let entry = entry_copy(ruby, entry)?;
    changed(ruby, node, Loan::Refused, |kdl| kdl.push(entry))
}

/// `KdlNode::insert` (`src/node.rs:588`), with a copy of the entry,
/// answering the entry it replaced as one the caller owns. The inputs it
/// panics on are refused first.
fn insert(
    ruby: &Ruby,
    node: Obj<Node>,
    key: (usize, Value),
    entry: &Entry,
) -> Result<Option<Entry>, Error> {
    let key = key_of(key)?;
    let entry = entry_copy(ruby, entry)?;
    let replaced = refusable(ruby, node, |kdl| {
        if let Some(refusal) = insert_refusal(kdl, &key, &entry) {
            return Err(refusal);
        }
        Ok(kdl.insert(key, entry))
    })?;
    Ok(replaced.map(owned))
}

/// `KdlNode::remove` (`src/node.rs:695`), answering the entry it removed as
/// one the caller owns. The index it panics on is refused first.
fn remove(ruby: &Ruby, node: Obj<Node>, key: (usize, Value)) -> Result<Option<Entry>, Error> {
    let key = key_of(key)?;
    let removed = refusable(ruby, node, |kdl| {
        if let Some(refusal) = remove_refusal(kdl, &key) {
            return Err(refusal);
        }
        Ok(kdl.remove(key))
    })?;
    Ok(removed.map(owned))
}

/// `IndexMut<usize>` (`src/node.rs:789-793`): stores the value in the
/// argument at `index`, which the crate panics without, so a node without
/// one is refused first with `IndexError` and the panic's text.
fn index_set(
    ruby: &Ruby,
    node: Obj<Node>,
    index: usize,
    parts: (usize, Value),
) -> Result<(), Error> {
    let value = value::value_of(parts)?;
    refusable(ruby, node, |kdl| {
        if kdl.get(index).is_none() {
            return Err(Refusal::Index(ARGUMENT_OUT_OF_RANGE.to_owned()));
        }
        kdl[index] = value;
        Ok(())
    })
}

/// `IndexMut<&str>` (`src/node.rs:803-810`): stores the value in the
/// property `key`, which the crate adds when the node has none.
fn key_set(ruby: &Ruby, node: Obj<Node>, key: String, parts: (usize, Value)) -> Result<(), Error> {
    let value = value::value_of(parts)?;
    changed(ruby, node, Loan::Refused, move |kdl| {
        kdl[key.as_str()] = value;
    })
}

/// Ends the loan of `node`'s place to `retain`'s block and runs the crate's
/// `retain` (`src/node.rs:727-732`), keeping each entry `keep` says, in
/// order: the crate's `retain` visits each entry once, in order
/// (`Vec::retain`), so the answers the block gave in that order are the
/// ones its closure would have given.
fn return_retained(ruby: &Ruby, node: Obj<Node>, keep: Vec<bool>) -> Result<(), Error> {
    changed(ruby, node, Loan::Ends, move |kdl| {
        let mut answers = keep.into_iter();
        kdl.retain(|_| answers.next().unwrap_or(true));
    })
}

/// The `Ordering` a Ruby comparison of `left` and `right` answered, read
/// by Ruby's own `rb_cmpint` (`bignum.c`), as `Array#sort` reads its
/// block's answer and `Array#sort_by` a key's `<=>` (`array.c`, `sort_1`
/// and `sort_by_cmp`): the sign of an Integer, or else whether the answer
/// is `> 0` or `< 0`, and `ArgumentError` in that Ruby's words for `nil`,
/// naming `left` and `right`.
fn ordering_of(ruby: &Ruby, answer: Value, left: Value, right: Value) -> Result<Ordering, Error> {
    let mut sign = 0;
    let nil = ruby.qnil().as_raw();
    protect(|| {
        // SAFETY: `rb_cmpint` takes three live Ruby values, which the
        // caller holds on this stack, with the GVL, as magnus guarantees for
        // any `&Ruby`. It may call `>` and `<` on `answer` and may raise
        // (`bignum.c`, `rb_cmpint`; `compar.c`, `rb_cmperr`), so it runs
        // under `protect` (magnus `src/rb_sys.rs:186-191`), where a raise
        // jumps to `rb_protect` and skips only this closure and magnus's
        // adapter, which hold an `i32` slot and `VALUE`s, nothing with a
        // destructor.
        #[allow(unsafe_code)]
        let read = unsafe { rb_sys::rb_cmpint(answer.as_raw(), left.as_raw(), right.as_raw()) };
        sign = read;
        nil
    })?;
    Ok(sign.cmp(&0))
}

/// A node holding a copy of `node`'s entries, each with its index among
/// them as its span's offset, so a comparison finds the Ruby entry it
/// stands for wherever the sort has moved it, and the spans the entries
/// had, to put back.
fn marked(ruby: &Ruby, node: &Node) -> Result<(KdlNode, Vec<(usize, usize)>), Error> {
    let spot = node.spot(ruby)?;
    let kdl = node::at(ruby, &spot)?;
    capture(|| {
        let spans = kdl
            .entries()
            .iter()
            .map(|entry| (entry.span().offset(), entry.span().len()))
            .collect();
        let mut sorting = KdlNode::new("");
        *sorting.entries_mut() = kdl.entries().to_vec();
        for (index, entry) in sorting.entries_mut().iter_mut().enumerate() {
            entry.set_span((index, 0));
        }
        (sorting, spans)
    })
    .map_err(|panic| panic.into_error(ruby))
}

/// The index a marked entry stands for.
fn mark(entry: &KdlEntry) -> usize {
    entry.span().offset()
}

/// Puts back the spans `marked` took, and answers the sorted entries, each
/// in a tree of its own, for Ruby to store as `entries_mut`'s block stores
/// its Array, ending the loan of the node's place to the sort's block once
/// it has checked that the node is not frozen. A panic in the sort is
/// raised first: a stashed Ruby error, raised by the block, or
/// `ArgumentError` with std's text for a comparison that is not a total
/// order, by the error rule's fourth bullet, since no check before the
/// sort can find one.
fn sorted(
    ruby: &Ruby,
    outcome: Result<(), Panic>,
    failure: RefCell<Option<Error>>,
    sorting: &KdlNode,
    spans: &[(usize, usize)],
) -> Result<RArray, Error> {
    if let Some(error) = failure.into_inner() {
        return Err(error);
    }
    if let Err(panic) = outcome {
        return Err(if panic.0 == NOT_A_TOTAL_ORDER {
            Error::new(ruby.exception_arg_error(), NOT_A_TOTAL_ORDER)
        } else {
            panic.into_error(ruby)
        });
    }
    let mut entries = sorting.entries().to_vec();
    for entry in &mut entries {
        if let Some(&span) = spans.get(mark(entry)) {
            entry.set_span(span);
        }
    }
    Ok(ruby.ary_from_iter(entries.into_iter().map(owned)))
}

/// `KdlNode::sort_by` (`src/node.rs:736-741`), on a copy of the entries,
/// with `compare`, which takes two of `items`, the frozen Ruby entries in
/// their order before the sort, and answers what `Array#sort`'s block
/// answers (`ordering_of`).
fn sort_by(ruby: &Ruby, node: &Node, items: RArray, compare: Value) -> Result<RArray, Error> {
    let (mut sorting, spans) = marked(ruby, node)?;
    let failure = RefCell::new(None);
    let outcome = quietly(|| {
        sorting.sort_by(|left, right| {
            if failure.borrow().is_some() {
                return Ordering::Equal;
            }
            let answer = loudly(|| {
                items
                    .entry::<Value>(isize::try_from(mark(left)).unwrap_or(isize::MAX))
                    .and_then(|left| {
                        let right = items
                            .entry::<Value>(isize::try_from(mark(right)).unwrap_or(isize::MAX))?;
                        let answer = compare.funcall::<_, _, Value>("call", (left, right))?;
                        ordering_of(ruby, answer, left, right)
                    })
            });
            answer.unwrap_or_else(|error| {
                failure.replace(Some(error));
                Ordering::Equal
            })
        });
    });
    sorted(ruby, outcome, failure, &sorting, &spans)
}

/// A key a Ruby block answered for `sort_by_key`, which orders as Ruby's
/// `<=>` orders it, as `Array#sort_by` does, and stashes the first error
/// a comparison raises, answering `Equal` from then on.
struct Key<'a> {
    value: Value,
    failure: &'a RefCell<Option<Error>>,
}

impl Key<'_> {
    fn ordering(&self, other: &Self) -> Ordering {
        if self.failure.borrow().is_some() {
            return Ordering::Equal;
        }
        let answer = loudly(|| {
            self.value
                .funcall::<_, _, Value>("<=>", (other.value,))
                .and_then(|answer| {
                    ordering_of(&Ruby::get_with(self.value), answer, self.value, other.value)
                })
        });
        answer.unwrap_or_else(|error| {
            self.failure.replace(Some(error));
            Ordering::Equal
        })
    }
}

impl PartialEq for Key<'_> {
    fn eq(&self, other: &Self) -> bool {
        self.ordering(other) == Ordering::Equal
    }
}

impl Eq for Key<'_> {}

impl PartialOrd for Key<'_> {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}

impl Ord for Key<'_> {
    fn cmp(&self, other: &Self) -> Ordering {
        self.ordering(other)
    }
}

/// `KdlNode::sort_by_key` (`src/node.rs:745-751`), on a copy of the
/// entries, with `key`, which takes one of `items` and answers a key that
/// orders by `<=>`.
fn sort_by_key(ruby: &Ruby, node: &Node, items: RArray, key: Value) -> Result<RArray, Error> {
    let (mut sorting, spans) = marked(ruby, node)?;
    let failure = RefCell::new(None);
    let outcome = quietly(|| {
        sorting.sort_by_key(|entry| {
            let answer = loudly(|| {
                items
                    .entry::<Value>(isize::try_from(mark(entry)).unwrap_or(isize::MAX))
                    .and_then(|item| key.funcall::<_, _, Value>("call", (item,)))
            });
            let value = answer.unwrap_or_else(|error| {
                if failure.borrow().is_none() {
                    failure.replace(Some(error));
                }
                ruby.qnil().as_value()
            });
            Key {
                value,
                failure: &failure,
            }
        });
    });
    sorted(ruby, outcome, failure, &sorting, &spans)
}

/// Defines the functions on `Native` that edit a node's entries.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("entry_new", function!(entry_new, 1))?;
    native.define_singleton_method("entry_new_prop", function!(entry_new_prop, 2))?;
    native.define_singleton_method("node_push", function!(push, 2))?;
    native.define_singleton_method("node_insert", function!(insert, 3))?;
    native.define_singleton_method("node_remove", function!(remove, 2))?;
    native.define_singleton_method("node_index_set", function!(index_set, 3))?;
    native.define_singleton_method("node_key_set", function!(key_set, 3))?;
    native.define_singleton_method("node_return_retained", function!(return_retained, 2))?;
    native.define_singleton_method("node_sort_by", function!(sort_by, 3))?;
    native.define_singleton_method("node_sort_by_key", function!(sort_by_key, 3))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::cmp::Ordering;
    use std::panic::{self, AssertUnwindSafe};

    use kdl::{KdlEntry, KdlNode, NodeKey};

    use super::{
        insert_refusal, remove_refusal, Refusal, NAMED_UNDER_INDEX, NAME_MISMATCH,
        NOT_A_TOTAL_ORDER,
    };
    use crate::panic_of;

    /// The message of the panic `call` raises.
    fn panic_text(call: impl FnOnce()) -> String {
        let payload = panic::catch_unwind(AssertUnwindSafe(call)).unwrap_err();
        panic_of(&payload).0
    }

    fn text(refusal: Option<Refusal>) -> String {
        match refusal {
            Some(Refusal::Argument(text) | Refusal::Index(text)) => text,
            None => String::new(),
        }
    }

    /// Each refusal is the text the crate's `insert` panics with for the
    /// same input, and an input it takes is not refused.
    #[test]
    fn insert_refuses_what_the_crate_panics_on_with_its_text() {
        let node: KdlNode = "n 1 2 key=3".parse().unwrap();
        let cases = [
            (NodeKey::from("key"), KdlEntry::from(("other", 1))),
            (NodeKey::from(0_usize), KdlEntry::from(("key", 1))),
            (NodeKey::from(3_usize), KdlEntry::from(1)),
        ];
        for (key, entry) in cases {
            let refused = text(insert_refusal(&node, &key, &entry));
            let mut changed = node.clone();
            assert_eq!(panic_text(|| drop(changed.insert(key, entry))), refused);
        }
        assert_eq!(
            text(insert_refusal(
                &node,
                &NodeKey::from("key"),
                &KdlEntry::from(("other", 1))
            )),
            NAME_MISMATCH
        );
        assert_eq!(
            text(insert_refusal(
                &node,
                &NodeKey::from(0_usize),
                &KdlEntry::from(("key", 1))
            )),
            NAMED_UNDER_INDEX
        );
        assert!(insert_refusal(&node, &NodeKey::from(2_usize), &KdlEntry::from(1)).is_none());
        assert!(insert_refusal(&node, &NodeKey::from("new"), &KdlEntry::from(1)).is_none());
    }

    /// The refusal of an index `remove` lacks is its panic's text, and an
    /// index it has is not refused.
    #[test]
    fn remove_refuses_what_the_crate_panics_on_with_its_text() {
        let node: KdlNode = "n 1 2 key=3".parse().unwrap();
        let key = NodeKey::from(2_usize);
        let refused = text(remove_refusal(&node, &key));
        let mut changed = node.clone();
        assert_eq!(panic_text(|| drop(changed.remove(key))), refused);
        assert_eq!(
            refused,
            "removal index (is 2) should be < number of index entries (is 2)"
        );
        assert!(remove_refusal(&node, &NodeKey::from(1_usize)).is_none());
        assert!(remove_refusal(&node, &NodeKey::from("missing")).is_none());
    }

    /// A comparison that is not a total order makes the crate's `sort_by`
    /// panic with std's text for some inputs, which the gem raises as
    /// `ArgumentError`. std's sort finds such an order only sometimes, so
    /// the test tries seeded comparisons until one panics.
    #[test]
    fn a_comparison_that_is_not_a_total_order_panics_with_this_text() {
        let found = (2_u32..300).find_map(|length| {
            (1_u64..40).find_map(|seed| {
                let mut node = KdlNode::new("n");
                for index in 0..length {
                    node.push(i128::from(index));
                }
                let mut state = seed
                    .wrapping_mul(0x9E37_79B9_7F4A_7C15)
                    .wrapping_add(u64::from(length));
                let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
                    node.sort_by(|_, _| {
                        state ^= state << 13;
                        state ^= state >> 7;
                        state ^= state << 17;
                        if state % 2 == 0 {
                            Ordering::Less
                        } else {
                            Ordering::Greater
                        }
                    });
                }));
                outcome.err().map(|payload| panic_of(&payload).0)
            })
        });
        assert_eq!(found.as_deref(), Some(NOT_A_TOTAL_ORDER));
    }
}
