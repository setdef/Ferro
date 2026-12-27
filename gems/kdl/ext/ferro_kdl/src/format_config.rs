// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

use crate::Raise;
use crate::{capture, Panic};
pub use ferro_kdl_core::format_config::Fields;
use kdl::{FormatConfig, FormatConfigBuilder};
use magnus::{function, prelude::*, Error, RModule, Ruby};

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
