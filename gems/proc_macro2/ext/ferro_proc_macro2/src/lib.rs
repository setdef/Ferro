// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-proc_macro2.
//!
//! rustc links this extension with `proc_macro2`'s shared library,
//! `ferro_proc_macro2_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader
//! loads `proc_macro2`'s library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same
//! way then finds the library already loaded, by its name, and uses this
//! copy (`gems/proc_macro2/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::ProcMacro2::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use std::hint::black_box;
use std::str::FromStr;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_proc_macro2_dylib::proc_macro2::{LexError, TokenStream};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to a function of proc-macro2's that is
    // neither generic nor marked inline, the parser of a TokenStream, which
    // the library defines, so that loading the extension loads the library.
    black_box(<TokenStream as FromStr>::from_str as fn(&str) -> Result<TokenStream, LexError>);
    ruby.define_module("Ferro")?
        .define_module("ProcMacro2")?
        .define_module("Native")?;
    Ok(())
}
