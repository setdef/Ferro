// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-num_traits.
//!
//! rustc links this extension with num-traits's shared library,
//! `ferro_num_traits_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! num-traits's library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/num_traits/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::NumTraits::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_num_traits_dylib::num_traits::ParseFloatError;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. Most of num-traits is generic or inline, so it is compiled where
    // it is used. The extension refers to the `Display` of
    // ParseFloatError, which is neither, so it is compiled into the
    // library (num-traits 0.2.19, src/lib.rs:199), and loading the
    // extension loads the library.
    black_box(
        <ParseFloatError as Display>::fmt
            as fn(&ParseFloatError, &mut Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("NumTraits")?
        .define_module("Native")?;
    Ok(())
}
