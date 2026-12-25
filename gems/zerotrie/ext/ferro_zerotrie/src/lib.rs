// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-zerotrie.
//!
//! rustc links this extension with zerotrie's shared library,
//! `ferro_zerotrie_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! zerotrie's library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/zerotrie/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Zerotrie::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_zerotrie_dylib::zerotrie::ZeroTrieBuildError;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Another
    // gem's extension imports zerotrie's compiled code from this library, so
    // loading this extension has to load it. The crate doesn't mark this
    // Display generic or #[inline], so only the library holds its code.
    black_box(<ZeroTrieBuildError as Display>::fmt as fn(&_, &mut Formatter<'_>) -> fmt::Result);
    ruby.define_module("Ferro")?
        .define_module("Zerotrie")?
        .define_module("Native")?;
    Ok(())
}
