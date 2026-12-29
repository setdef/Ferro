// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-either.
//!
//! rustc links this extension with either's shared library,
//! `ferro_either_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library. The extension imports nothing from
//! either's library, which holds no machine code. macOS records the
//! library all the same and loads it with the extension; Linux and Windows
//! don't (`gems/either/docs/contributors/design.md`, "Where the library is
//! found").
//!
//! The extension defines `Ferro::Either::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where code refers to it.
use ferro_either_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("Either")?
        .define_module("Native")?;
    Ok(())
}
