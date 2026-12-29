// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-windows, which builds on Windows alone.
//!
//! rustc links this extension with windows' shared library,
//! `ferro_windows_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so Windows loads windows' library,
//! from beside the extension, when Ruby loads it. Every other Ferro gem
//! whose extension rustc linked the same way then finds the library already
//! loaded, by its name, and uses this copy
//! (`gems/windows/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Windows::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_windows_dylib::windows::Data::Xml::Dom::XmlDocument;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // A Windows DLL imports only what it refers to, so the extension refers
    // to a function that windows' library defines, XmlDocument::new (windows
    // 0.62.2, src/Windows/Data/Xml/Dom/mod.rs), so that loading the extension
    // loads the library.
    black_box(XmlDocument::new as fn() -> _);
    ruby.define_module("Ferro")?
        .define_module("Windows")?
        .define_module("Native")?;
    Ok(())
}
