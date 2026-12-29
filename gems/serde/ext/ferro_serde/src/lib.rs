// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-`serde`.
//!
//! rustc links this extension with `serde`'s shared library,
//! `ferro_serde_dylib`, and with the shared libraries of `serde_core`,
//! magnus, bytes, rb-sys, and Rust's standard library, so the system's
//! loader loads `serde`'s library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same way
//! then finds the library already loaded, by its name, and uses this copy
//! (`gems/serde/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Serde::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.

use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_serde_dylib::serde::__private230::de::{content_as_str, Content};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. The only code serde compiles into its library is what the code its
    // derives write calls, in a hidden module named for its release
    // (serde 1.0.230, src/private/de.rs:222), since its traits and their
    // implementations are serde_core's. So the extension refers to one such
    // function, and loading the extension loads the library.
    black_box(content_as_str as for<'a, 'de> fn(&'a Content<'de>) -> Option<&'a str>);
    ruby.define_module("Ferro")?
        .define_module("Serde")?
        .define_module("Native")?;
    Ok(())
}
