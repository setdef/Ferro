// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-core_foundation_sys, which builds on macOS alone.
//!
//! rustc links this extension with `core-foundation-sys`'s shared library,
//! `ferro_core_foundation_sys_dylib`, and with the shared libraries of
//! magnus, bytes, rb-sys, and Rust's standard library, so dyld loads
//! `core-foundation-sys`'s library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same way
//! then finds the library already loaded, by its install name, and uses this
//! copy (`gems/core_foundation_sys/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::CoreFoundationSys::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound. It
//! reaches Ruby through magnus.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where code names it. macOS's linker then records
// the library in the extension, whether or not the extension imports a
// symbol from it.
use ferro_core_foundation_sys_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("CoreFoundationSys")?
        .define_module("Native")?;
    Ok(())
}
