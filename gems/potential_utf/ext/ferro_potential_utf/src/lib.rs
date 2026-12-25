// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The native half of ferro-potential_utf.
//!
//! rustc links this extension with `potential_utf`'s shared library,
//! `ferro_potential_utf_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library, so the system's loader loads
//! `potential_utf`'s library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then finds
//! the library already loaded, by its name, and uses this copy
//! (`gems/potential_utf/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::PotentialUtf::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.

use std::fmt;
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_potential_utf_dylib::potential_utf::PotentialUtf8;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed
    // on Linux, and a Windows DLL imports only what it refers to. Another
    // gem's Rust that formats a PotentialUtf8 for Debug imports the function
    // that does it from potential_utf's library, so loading this extension has
    // to load the library. PotentialUtf8's Debug is neither generic nor marked
    // #[inline], so the extension refers to the library's.
    black_box(<PotentialUtf8 as fmt::Debug>::fmt as fn(&_, &mut _) -> _);
    ruby.define_module("Ferro")?
        .define_module("PotentialUtf")?
        .define_module("Native")?;
    Ok(())
}
