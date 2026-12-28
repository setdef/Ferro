// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::manpage` (usage-lib 7.6.0
//! `src/docs/manpage/renderer.rs:6-36`): a spec's Unix man page, in roff. The
//! Ruby object holds the renderer as `markdown.rs` holds its own.

use ferro_usage_lib_core::renderer::Rendering;
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby,
    TryConvert, Value,
};
use usage::docs::manpage::ManpageRenderer;

use crate::failure::classify;
use crate::model::wrap_in;
use crate::read::spec_of;
use crate::settle;
use crate::stack::Nested;

/// `Ferro::UsageLib::Docs::Manpage::ManpageRenderer`, holding usage's
/// renderer; shareable when frozen, as `RMarkdown` is.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::Docs::Manpage::ManpageRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RManpage(Rendering<ManpageRenderer>);

/// `ManpageRenderer::new` (`src/docs/manpage/renderer.rs:14-20`), with a
/// copy of the spec, as Rust's takes the spec by value.
fn new(ruby: &Ruby, class: RClass, spec: Value) -> Result<Obj<RManpage>, Error> {
    let spec = spec_of(ruby, spec)?;
    let levels = spec.levels();
    let renderer = crate::over(ruby, levels, move || {
        RManpage(Rendering::new(
            ManpageRenderer::new((*spec).clone()),
            levels,
        ))
    })?;
    wrap_in(ruby, renderer, class)
}

/// `initialize_copy`: Ruby's `dup` and `clone`, and Ruby 4.0's copy for another
/// Ractor, copy the renderer, as usage's `Clone` does.
fn initialize_copy(ruby: &Ruby, rb_self: Obj<RManpage>, other: Value) -> Result<(), Error> {
    rb_self.check_frozen()?;
    let other = <&RManpage>::try_convert(other)?;
    let levels = other.0.levels();
    let copy = crate::over(ruby, levels, || other.0.lock().clone())?;
    rb_self.0.replace(copy, levels);
    Ok(())
}

/// The derived `Debug` (`src/docs/manpage/renderer.rs:7`).
fn debug(ruby: &Ruby, rb_self: &RManpage) -> Result<String, Error> {
    crate::over(ruby, rb_self.0.levels(), || {
        format!("{:?}", *rb_self.0.lock())
    })
}

/// `with_section` (`src/docs/manpage/renderer.rs:22-32`).
fn with_section(ruby: &Ruby, rb_self: &RManpage, section: u8) -> Result<(), Error> {
    crate::over(ruby, rb_self.0.levels(), || {
        let mut renderer = rb_self.0.lock();
        let changed = renderer.clone().with_section(section);
        *renderer = changed;
    })
}

/// `render` (`src/docs/manpage/renderer.rs:34-36`).
fn render(ruby: &Ruby, rb_self: &RManpage) -> Result<RArray, Error> {
    let page = crate::over(ruby, rb_self.0.levels(), || {
        rb_self.0.lock().render().map_err(|error| classify(&error))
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
    native.define_singleton_method("manpage_new", function!(new, 2))?;
    native.define_singleton_method("manpage_debug", function!(debug, 1))?;
    native.define_singleton_method("manpage_with_section", function!(with_section, 2))?;
    native.define_singleton_method("manpage_render", function!(render, 1))?;
    Ok(())
}
