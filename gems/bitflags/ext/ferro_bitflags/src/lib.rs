// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-bitflags.
//!
//! rustc links this extension with `bitflags`'s shared library,
//! `ferro_bitflags_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `bitflags`'s library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/bitflags/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Bitflags::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.

use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_bitflags_dylib::bitflags::parser::ParseError;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. Most of bitflags is macros and generic code, which is compiled
    // where it is used. The extension refers to the `Display` of
    // ParseError (bitflags 2.13.2, src/parser.rs), which is neither generic
    // nor marked inline and so is compiled into the library, so that loading
    // the extension loads the library.
    black_box(<ParseError as Display>::fmt as fn(&ParseError, &mut Formatter<'_>) -> fmt::Result);
    ruby.define_module("Ferro")?
        .define_module("Bitflags")?
        .define_module("Native")?;
    Ok(())
}
