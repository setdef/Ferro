// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-icu_properties.
//!
//! rustc links this extension with `icu_properties`'s shared library,
//! `ferro_icu_properties_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader loads
//! `icu_properties`'s library, from beside the extension, when Ruby loads
//! it. Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/icu_properties/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::IcuProperties::Native`, a private module,
//! and nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::hint::black_box;

use ferro_icu_properties_dylib::icu_properties::CodePointSetData;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Another
    // gem's Rust that looks a property up by its ECMAScript name imports
    // that function from icu_properties's library, so loading this
    // extension has to load the library. new_for_ecma262 is neither generic
    // nor marked #[inline], so the extension refers to the library's.
    black_box(CodePointSetData::new_for_ecma262 as fn(&[u8]) -> _);
    ruby.define_module("Ferro")?
        .define_module("IcuProperties")?
        .define_module("Native")?;
    Ok(())
}
