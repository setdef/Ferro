// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::manpage` (usage-lib 7.4.1 `src/docs/manpage/renderer.rs:6-36`):
//! a spec's Unix man page, in roff (plan 026, decision 11). The Ruby
//! object holds the renderer as `markdown.rs` holds its own.

use std::sync::{Mutex, MutexGuard, PoisonError};

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};
use usage::docs::manpage::ManpageRenderer;

use crate::failure::classify;
use crate::read::spec_of;
use crate::{on, settle};

/// `Ferro::Usage::Docs::Manpage::ManpageRenderer`, holding usage's
/// renderer; shareable when frozen, as `RMarkdown` is.
#[magnus::wrap(
    class = "Ferro::Usage::Docs::Manpage::ManpageRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RManpage(Mutex<ManpageRenderer>);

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

/// `Clone`: a renderer of its own.
fn copy(ruby: &Ruby, rb_self: &RManpage) -> Result<RManpage, Error> {
    on(ruby, || RManpage(Mutex::new(rb_self.lock().clone())))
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
    usage
        .define_module("Docs")?
        .define_module("Manpage")?
        .define_class("ManpageRenderer", ruby.class_object())?
        .undef_default_alloc_func();
    native.define_singleton_method("manpage_new", function!(new, 1))?;
    native.define_singleton_method("manpage_copy", function!(copy, 1))?;
    native.define_singleton_method("manpage_debug", function!(debug, 1))?;
    native.define_singleton_method("manpage_with_section", function!(with_section, 2))?;
    native.define_singleton_method("manpage_render", function!(render, 1))?;
    Ok(())
}
