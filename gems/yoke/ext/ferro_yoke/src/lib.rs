// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-yoke.
//!
//! rustc links this extension with yoke's shared library,
//! `ferro_yoke_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads yoke's
//! library, from beside the extension, when Ruby loads it. Every other Ferro
//! gem whose extension rustc linked the same way then finds the library
//! already loaded, by its name, and uses this copy
//! (`gems/yoke/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Yoke::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_yoke_dylib::yoke::cartable_ptr::CartableOptionPointer;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Another
    // gem's library that uses CartableOptionPointer imports the static that
    // stands for its None from yoke's library, so loading this extension has
    // to load the library. is_none reads that static, and compiles here, so
    // the extension refers to it.
    black_box(CartableOptionPointer::<&()>::is_none as fn(&_) -> bool);
    ruby.define_module("Ferro")?
        .define_module("Yoke")?
        .define_module("Native")?;
    Ok(())
}
