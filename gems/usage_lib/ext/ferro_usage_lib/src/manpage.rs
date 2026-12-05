// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::manpage` (usage-lib 7.5.0
//! `src/docs/manpage/renderer.rs:6-36`): a spec's Unix man page, in roff
//! (`gems/usage_lib/docs/contributors/design.md`, "Markdown and man pages"). The
//! Ruby object holds the renderer as `markdown.rs` holds its own.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, MutexGuard, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby,
    TryConvert, Value,
};
use usage::docs::manpage::ManpageRenderer;

use crate::failure::classify;
use crate::model::wrap_in;
use crate::read::spec_of;
use crate::settle;
use crate::stack::{self, Nested};

/// `Ferro::UsageLib::Docs::Manpage::ManpageRenderer`, holding usage's
/// renderer; shareable when frozen, as `RMarkdown` is.
#[magnus::wrap(
    class = "Ferro::UsageLib::Docs::Manpage::ManpageRenderer",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RManpage(Mutex<ManpageRenderer>, AtomicUsize);

/// What Ruby allocates for `dup`, `clone`, and another Ractor's copy, and
/// `initialize_copy` then replaces: a renderer of an empty spec, a value
/// usage can make, so no object ever holds none.
impl Default for RManpage {
    fn default() -> Self {
        Self(
            Mutex::new(ManpageRenderer::new(usage::Spec::default())),
            AtomicUsize::new(0),
        )
    }
}

impl Drop for RManpage {
    /// As `RMarkdown` drops, by `stack::discard`.
    fn drop(&mut self) {
        let levels = *self.1.get_mut();
        if levels > stack::SHALLOW {
            let renderer = self.0.get_mut().unwrap_or_else(PoisonError::into_inner);
            let renderer =
                std::mem::replace(renderer, ManpageRenderer::new(usage::Spec::default()));
            stack::discard(levels, renderer);
        }
    }
}

impl RManpage {
    /// The levels the renderer's spec nests.
    fn levels(&self) -> usize {
        self.1.load(Ordering::Relaxed)
    }

    /// The renderer as it is now. Nothing panics while holding the lock
    /// that could leave a renderer half changed: `with_section` sets one
    /// number, and rendering changes nothing.
    fn lock(&self) -> MutexGuard<'_, ManpageRenderer> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// `ManpageRenderer::new` (`src/docs/manpage/renderer.rs:14-20`), with a
/// copy of the spec, as Rust's takes the spec by value.
fn new(ruby: &Ruby, class: RClass, spec: Value) -> Result<Obj<RManpage>, Error> {
    let spec = spec_of(ruby, spec)?;
    let levels = spec.levels();
    let renderer = crate::over(ruby, levels, move || {
        RManpage(
            Mutex::new(ManpageRenderer::new((*spec).clone())),
            AtomicUsize::new(levels),
        )
    })?;
    wrap_in(ruby, renderer, class)
}

/// `initialize_copy`: Ruby's `dup` and `clone`, and Ruby 4.0's copy for another
/// Ractor, copy the renderer, as usage's `Clone` does
/// (`gems/usage_lib/docs/contributors/design.md`, "Ractors").
fn initialize_copy(ruby: &Ruby, rb_self: Obj<RManpage>, other: Value) -> Result<(), Error> {
    rb_self.check_frozen()?;
    let other = <&RManpage>::try_convert(other)?;
    let levels = other.levels();
    let copy = crate::over(ruby, levels, || other.lock().clone())?;
    *rb_self.lock() = copy;
    rb_self.1.store(levels, Ordering::Relaxed);
    Ok(())
}

/// The derived `Debug` (`src/docs/manpage/renderer.rs:7`).
fn debug(ruby: &Ruby, rb_self: &RManpage) -> Result<String, Error> {
    crate::over(ruby, rb_self.levels(), || format!("{:?}", *rb_self.lock()))
}

/// `with_section` (`src/docs/manpage/renderer.rs:22-32`).
fn with_section(ruby: &Ruby, rb_self: &RManpage, section: u8) -> Result<(), Error> {
    crate::over(ruby, rb_self.levels(), || {
        let mut renderer = rb_self.lock();
        let changed = renderer.clone().with_section(section);
        *renderer = changed;
    })
}

/// `render` (`src/docs/manpage/renderer.rs:34-36`).
fn render(ruby: &Ruby, rb_self: &RManpage) -> Result<RArray, Error> {
    let page = crate::over(ruby, rb_self.levels(), || {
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
    native.define_singleton_method("manpage_new", function!(new, 2))?;
    native.define_singleton_method("manpage_debug", function!(debug, 1))?;
    native.define_singleton_method("manpage_with_section", function!(with_section, 2))?;
    native.define_singleton_method("manpage_render", function!(render, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::AtomicUsize;
    use std::sync::Mutex;
    use std::time::Duration;

    use usage::docs::manpage::ManpageRenderer;

    use super::RManpage;
    use crate::stack::nested_command;

    /// As `RMarkdown`'s test: a renderer over a spec 20,000 levels deep
    /// drops on a thread of its own, since a thread with a 512 KiB stack
    /// could not take the spec apart.
    #[test]
    fn a_renderer_over_a_deep_spec_drops_on_a_thread_of_its_own() {
        let mut spec = usage::Spec::default();
        spec.cmd = nested_command(20_000);
        // Built on a stack that holds it, since `ManpageRenderer::new` may recurse.
        let renderer = crate::stack::deep(move || {
            RManpage(
                Mutex::new(ManpageRenderer::new(spec)),
                AtomicUsize::new(20_000),
            )
        })
        .unwrap();
        let dropped = std::thread::Builder::new()
            .stack_size(512 << 10)
            .spawn(move || drop(renderer))
            .unwrap()
            .join();
        assert!(dropped.is_ok());
        std::thread::sleep(Duration::from_secs(1));
    }
}
