// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT

//! The native half of ferro-rustix, which builds on Linux alone.
//!
//! rustc links this extension with `rustix`'s shared library,
//! `ferro_rustix_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so Linux's loader loads `rustix`'s
//! library, from beside the extension, when Ruby loads it. Every other
//! Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/rustix/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Rustix::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_rustix_dylib::rustix::io::Errno;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux. Most of rustix is generic or inline, and is
    // compiled where it is used. The extension refers to the Display of
    // Errno (rustix 1.1.7, src/io/errno.rs:28), which is neither generic nor
    // marked inline and so is compiled into the library, so that loading the
    // extension loads the library.
    black_box(<Errno as Display>::fmt as fn(&Errno, &mut Formatter<'_>) -> fmt::Result);
    ruby.define_module("Ferro")?
        .define_module("Rustix")?
        .define_module("Native")?;
    Ok(())
}
