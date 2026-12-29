// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT

//! The native half of ferro-objc2_uniform_type_identifiers, which builds on
//! macOS alone.
//!
//! rustc links this extension with `objc2-uniform-type-identifiers`'s shared
//! library, `ferro_objc2_uniform_type_identifiers_dylib`, and with the shared
//! libraries of magnus, bytes, rb-sys, and Rust's standard library, so dyld
//! loads `objc2-uniform-type-identifiers`'s library, from beside the
//! extension, when Ruby loads it. Every other Ferro gem whose extension rustc
//! linked the same way then finds the library already loaded, by its install
//! name, and uses this copy
//! (`gems/objc2_uniform_type_identifiers/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Objc2UniformTypeIdentifiers::Native`, a
//! private module, and nothing in it yet: the gem's items are still to be
//! bound. It reaches Ruby through magnus.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where code names it. macOS's linker then records
// the library in the extension, whether or not the extension imports a
// symbol from it.
use ferro_objc2_uniform_type_identifiers_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("Objc2UniformTypeIdentifiers")?
        .define_module("Native")?;
    Ok(())
}
