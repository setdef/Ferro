// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The native half of ferro-`winnow`.
//!
//! rustc links this extension with `winnow`'s shared library,
//! `ferro_winnow_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `winnow`'s library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/winnow/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Winnow::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt::{self, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_winnow_dylib::winnow::stream::{BStr, Stream};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. Most of winnow is generic, so it is compiled where it is used.
    // The extension refers to the `trace` of `&BStr` as a Stream, which is
    // neither generic over a type nor marked inline, so it is compiled into
    // the library (winnow 1.0.5, src/stream/bstr.rs), and loading the
    // extension loads the library.
    black_box(
        <&'static BStr as Stream>::trace as fn(&&'static BStr, &mut Formatter<'_>) -> fmt::Result,
    );
    ruby.define_module("Ferro")?
        .define_module("Winnow")?
        .define_module("Native")?;
    Ok(())
}
