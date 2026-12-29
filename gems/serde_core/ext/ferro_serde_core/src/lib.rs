// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-`serde_core`.
//!
//! rustc links this extension with `serde_core`'s shared library,
//! `ferro_serde_core_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `serde_core`'s library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/serde_core/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::SerdeCore::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_serde_core_dylib::serde_core::de::Unexpected;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. Much of serde_core is generic, so it is compiled where it is
    // used. The extension refers to the `Display` of Unexpected, which is
    // neither generic over a type nor marked inline, so it is compiled into
    // the library (serde_core 1.0.230, src/de/mod.rs:401), and loading the
    // extension loads the library.
    black_box(
        <Unexpected<'static> as Display>::fmt
            as fn(&Unexpected<'static>, &mut Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("SerdeCore")?
        .define_module("Native")?;
    Ok(())
}
