// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-parking, which builds on Linux and macOS alone.
//!
//! rustc links this extension with `parking`'s shared library,
//! `ferro_parking_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `parking`'s library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/parking/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Parking::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_parking_dylib::parking::Parker;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed on
    // Linux. The extension refers to Parker::new (parking 2.2.1,
    // src/lib.rs:102), which is neither generic nor marked inline and so is
    // compiled into the library, so that loading the extension loads the
    // library.
    black_box(Parker::new as fn() -> Parker);
    ruby.define_module("Ferro")?
        .define_module("Parking")?
        .define_module("Native")?;
    Ok(())
}
