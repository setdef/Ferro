// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The native half of ferro-tao: Ruby bindings for tao 0.38.0.
//!
//! Ruby owns the public API (`lib/ferro/tao.rb`). The functions and
//! classes here live on `Ferro::Tao::Native`, a private module.
//!
//! tao is in `ferro_tao_dylib`, the shared library this extension links, with
//! the event loop's Ruby objects and its run, so another gem's extension has
//! them too. `ferro_tao_core` holds what calls nothing in Ruby
//! (`gems/tao/docs/contributors/design.md`, "The crates").
//!
//! The extension is not marked Ractor-safe: tao's `EventLoop` belongs to
//! one thread (tao 0.38.0 `src/event_loop.rs:35-43`), so Ruby refuses its
//! methods to every Ractor but the main one.

mod device;
mod event_loop;
mod keyboard;
mod raw;

// rustc links a crate only where the code names it, so naming the library
// crates is what makes rustc take magnus and rb-sys from those shared
// libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_tao_dylib::Kept;
use magnus::{prelude::*, Error, Ruby};

/// The platform this extension was built for, as tao's `cfg` decides it.
const PLATFORM: &str = if cfg!(target_os = "macos") {
    "macos"
} else if cfg!(windows) {
    "windows"
} else {
    "linux"
};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let native = ruby
        .define_module("Ferro")?
        .define_module("Tao")?
        .define_module("Native")?;
    native.const_set("PLATFORM", ruby.to_symbol(PLATFORM))?;
    // Marshal makes an empty one, since a value that only tao builds has no
    // serialized form (`lib/ferro/tao/internal/kept.rb`).
    native
        .define_class("Kept", ruby.class_object())?
        .define_alloc_func::<Kept>();
    // Resolve magnus's lazy class lookup now, on the main Ractor, as
    // tasks/class_lookups.rb asks.
    let _ = <Kept as magnus::TypedData>::class(ruby);
    device::define(ruby, native)?;
    event_loop::define(ruby, native)?;
    keyboard::define(native)?;
    raw::define(native)
}
