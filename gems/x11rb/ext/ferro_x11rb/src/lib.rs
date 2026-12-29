// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-x11rb, which builds on Linux alone.
//!
//! rustc links this extension with `x11rb`'s shared library,
//! `ferro_x11rb_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so Linux's loader loads `x11rb`'s
//! library, from beside the extension, when Ruby loads it. Every other
//! Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/x11rb/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::X11rb::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use std::fmt::{self, Display, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_x11rb_dylib::x11rb::errors::ConnectionError;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux. The extension refers to the Display of
    // ConnectionError (x11rb 0.13.2, src/errors.rs), which is neither
    // generic nor marked inline and so is compiled into the library, so
    // that loading the extension loads the library.
    black_box(
        <ConnectionError as Display>::fmt
            as fn(&ConnectionError, &mut Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("X11rb")?
        .define_module("Native")?;
    Ok(())
}
