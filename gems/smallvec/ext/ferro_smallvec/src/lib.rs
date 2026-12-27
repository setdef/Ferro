// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-smallvec.
//!
//! rustc links this extension with `smallvec`'s shared library,
//! `ferro_smallvec_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader
//! loads `smallvec`'s library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same
//! way then finds the library already loaded, by its name, and uses this
//! copy (`gems/smallvec/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Smallvec::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_smallvec_dylib::smallvec::CollectionAllocErr;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. Most of smallvec's code is generic, so it is compiled where it is
    // used. The extension refers to the `Display` of CollectionAllocErr,
    // which is neither generic nor marked inline and so is compiled into
    // the library, so that loading the extension loads the library.
    black_box(
        <CollectionAllocErr as Display>::fmt
            as fn(&CollectionAllocErr, &mut Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("Smallvec")?
        .define_module("Native")?;
    Ok(())
}
