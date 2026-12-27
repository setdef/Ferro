// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The inputs the entry methods panic on.
//!
//! The inputs on which the methods that add, remove, and sort a node's
//! entries panic (kdl 6.7.1 `src/node.rs:573-752`, `:789-810`), found before
//! the call, or known by the panic's text
//! (`gems/kdl/docs/contributors/design.md`, "Panics").

use kdl::{KdlEntry, KdlNode, NodeKey};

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
pub enum Refusal {
    /// A name that does not fit: `ArgumentError`.
    Argument(String),
    /// An index the node has not: `IndexError`.
    Index(String),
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
#[must_use]
pub fn insert_refusal(node: &KdlNode, key: &NodeKey, entry: &KdlEntry) -> Option<Refusal> {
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
#[must_use]
pub fn remove_refusal(node: &KdlNode, key: &NodeKey) -> Option<Refusal> {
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
