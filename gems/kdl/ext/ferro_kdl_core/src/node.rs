// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl's parsers for a node, and the `Debug` texts of its mutable iterators
//! (kdl 6.7.1 `src/node.rs`).

use kdl::{KdlError, KdlNode};

/// # Errors
///
/// kdl's `KdlError` for text that is not a node.
pub fn parse_text(text: &str) -> Result<KdlNode, KdlError> {
    KdlNode::parse(text)
}

/// # Errors
///
/// kdl's `KdlError` for text that is not a node.
pub fn from_str_text(text: &str) -> Result<KdlNode, KdlError> {
    text.parse()
}

/// `KdlNode::parse_v1` (`src/node.rs:351-356`).
///
/// # Errors
///
/// kdl's `KdlError` for text that is not a KDL 1 node.
#[cfg(feature = "v1")]
pub fn parse_v1_text(text: &str) -> Result<KdlNode, KdlError> {
    KdlNode::parse_v1(text)
}

/// The derived `Debug` text of `KdlNode::iter_mut`'s `EntryIterMut`
/// (`src/node.rs:493-502`, `:533-536`) over `kdl`'s entries, advanced past
/// `taken`.
///
/// The crate's iterator borrows a node mutably, so it runs over a node of
/// its own that holds a copy of the entries, which are all the text shows.
#[must_use]
pub fn entry_iter_mut_text(kdl: &KdlNode, taken: usize) -> String {
    let mut holder = KdlNode::new(kdl.name().clone());
    *holder.entries_mut() = kdl.entries().to_vec();
    let mut iter = holder.iter_mut();
    if let Some(skipped) = taken.checked_sub(1) {
        iter.nth(skipped);
    }
    format!("{iter:?}")
}

/// The text of a mutable iterator over children.
///
/// The derived `Debug` text of `KdlNode::iter_children_mut`'s
/// `ChildrenIterMut` (`src/node.rs:515-524`, `:544-548`) over `kdl`'s
/// children, advanced past `taken`, over a node of its own that holds a
/// copy of the children, as `entry_iter_mut_text` does for the entries.
#[must_use]
pub fn children_iter_mut_text(kdl: &KdlNode, taken: usize) -> String {
    let mut holder = KdlNode::new(kdl.name().clone());
    *holder.children_mut() = kdl.children().cloned();
    let mut iter = holder.iter_children_mut();
    if let Some(skipped) = taken.checked_sub(1) {
        iter.nth(skipped);
    }
    format!("{iter:?}")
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
