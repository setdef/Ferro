// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-regex.
//!
//! rustc links this extension with `regex`'s shared library,
//! `ferro_regex_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `regex`'s library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/regex/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Regex::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt;
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_regex_dylib::regex::Regex;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Regex's
    // Debug is neither generic nor marked #[inline] (regex 1.13.2,
    // src/regex/string.rs:162-167), so it is compiled into the library.
    black_box(<Regex as fmt::Debug>::fmt as fn(&_, &mut _) -> _);
    ruby.define_module("Ferro")?
        .define_module("Regex")?
        .define_module("Native")?;
    Ok(())
}
