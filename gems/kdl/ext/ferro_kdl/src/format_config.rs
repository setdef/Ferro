// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::FormatConfig` and `Native::FormatConfigBuilder`, which hold
//! the fields of kdl's `FormatConfig` and its builder, and the functions
//! on them (kdl 6.7.1 `src/fmt.rs`), and what `autoformat_config` of a
//! document and a node runs.
//!
//! kdl's `FormatConfig<'a>` borrows its `indent`, and is
//! `#[non_exhaustive]`, so no code outside kdl writes one as a struct
//! expression. A native value owns the four fields (`Fields`) and builds
//! the crate's value from them when a call needs it, through the crate's
//! own builder (`src/fmt.rs:37-112`), setting `entry_autoformate_keep`,
//! which the builder has no method for, as an assignment to the public
//! field. Nothing changes a native value once it is made: a writer answers
//! a new one, which Ruby's object replaces its own with, so a frozen one
//! is shareable between Ractors, as `identifier.rs` does for an identifier
//! (`gems/kdl/docs/contributors/design.md`, "Formatting configuration").
//!
//! kdl's `autoformat_config` adds one to `indent_level` for the children of
//! a node (`src/node.rs:319`), which panics where the level is
//! `usize::MAX` in a build that checks overflow, and wraps to zero in one
//! that does not, so `refusal` finds the input first.

use kdl::{FormatConfig, FormatConfigBuilder, KdlDocument, KdlNode};
use magnus::{function, prelude::*, Error, RModule, Ruby};

use crate::{capture, Panic};

/// What kdl panics with, in a build that checks overflow, for the addition
/// of `src/node.rs:319`.
pub const ADD_OVERFLOW: &str = "attempt to add with overflow";

/// The four public fields of a `FormatConfig` (`src/fmt.rs:7-21`), owned.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Fields {
    indent_level: usize,
    indent: String,
    no_comments: bool,
    entry_autoformate_keep: bool,
}

impl Fields {
    /// The fields of `config`.
    fn of(config: &FormatConfig<'_>) -> Self {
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
    fn builder(&self) -> FormatConfigBuilder<'_> {
        FormatConfig::builder()
            .indent_level(self.indent_level)
            .indent(&self.indent)
            .no_comments(self.no_comments)
    }

    /// kdl's `FormatConfig` with these fields.
    fn config(&self) -> FormatConfig<'_> {
        let mut config = self.builder().build();
        config.entry_autoformate_keep = self.entry_autoformate_keep;
        config
    }

    /// The text kdl panics with, where `autoformat_config` of a value that
    /// nests `nest` levels of nodes with children would panic or wrap. A
    /// node with children formats them at one more than its own level
    /// (`src/node.rs:319`), so the deepest is formatted at `indent_level`
    /// plus `nest` minus one, and adds one to it.
    fn refusal(&self, nest: usize) -> Option<&'static str> {
        self.indent_level
            .checked_add(nest)
            .is_none()
            .then_some(ADD_OVERFLOW)
    }

    /// `KdlDocument::autoformat_config` (`src/document.rs:253`), unless
    /// `refusal` finds the input first.
    pub fn format_document(&self, document: &mut KdlDocument) -> Result<(), &'static str> {
        if let Some(refused) = self.refusal(document_nest(document)) {
            return Err(refused);
        }
        document.autoformat_config(&self.config());
        Ok(())
    }

    /// `KdlNode::autoformat_config` (`src/node.rs:277`), unless `refusal`
    /// finds the input first.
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

/// A `FormatConfig`: kdl's value, owned. kdl's is `Send` and `Sync`, so a
/// frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::FormatConfig",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Config(pub Fields);

/// A `FormatConfigBuilder`: the fields its `FormatConfig` holds.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::FormatConfigBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Builder(Fields);

/// Fails to compile if kdl's config or builder stops being `Send` and
/// `Sync`, which `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<FormatConfig<'static>>();
const _: () = assert_send_and_sync::<FormatConfigBuilder<'static>>();

/// Raises a caught panic as the gem's base `Error`.
fn raised<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic.into_error(ruby))
}

/// Runs a call into kdl, raising a caught panic as the gem's base `Error`.
fn guarded<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    raised(ruby, capture(call))
}

/// `FormatConfig`'s `Default` (`src/fmt.rs:23-28`).
fn config_default(ruby: &Ruby) -> Result<Config, Error> {
    guarded(ruby, || Config(Fields::of(&FormatConfig::default())))
}

/// A `FormatConfig` with these four fields, which a writer answers.
fn config_new(
    ruby: &Ruby,
    indent_level: usize,
    indent: String,
    no_comments: bool,
    entry_autoformate_keep: bool,
) -> Result<Config, Error> {
    guarded(ruby, || {
        Config(Fields {
            indent_level,
            indent,
            no_comments,
            entry_autoformate_keep,
        })
    })
}

/// The four fields (`src/fmt.rs:7-21`).
fn config_fields(ruby: &Ruby, config: &Config) -> Result<(usize, String, bool, bool), Error> {
    guarded(ruby, || {
        let fields = &config.0;
        (
            fields.indent_level,
            fields.indent.clone(),
            fields.no_comments,
            fields.entry_autoformate_keep,
        )
    })
}

/// `FormatConfig`'s derived `Debug` (`src/fmt.rs:6`).
fn config_debug(ruby: &Ruby, config: &Config) -> Result<String, Error> {
    guarded(ruby, || format!("{:?}", config.0.config()))
}

/// `FormatConfigBuilder::new` (`src/fmt.rs:44-52`).
fn builder_new(ruby: &Ruby) -> Result<Builder, Error> {
    guarded(ruby, || {
        Builder(Fields::of(&FormatConfigBuilder::new().build()))
    })
}

/// `FormatConfigBuilder`'s derived `Default` (`src/fmt.rs:40`).
fn builder_default(ruby: &Ruby) -> Result<Builder, Error> {
    guarded(ruby, || {
        Builder(Fields::of(&FormatConfigBuilder::default().build()))
    })
}

/// `FormatConfigBuilder`'s derived `Debug` (`src/fmt.rs:40`).
fn builder_debug(ruby: &Ruby, builder: &Builder) -> Result<String, Error> {
    guarded(ruby, || format!("{:?}", builder.0.builder()))
}

/// The builder that the crate's own method `advance` makes of the builder
/// holding `builder`'s fields, since each takes `self` and answers one.
fn step(
    ruby: &Ruby,
    builder: &Builder,
    advance: impl FnOnce(FormatConfigBuilder<'_>) -> Fields,
) -> Result<Builder, Error> {
    guarded(ruby, || Builder(advance(builder.0.builder())))
}

/// `maybe_indent_level` (`src/fmt.rs:54-62`).
fn builder_maybe_indent_level(
    ruby: &Ruby,
    builder: &Builder,
    indent_level: Option<usize>,
) -> Result<Builder, Error> {
    step(ruby, builder, |kdl| {
        Fields::of(&kdl.maybe_indent_level(indent_level).build())
    })
}

/// `indent_level` (`src/fmt.rs:64-70`).
fn builder_indent_level(
    ruby: &Ruby,
    builder: &Builder,
    indent_level: usize,
) -> Result<Builder, Error> {
    step(ruby, builder, |kdl| {
        Fields::of(&kdl.indent_level(indent_level).build())
    })
}

/// `maybe_indent` (`src/fmt.rs:72-84`).
fn builder_maybe_indent(
    ruby: &Ruby,
    builder: &Builder,
    indent: Option<String>,
) -> Result<Builder, Error> {
    step(ruby, builder, move |kdl| {
        Fields::of(&kdl.maybe_indent(indent.as_deref()).build())
    })
}

/// `indent` (`src/fmt.rs:86-90`).
fn builder_indent(ruby: &Ruby, builder: &Builder, indent: String) -> Result<Builder, Error> {
    step(ruby, builder, move |kdl| {
        Fields::of(&kdl.indent(&indent).build())
    })
}

/// `maybe_no_comments` (`src/fmt.rs:92-99`).
fn builder_maybe_no_comments(
    ruby: &Ruby,
    builder: &Builder,
    no_comments: Option<bool>,
) -> Result<Builder, Error> {
    step(ruby, builder, |kdl| {
        Fields::of(&kdl.maybe_no_comments(no_comments).build())
    })
}

/// `no_comments` (`src/fmt.rs:101-106`).
fn builder_no_comments(
    ruby: &Ruby,
    builder: &Builder,
    no_comments: bool,
) -> Result<Builder, Error> {
    step(ruby, builder, |kdl| {
        Fields::of(&kdl.no_comments(no_comments).build())
    })
}

/// `build` (`src/fmt.rs:108-111`).
fn builder_build(ruby: &Ruby, builder: &Builder) -> Result<Config, Error> {
    guarded(ruby, || Config(Fields::of(&builder.0.builder().build())))
}

/// Defines `Native::FormatConfig`, `Native::FormatConfigBuilder`, and their
/// functions on `Native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby never allocates either: the functions below make them.
    native
        .define_class("FormatConfig", ruby.class_object())?
        .undef_default_alloc_func();
    native
        .define_class("FormatConfigBuilder", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <Config as magnus::TypedData>::class(ruby);
    let _ = <Builder as magnus::TypedData>::class(ruby);
    native.define_singleton_method("format_config_default", function!(config_default, 0))?;
    native.define_singleton_method("format_config_new", function!(config_new, 4))?;
    native.define_singleton_method("format_config_fields", function!(config_fields, 1))?;
    native.define_singleton_method("format_config_debug", function!(config_debug, 1))?;
    native.define_singleton_method("format_config_builder_new", function!(builder_new, 0))?;
    native.define_singleton_method(
        "format_config_builder_default",
        function!(builder_default, 0),
    )?;
    native.define_singleton_method("format_config_builder_debug", function!(builder_debug, 1))?;
    native.define_singleton_method(
        "format_config_builder_maybe_indent_level",
        function!(builder_maybe_indent_level, 2),
    )?;
    native.define_singleton_method(
        "format_config_builder_indent_level",
        function!(builder_indent_level, 2),
    )?;
    native.define_singleton_method(
        "format_config_builder_maybe_indent",
        function!(builder_maybe_indent, 2),
    )?;
    native.define_singleton_method("format_config_builder_indent", function!(builder_indent, 2))?;
    native.define_singleton_method(
        "format_config_builder_maybe_no_comments",
        function!(builder_maybe_no_comments, 2),
    )?;
    native.define_singleton_method(
        "format_config_builder_no_comments",
        function!(builder_no_comments, 2),
    )?;
    native.define_singleton_method("format_config_builder_build", function!(builder_build, 1))?;
    Ok(())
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
