// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-litemap.
//!
//! rustc links this extension with litemap's shared library,
//! `ferro_litemap_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library. The extension imports nothing from
//! litemap's library, which holds no machine code. macOS records the
//! library all the same and loads it with the extension; Linux and Windows
//! don't (`gems/litemap/docs/contributors/design.md`, "Where the library is
//! found").
//!
//! The extension defines `Ferro::Litemap::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

// rustc links a crate only where code refers to it.
use ferro_litemap_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("Litemap")?
        .define_module("Native")?;
    Ok(())
}
