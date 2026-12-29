// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-windows_core, which builds on Windows alone.
//!
//! rustc links this extension with windows-core's shared library,
//! `ferro_windows_core_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so Windows loads
//! windows-core's library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/windows_core/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::WindowsCore::Native`, a private module,
//! and nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_windows_core_dylib::windows_core::GUID;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // A Windows DLL imports only what it refers to, so the extension refers
    // to a function of windows-core's that is neither generic nor marked
    // inline, GUID::new (windows-core 0.62.2, src/guid.rs:23), which the
    // library defines, so that loading the extension loads the library.
    black_box(GUID::new as fn() -> _);
    ruby.define_module("Ferro")?
        .define_module("WindowsCore")?
        .define_module("Native")?;
    Ok(())
}
