// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-percent_encoding.
//!
//! rustc links this extension with percent-encoding's shared library,
//! `ferro_percent_encoding_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader
//! loads percent-encoding's library, from beside the extension, when Ruby
//! loads it. Every other Ferro gem whose extension rustc linked the same
//! way then finds the library already loaded, by its name, and uses this
//! copy (`gems/percent_encoding/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::PercentEncoding::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use std::fmt::{self, Display};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_percent_encoding_dylib::percent_encoding::PercentEncode;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to a function of percent-encoding's
    // that is neither generic nor marked inline, PercentEncode's Display,
    // which the library defines, so that loading the extension loads the
    // library.
    black_box(
        <PercentEncode<'static> as Display>::fmt
            as fn(&PercentEncode<'static>, &mut fmt::Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("PercentEncoding")?
        .define_module("Native")?;
    Ok(())
}
