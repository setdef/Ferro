// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::manpage` (usage-lib 7.5.0
//! `src/docs/manpage/renderer.rs:6-36`): a spec's Unix man page, in roff
//! (`doc/contributors/design/gems/usage_lib.md`, "Markdown and man pages"). The
//! Ruby object holds the renderer as `markdown.rs` holds its own.

use std::sync::{Mutex, MutexGuard, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, TryConvert, Value,
};
use usage::docs::manpage::ManpageRenderer;

use crate::failure::classify;
use crate::read::spec_of;
use crate::{on, settle};

/// `Ferro::UsageLib::Docs::Manpage::ManpageRenderer`, holding usage's
/// renderer; shareable when frozen, as `RMarkdown` is.
#[magnus::wrap(
    class = "Ferro::UsageLib::Docs::Manpage::ManpageRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RManpage(Mutex<ManpageRenderer>);

/// What Ruby allocates for `dup`, `clone`, and another Ractor's copy, and
/// `initialize_copy` then replaces: a renderer of an empty spec, a value
/// usage can make, so no object ever holds none.
impl Default for RManpage {
    fn default() -> Self {
        Self(Mutex::new(ManpageRenderer::new(usage::Spec::default())))
    }
}

impl RManpage {
    /// The renderer as it is now. Nothing panics while holding the lock
    /// that could leave a renderer half changed: `with_section` sets one
    /// number, and rendering changes nothing.
    fn lock(&self) -> MutexGuard<'_, ManpageRenderer> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// `ManpageRenderer::new` (`src/docs/manpage/renderer.rs:14-20`), with a
/// copy of the spec, as Rust's takes the spec by value.
fn new(ruby: &Ruby, spec: Value) -> Result<RManpage, Error> {
    let spec = spec_of(ruby, spec)?;
    on(ruby, move || {
        RManpage(Mutex::new(ManpageRenderer::new((*spec).clone())))
    })
}

/// `initialize_copy`: Ruby's `dup` and `clone`, and Ruby 4.0's copy for another
/// Ractor, copy the renderer, as usage's `Clone` does
/// (`doc/contributors/design/gems/usage_lib.md`, "Ractors").
fn initialize_copy(ruby: &Ruby, rb_self: Obj<RManpage>, other: Value) -> Result<(), Error> {
    rb_self.check_frozen()?;
    let other = <&RManpage>::try_convert(other)?;
    let copy = on(ruby, || other.lock().clone())?;
    *rb_self.lock() = copy;
    Ok(())
}

/// The derived `Debug` (`src/docs/manpage/renderer.rs:7`).
fn debug(ruby: &Ruby, rb_self: &RManpage) -> Result<String, Error> {
    on(ruby, || format!("{:?}", *rb_self.lock()))
}

/// `with_section` (`src/docs/manpage/renderer.rs:22-32`).
fn with_section(ruby: &Ruby, rb_self: &RManpage, section: u8) -> Result<(), Error> {
    on(ruby, || {
        let mut renderer = rb_self.lock();
        let changed = renderer.clone().with_section(section);
        *renderer = changed;
    })
}

/// `render` (`src/docs/manpage/renderer.rs:34-36`).
fn render(ruby: &Ruby, rb_self: &RManpage) -> Result<RArray, Error> {
    let page = on(ruby, || {
        rb_self.lock().render().map_err(|error| classify(&error))
    })?;
    settle(ruby, page, |ruby, page| Ok(ruby.str_new(&page).as_value()))
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    let class = usage
        .define_module("Docs")?
        .define_module("Manpage")?
        .define_class("ManpageRenderer", ruby.class_object())?;
    class.define_alloc_func::<RManpage>();
    class.define_private_method("initialize_copy", method!(initialize_copy, 1))?;
    native.define_singleton_method("manpage_new", function!(new, 1))?;
    native.define_singleton_method("manpage_debug", function!(debug, 1))?;
    native.define_singleton_method("manpage_with_section", function!(with_section, 2))?;
    native.define_singleton_method("manpage_render", function!(render, 1))?;
    Ok(())
}
