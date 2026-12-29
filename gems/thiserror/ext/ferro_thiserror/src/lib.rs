// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-thiserror.
//!
//! rustc links this extension with thiserror's shared library,
//! `ferro_thiserror_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library. The extension imports nothing from
//! thiserror's library, which holds no machine code of thiserror's. macOS
//! records the library all the same and loads it with the extension; Linux
//! and Windows don't (`gems/thiserror/docs/contributors/design.md`, "Where
//! the library is found").
//!
//! The extension defines `Ferro::Thiserror::Native`, a private module, with
//! nothing in it: the crate's one item is a macro. It reaches Ruby through
//! magnus.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where code refers to it.
use ferro_thiserror_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("Thiserror")?
        .define_module("Native")?;
    Ok(())
}
