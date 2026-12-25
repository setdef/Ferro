// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The native half of ferro-magnus.
//!
//! rustc links this extension with magnus's shared library,
//! `ferro_magnus_dylib`, and with the shared libraries of rb-sys, bytes,
//! and Rust's standard library, so the system's loader loads magnus's
//! library, from beside the extension, when Ruby loads it. Every other
//! Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/magnus/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Magnus::Native`, a private module, and
//! nothing in it yet: the gem binds magnus's items as other gems come to
//! need them. It defines the modules with magnus, whose `define_module` is
//! compiled into the library, so the extension depends on the library.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("Magnus")?
        .define_module("Native")?;
    Ok(())
}
