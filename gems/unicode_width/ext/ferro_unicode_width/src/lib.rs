// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-unicode_width.
//!
//! rustc links this extension with unicode-width's shared library,
//! `ferro_unicode_width_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader loads
//! unicode-width's library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/unicode_width/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::UnicodeWidth::Native`, a private module,
//! and nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_unicode_width_dylib::unicode_width::UnicodeWidthStr;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. unicode-width's public methods are all marked inline, so rustc
    // compiles them where they are used, and they read the tables that the
    // library defines (unicode-width 0.1.14, src/lib.rs, src/tables.rs).
    // So the extension refers to the width of a str, whose code here
    // imports those tables, and loading the extension loads the library.
    black_box(<str as UnicodeWidthStr>::width as fn(&str) -> usize);
    ruby.define_module("Ferro")?
        .define_module("UnicodeWidth")?
        .define_module("Native")?;
    Ok(())
}
