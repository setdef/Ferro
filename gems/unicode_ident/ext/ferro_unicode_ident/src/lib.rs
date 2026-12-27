// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: (MIT OR Apache-2.0) AND Unicode-3.0

//! The native half of ferro-unicode_ident.
//!
//! rustc links this extension with `unicode_ident`'s shared library,
//! `ferro_unicode_ident_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader
//! loads `unicode_ident`'s library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same
//! way then finds the library already loaded, by its name, and uses this
//! copy (`gems/unicode_ident/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::UnicodeIdent::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_unicode_ident_dylib::unicode_ident::is_xid_start;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to a function of unicode-ident's that is
    // neither generic nor marked inline, which the library defines, so that
    // loading the extension loads the library.
    black_box(is_xid_start as fn(char) -> bool);
    ruby.define_module("Ferro")?
        .define_module("UnicodeIdent")?
        .define_module("Native")?;
    Ok(())
}
