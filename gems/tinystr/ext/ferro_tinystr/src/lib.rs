// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-tinystr.
//!
//! rustc links this extension with tinystr's shared library,
//! `ferro_tinystr_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! tinystr's library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/tinystr/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Tinystr::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt;
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_tinystr_dylib::tinystr::ParseError;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Another
    // gem's Rust that shows a ParseError's message imports the function that
    // writes it from tinystr's library, so loading this extension has to
    // load the library. ParseError's Display is neither generic nor marked
    // #[inline], so the extension refers to the library's.
    black_box(<ParseError as fmt::Display>::fmt as fn(&_, &mut _) -> _);
    ruby.define_module("Ferro")?
        .define_module("Tinystr")?
        .define_module("Native")?;
    Ok(())
}
