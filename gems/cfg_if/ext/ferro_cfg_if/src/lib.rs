// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-cfg_if.
//!
//! rustc links this extension with cfg-if's shared library,
//! `ferro_cfg_if_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library. The extension imports nothing from
//! cfg-if's library, which holds no machine code. macOS records the library
//! all the same and loads it with the extension; Linux and Windows don't
//! (`gems/cfg_if/docs/contributors/design.md`, "Where the library is
//! found").
//!
//! The extension defines `Ferro::CfgIf::Native`, a private module, with
//! nothing in it: the crate's one item is a macro. It reaches Ruby through
//! magnus.

// rustc links a crate only where code refers to it.
use ferro_cfg_if_dylib as _;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("CfgIf")?
        .define_module("Native")?;
    Ok(())
}
