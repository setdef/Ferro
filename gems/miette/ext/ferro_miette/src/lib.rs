// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The native half of ferro-`miette`.
//!
//! rustc links this extension with `miette`'s shared library,
//! `ferro_miette_dylib`, and with the shared libraries of cfg-if,
//! unicode-width, magnus, bytes, rb-sys, and Rust's standard library, so the
//! system's loader loads `miette`'s library, from beside the extension, when
//! Ruby loads it. Every other Ferro gem whose extension rustc linked the
//! same way then finds the library already loaded, by its name, and uses
//! this copy (`gems/miette/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Miette::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.

use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_miette_dylib::miette::InstallError;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to the `Display` of InstallError, which is
    // neither generic nor marked inline, so it is compiled into the library
    // (miette 7.6.0, src/eyreish/mod.rs:71), and loading the extension loads
    // the library.
    black_box(
        <InstallError as Display>::fmt as fn(&InstallError, &mut Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("Miette")?
        .define_module("Native")?;
    Ok(())
}
