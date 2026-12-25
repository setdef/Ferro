// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-zerovec.
//!
//! rustc links this extension with zerovec's shared library,
//! `ferro_zerovec_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! zerovec's library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/zerovec/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Zerovec::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt;
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_zerovec_dylib::zerovec::ule::UleError;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Another
    // gem's Rust that shows a UleError's message imports the function that
    // writes it from zerovec's library, so loading this extension has to
    // load the library. UleError's Display is neither generic nor marked
    // #[inline], so the extension refers to the library's.
    black_box(<UleError as fmt::Display>::fmt as fn(&_, &mut _) -> _);
    ruby.define_module("Ferro")?
        .define_module("Zerovec")?
        .define_module("Native")?;
    Ok(())
}
