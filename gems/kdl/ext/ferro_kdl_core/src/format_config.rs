// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl's formatting configuration (kdl 6.7.1 `src/fmt.rs`), and what
//! `autoformat_config` of a document and a node runs.
//!
//! kdl's `FormatConfig<'a>` borrows its `indent`, and is
//! `#[non_exhaustive]`, so no code outside kdl writes one as a struct
//! expression. `Fields` owns the four fields and builds the crate's value
//! from them when a call needs it, through the crate's own builder
//! (`src/fmt.rs:37-112`), setting `entry_autoformate_keep`, which the builder
//! has no method for, as an assignment to the public field.
//!
//! kdl's `autoformat_config` adds one to `indent_level` for the children of
//! a node (`src/node.rs:319`), which panics where the level is `usize::MAX`
//! in a build that checks overflow, and wraps to zero in one that does not,
//! so `refusal` finds the input first.

use kdl::{FormatConfig, FormatConfigBuilder, KdlDocument, KdlNode};

/// What kdl panics with, in a build that checks overflow, for the addition
/// of `src/node.rs:319`.
const ADD_OVERFLOW: &str = "attempt to add with overflow";

/// The four public fields of a `FormatConfig` (`src/fmt.rs:7-21`), owned.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fields {
    pub indent_level: usize,
    pub indent: String,
    pub no_comments: bool,
    pub entry_autoformate_keep: bool,
}

impl Fields {
    /// The fields of `config`.
    #[must_use]
    pub fn of(config: &FormatConfig<'_>) -> Self {
        Self {
            indent_level: config.indent_level,
            indent: config.indent.to_owned(),
            no_comments: config.no_comments,
            entry_autoformate_keep: config.entry_autoformate_keep,
        }
    }

    /// kdl's builder holding these fields. The builder has no method for
    /// `entry_autoformate_keep`, so what a builder holds keeps its
    /// default, `false`, which `of` takes from the crate's own builder.
    #[must_use]
    pub fn builder(&self) -> FormatConfigBuilder<'_> {
        FormatConfig::builder()
            .indent_level(self.indent_level)
            .indent(&self.indent)
            .no_comments(self.no_comments)
    }

    /// kdl's `FormatConfig` with these fields.
    #[must_use]
    pub fn config(&self) -> FormatConfig<'_> {
        let mut config = self.builder().build();
        config.entry_autoformate_keep = self.entry_autoformate_keep;
        config
    }

    /// The text kdl panics with, where `autoformat_config` of a value that
    /// nests `nest` levels of nodes with children would panic or wrap. A
    /// node with children formats them at one more than its own level
    /// (`src/node.rs:319`), so the deepest is formatted at `indent_level`
    /// plus `nest` minus one, and adds one to it.
    #[must_use]
    pub fn refusal(&self, nest: usize) -> Option<&'static str> {
        self.indent_level
            .checked_add(nest)
            .is_none()
            .then_some(ADD_OVERFLOW)
    }

    /// `KdlDocument::autoformat_config` (`src/document.rs:253`), unless
    /// `refusal` finds the input first.
    ///
    /// # Errors
    ///
    /// The text kdl panics with, for a level `autoformat_config` would overflow.
    pub fn format_document(&self, document: &mut KdlDocument) -> Result<(), &'static str> {
        if let Some(refused) = self.refusal(document_nest(document)) {
            return Err(refused);
        }
        document.autoformat_config(&self.config());
        Ok(())
    }

    /// `KdlNode::autoformat_config` (`src/node.rs:277`), unless `refusal`
    /// finds the input first.
    ///
    /// # Errors
    ///
    /// The text kdl panics with, for a level `autoformat_config` would overflow.
    pub fn format_node(&self, node: &mut KdlNode) -> Result<(), &'static str> {
        if let Some(refused) = self.refusal(node_nest(node)) {
            return Err(refused);
        }
        node.autoformat_config(&self.config());
        Ok(())
    }
}

/// The most levels of nodes with children that nest in `document`: a path
/// down through nodes, each with children, counts one for each node.
fn document_nest(document: &KdlDocument) -> usize {
    document.nodes().iter().map(node_nest).max().unwrap_or(0)
}

/// The levels of nodes with children `node` nests, itself counted where it
/// has children, empty ones too (`src/node.rs:318`).
fn node_nest(node: &KdlNode) -> usize {
    node.children()
        .map_or(0, |children| 1 + document_nest(children))
}

#[cfg(test)]
mod tests {
    use kdl::{FormatConfig, KdlDocument, KdlNode};

    use super::{document_nest, Fields, ADD_OVERFLOW};
    use crate::{capture, Panic};

    fn fields(indent_level: usize, indent: &str) -> Fields {
        Fields {
            indent_level,
            indent: indent.to_owned(),
            no_comments: false,
            entry_autoformate_keep: false,
        }
    }

    /// The crate's own `builder` test (`src/fmt.rs:157-174`), through the
    /// fields the gem holds and the crate's builder.
    #[test]
    fn the_crates_builder_test() {
        let held = Fields {
            indent_level: 12,
            indent: " \t".to_owned(),
            no_comments: true,
            entry_autoformate_keep: false,
        };
        let built = FormatConfig::builder()
            .indent_level(12)
            .indent(" \t")
            .no_comments(true)
            .build();

        assert_eq!(Fields::of(&built), held);
        assert!(matches!(
            held.config(),
            FormatConfig {
                indent_level: 12,
                indent: " \t",
                no_comments: true,
                entry_autoformate_keep: false,
                ..
            }
        ));
    }

    /// The default is what the crate documents (`src/fmt.rs:7-21`).
    #[test]
    fn the_default_is_the_crates() {
        assert_eq!(Fields::of(&FormatConfig::default()), fields(0, "    "));
    }

    /// The text of kdl's panic for an addition that overflows, in a build
    /// that checks overflow (a test build does), which `refusal` copies:
    /// `autoformat_config` of a node that has no format, so no loop repeats
    /// the indent first, and children, at the largest level
    /// (`src/node.rs:319`).
    #[cfg(debug_assertions)]
    #[test]
    fn kdl_panics_with_the_text_the_refusal_copies() {
        let mut node = KdlNode::new("a");
        node.set_children(KdlDocument::new());
        node.clear_format();
        let config = FormatConfig::builder().indent_level(usize::MAX).build();

        let outcome = capture(|| node.autoformat_config(&config));

        assert_eq!(outcome, Err(Panic(ADD_OVERFLOW.to_owned())));
    }

    /// The refusal is where kdl adds one to `usize::MAX`: with `nest`
    /// nested nodes that have children, the deepest is formatted at
    /// `indent_level + nest - 1`. Where the refusal lets a level through,
    /// kdl finishes, since no node has a format to repeat the indent for.
    #[cfg(debug_assertions)]
    #[test]
    fn the_refusal_is_where_kdl_panics_and_nowhere_else() {
        for nest in 1..=3_usize {
            let mut document: KdlDocument =
                ("a {".repeat(nest) + &"}".repeat(nest)).parse().unwrap();
            document.clear_format_recursive();
            assert_eq!(document_nest(&document), nest);
            for level in [
                usize::MAX - nest - 1,
                usize::MAX - nest,
                usize::MAX - nest + 1,
                usize::MAX,
            ] {
                let held = fields(level, "");
                let refused = held.refusal(nest).is_some();
                let mut copy = document.clone();
                let outcome = capture(|| copy.autoformat_config(&held.config()));

                assert_eq!(refused, outcome.is_err(), "nest {nest}, level {level}");
                if refused {
                    assert_eq!(outcome, Err(Panic(ADD_OVERFLOW.to_owned())));
                }
            }
        }
    }

    /// A refused value is left as it was, and a node without children
    /// needs no addition.
    #[test]
    fn a_refused_value_is_left_as_it_was() {
        let mut document: KdlDocument = "a { b }".parse().unwrap();
        let before = document.to_string();

        assert_eq!(
            fields(usize::MAX, "").format_document(&mut document),
            Err(ADD_OVERFLOW)
        );
        assert_eq!(document.to_string(), before);
        let mut node: KdlNode = "a { b }".parse().unwrap();
        assert_eq!(
            fields(usize::MAX, "").format_node(&mut node),
            Err(ADD_OVERFLOW)
        );
        assert_eq!(node.to_string(), "a { b }");
        let mut leaf: KdlNode = "a b".parse().unwrap();
        leaf.clear_format();
        assert_eq!(fields(usize::MAX, "").format_node(&mut leaf), Ok(()));
    }
}
