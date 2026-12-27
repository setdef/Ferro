// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Unlicense

//! The native half of ferro-memchr.
//!
//! rustc links this extension with `memchr`'s shared library,
//! `ferro_memchr_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader
//! loads `memchr`'s library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same
//! way then finds the library already loaded, by its name, and uses this
//! copy (`gems/memchr/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Memchr::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_memchr_dylib::memchr::memmem::FindIter;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to a method of memchr's that is neither
    // generic over a type nor marked inline, the next match of a
    // memmem::FindIter (memchr 2.8.4, src/memmem/mod.rs:276), which the
    // library defines, so that loading the extension loads the library.
    black_box(<FindIter<'_, '_> as Iterator>::next as fn(&mut _) -> _);
    ruby.define_module("Ferro")?
        .define_module("Memchr")?
        .define_module("Native")?;
    Ok(())
}
