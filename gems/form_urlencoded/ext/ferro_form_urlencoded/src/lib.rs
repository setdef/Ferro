// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-form_urlencoded.
//!
//! rustc links this extension with `form_urlencoded`'s shared library,
//! `ferro_form_urlencoded_dylib`, and with the shared libraries of
//! percent-encoding, magnus, bytes, rb-sys, and Rust's standard library, so
//! the system's loader loads `form_urlencoded`'s library, from beside the
//! extension, when Ruby loads it. Every other Ferro gem whose extension
//! rustc linked the same way then finds the library already loaded, by its
//! name, and uses this copy
//! (`gems/form_urlencoded/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::FormUrlencoded::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use std::hint::black_box;

use ferro_form_urlencoded_dylib::form_urlencoded::ByteSerialize;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to a function of form_urlencoded's that is
    // neither generic nor marked inline, ByteSerialize's next, which the
    // library defines, so that loading the extension loads the library.
    black_box(
        <ByteSerialize<'static> as Iterator>::next
            as fn(&mut ByteSerialize<'static>) -> Option<&'static str>,
    );
    ruby.define_module("Ferro")?
        .define_module("FormUrlencoded")?
        .define_module("Native")?;
    Ok(())
}
