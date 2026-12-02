// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::markdown` (usage-lib 7.5.0 `src/docs/markdown/`): a spec's
//! reference in Markdown (`doc/contributors/design/gems/usage_lib.md`,
//! "Markdown and man pages").
//!
//! `MarkdownRenderer` owns its spec, and each `with_` method takes the
//! renderer and answers the changed one. The Ruby object holds the
//! renderer behind a lock, and a `with_` method replaces it with the one
//! Rust's method answers for a copy, so a panic leaves the old one whole.
//! Rendering takes `&self`, so a renderer renders any number of times.
//! A render runs Tera templates, a custom one or a spec's
//! `source_code_link_template` among them, which can loop for as long as
//! they like, so it runs on a copy of the renderer without the GVL, and
//! other threads run meanwhile (`gvl.rs`). It calls no Ruby code. The rest
//! runs no template and holds the GVL.

use std::sync::{Mutex, MutexGuard, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RModule, RString, Ruby,
    TryConvert, Value,
};
use usage::docs::markdown::{MarkdownRenderer, MarkdownTemplate, MarkdownTheme};

use crate::failure::classify;
use crate::read::{arg_of, command_of, flag_of, spec_of};
use crate::{gvl, on, settle};

/// `Ferro::UsageLib::Docs::Markdown::MarkdownRenderer`, holding usage's
/// renderer. A frozen one is shareable: the renderer is `Sync`, and only
/// its `with_` methods, which Ruby refuses on a frozen object, change it.
#[magnus::wrap(
    class = "Ferro::UsageLib::Docs::Markdown::MarkdownRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RMarkdown(Mutex<MarkdownRenderer>);

/// What Ruby allocates for `dup`, `clone`, and another Ractor's copy, and
/// `initialize_copy` then replaces: a renderer of an empty spec, a value
/// usage can make, so no object ever holds none.
impl Default for RMarkdown {
    fn default() -> Self {
        Self(Mutex::new(MarkdownRenderer::new(usage::Spec::default())))
    }
}

impl RMarkdown {
    /// The renderer as it is now. No code panics while holding the lock,
    /// and a render works on a copy, so a poisoned lock holds a whole
    /// renderer.
    fn lock(&self) -> MutexGuard<'_, MarkdownRenderer> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Replaces the renderer with what `change` answers for a copy of it.
    fn change(&self, change: impl FnOnce(MarkdownRenderer) -> MarkdownRenderer) {
        let mut renderer = self.lock();
        let changed = change(renderer.clone());
        *renderer = changed;
    }
}

/// The `MarkdownTemplate` variant named `name`.
fn template(ruby: &Ruby, name: &str) -> Result<MarkdownTemplate, Error> {
    Ok(match name {
        "Spec" => MarkdownTemplate::Spec,
        "Index" => MarkdownTemplate::Index,
        "Command" => MarkdownTemplate::Command,
        "Argument" => MarkdownTemplate::Argument,
        "Flag" => MarkdownTemplate::Flag,
        "Config" => MarkdownTemplate::Config,
        _ => return Err(no_variant(ruby, "MarkdownTemplate", name)),
    })
}

/// The `MarkdownTheme` variant named `name`.
fn theme(ruby: &Ruby, name: &str) -> Result<MarkdownTheme, Error> {
    Ok(match name {
        "Compact" => MarkdownTheme::Compact,
        "Detailed" => MarkdownTheme::Detailed,
        _ => return Err(no_variant(ruby, "MarkdownTheme", name)),
    })
}

fn no_variant(ruby: &Ruby, enum_name: &str, name: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("{enum_name} has no variant {name}"),
    )
}

/// `MarkdownRenderer::new` (`src/docs/markdown/renderer.rs:143-156`), with
/// a copy of the spec, as Rust's takes the spec by value.
fn new(ruby: &Ruby, spec: Value) -> Result<RMarkdown, Error> {
    let spec = spec_of(ruby, spec)?;
    on(ruby, move || {
        RMarkdown(Mutex::new(MarkdownRenderer::new((*spec).clone())))
    })
}

/// `initialize_copy`: Ruby's `dup` and `clone`, and Ruby 4.0's copy for another
/// Ractor, copy the renderer, as usage's `Clone` does
/// (`doc/contributors/design/gems/usage_lib.md`, "Ractors").
fn initialize_copy(ruby: &Ruby, rb_self: Obj<RMarkdown>, other: Value) -> Result<(), Error> {
    rb_self.check_frozen()?;
    let other = <&RMarkdown>::try_convert(other)?;
    let copy = on(ruby, || other.lock().clone())?;
    *rb_self.lock() = copy;
    Ok(())
}

/// The derived `Debug` (`src/docs/markdown/renderer.rs:114`).
fn debug(ruby: &Ruby, rb_self: &RMarkdown) -> Result<String, Error> {
    on(ruby, || format!("{:?}", *rb_self.lock()))
}

fn with_header_level(ruby: &Ruby, rb_self: &RMarkdown, level: usize) -> Result<(), Error> {
    on(ruby, || {
        rb_self.change(|renderer| renderer.with_header_level(level));
    })
}

fn with_multi(ruby: &Ruby, rb_self: &RMarkdown, index: bool) -> Result<(), Error> {
    on(ruby, || {
        rb_self.change(|renderer| renderer.with_multi(index));
    })
}

fn with_url_prefix(ruby: &Ruby, rb_self: &RMarkdown, prefix: String) -> Result<(), Error> {
    on(ruby, move || {
        rb_self.change(|renderer| renderer.with_url_prefix(prefix));
    })
}

fn with_html_encode(ruby: &Ruby, rb_self: &RMarkdown, encode: bool) -> Result<(), Error> {
    on(ruby, || {
        rb_self.change(|renderer| renderer.with_html_encode(encode));
    })
}

fn with_link_extension(ruby: &Ruby, rb_self: &RMarkdown, extension: String) -> Result<(), Error> {
    on(ruby, move || {
        rb_self.change(|renderer| renderer.with_link_extension(extension));
    })
}

fn with_indented_blocks_to_code_fences(
    ruby: &Ruby,
    rb_self: &RMarkdown,
    fences: bool,
) -> Result<(), Error> {
    on(ruby, || {
        rb_self.change(|renderer| renderer.with_indented_blocks_to_code_fences(fences));
    })
}

fn with_replace_pre_with_code_fences(
    ruby: &Ruby,
    rb_self: &RMarkdown,
    fences: bool,
) -> Result<(), Error> {
    on(ruby, || {
        rb_self.change(|renderer| renderer.with_replace_pre_with_code_fences(fences));
    })
}

fn with_theme(ruby: &Ruby, rb_self: &RMarkdown, name: RString) -> Result<(), Error> {
    let theme = theme(ruby, &name.to_string()?)?;
    on(ruby, || {
        rb_self.change(|renderer| renderer.with_theme(theme));
    })
}

fn with_template(
    ruby: &Ruby,
    rb_self: &RMarkdown,
    name: RString,
    source: String,
) -> Result<(), Error> {
    let template = template(ruby, &name.to_string()?)?;
    on(ruby, move || {
        rb_self.change(|renderer| renderer.with_template(template, source));
    })
}

/// `config_page` (`src/docs/markdown/renderer.rs:196-198`).
fn config_page(ruby: &Ruby, rb_self: &RMarkdown) -> Result<String, Error> {
    on(ruby, || rb_self.lock().config_page().to_owned())
}

/// `config_page_collision` (`src/docs/markdown/renderer.rs:204-212`).
fn config_page_collision(ruby: &Ruby, rb_self: &RMarkdown) -> Result<Option<String>, Error> {
    on(ruby, || {
        rb_self.lock().config_page_collision().map(str::to_owned)
    })
}

/// One of the `render_` methods' answers, as Ruby settles it. The render
/// runs on a copy of the renderer, taken under the lock, without the GVL,
/// so neither a long template nor a writer waiting for the lock holds up
/// Ruby's other threads.
fn rendered(
    ruby: &Ruby,
    rb_self: &RMarkdown,
    render: impl FnOnce(&MarkdownRenderer) -> Result<String, usage::error::UsageErr>,
) -> Result<RArray, Error> {
    let renderer = on(ruby, || rb_self.lock().clone())?;
    let page = gvl::released(ruby, move || {
        render(&renderer).map_err(|error| classify(&error))
    })?;
    settle(ruby, page, |ruby, page| Ok(ruby.str_new(&page).as_value()))
}

/// `render_spec` (`src/docs/markdown/spec.rs:13-22`).
fn render_spec(ruby: &Ruby, rb_self: &RMarkdown) -> Result<RArray, Error> {
    rendered(ruby, rb_self, MarkdownRenderer::render_spec)
}

/// `render_index` (`src/docs/markdown/spec.rs:24-41`).
fn render_index(ruby: &Ruby, rb_self: &RMarkdown) -> Result<RArray, Error> {
    rendered(ruby, rb_self, MarkdownRenderer::render_index)
}

/// `render_config` (`src/docs/markdown/config.rs:9-18`).
fn render_config(ruby: &Ruby, rb_self: &RMarkdown) -> Result<RArray, Error> {
    rendered(ruby, rb_self, MarkdownRenderer::render_config)
}

/// `render_cmd` (`src/docs/markdown/cmd.rs:6-28`).
fn render_cmd(ruby: &Ruby, rb_self: &RMarkdown, cmd: Value) -> Result<RArray, Error> {
    let cmd = command_of(ruby, cmd)?;
    rendered(ruby, rb_self, |renderer| renderer.render_cmd(&cmd))
}

/// `render_arg` (`src/docs/markdown/arg.rs:6-10`).
fn render_arg(ruby: &Ruby, rb_self: &RMarkdown, arg: Value) -> Result<RArray, Error> {
    let arg = arg_of(ruby, arg)?;
    rendered(ruby, rb_self, |renderer| renderer.render_arg(&arg))
}

/// `render_flag` (`src/docs/markdown/flag.rs:6-10`).
fn render_flag(ruby: &Ruby, rb_self: &RMarkdown, flag: Value) -> Result<RArray, Error> {
    let flag = flag_of(ruby, flag)?;
    rendered(ruby, rb_self, |renderer| renderer.render_flag(&flag))
}

/// `MarkdownTemplate`'s and `MarkdownTheme`'s derived `Debug`, and the
/// theme's `Default` (`src/docs/markdown/renderer.rs:14-38`).
fn template_debug(ruby: &Ruby, name: RString) -> Result<String, Error> {
    let value = template(ruby, &name.to_string()?)?;
    on(ruby, move || format!("{value:?}"))
}

fn theme_debug(ruby: &Ruby, name: RString) -> Result<String, Error> {
    let value = theme(ruby, &name.to_string()?)?;
    on(ruby, move || format!("{value:?}"))
}

fn theme_default(ruby: &Ruby) -> Result<String, Error> {
    on(ruby, || format!("{:?}", MarkdownTheme::default()))
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    let class = usage
        .define_module("Docs")?
        .define_module("Markdown")?
        .define_class("MarkdownRenderer", ruby.class_object())?;
    class.define_alloc_func::<RMarkdown>();
    class.define_private_method("initialize_copy", method!(initialize_copy, 1))?;
    native.define_singleton_method("markdown_new", function!(new, 1))?;
    native.define_singleton_method("markdown_debug", function!(debug, 1))?;
    native.define_singleton_method(
        "markdown_with_header_level",
        function!(with_header_level, 2),
    )?;
    native.define_singleton_method("markdown_with_multi", function!(with_multi, 2))?;
    native.define_singleton_method("markdown_with_url_prefix", function!(with_url_prefix, 2))?;
    native.define_singleton_method("markdown_with_html_encode", function!(with_html_encode, 2))?;
    native.define_singleton_method(
        "markdown_with_link_extension",
        function!(with_link_extension, 2),
    )?;
    native.define_singleton_method(
        "markdown_with_indented_blocks_to_code_fences",
        function!(with_indented_blocks_to_code_fences, 2),
    )?;
    native.define_singleton_method(
        "markdown_with_replace_pre_with_code_fences",
        function!(with_replace_pre_with_code_fences, 2),
    )?;
    native.define_singleton_method("markdown_with_theme", function!(with_theme, 2))?;
    native.define_singleton_method("markdown_with_template", function!(with_template, 3))?;
    native.define_singleton_method("markdown_config_page", function!(config_page, 1))?;
    native.define_singleton_method(
        "markdown_config_page_collision",
        function!(config_page_collision, 1),
    )?;
    native.define_singleton_method("markdown_render_spec", function!(render_spec, 1))?;
    native.define_singleton_method("markdown_render_index", function!(render_index, 1))?;
    native.define_singleton_method("markdown_render_config", function!(render_config, 1))?;
    native.define_singleton_method("markdown_render_cmd", function!(render_cmd, 2))?;
    native.define_singleton_method("markdown_render_arg", function!(render_arg, 2))?;
    native.define_singleton_method("markdown_render_flag", function!(render_flag, 2))?;
    native.define_singleton_method("markdown_template_debug", function!(template_debug, 1))?;
    native.define_singleton_method("markdown_theme_debug", function!(theme_debug, 1))?;
    native.define_singleton_method("markdown_theme_default", function!(theme_default, 0))?;
    Ok(())
}
