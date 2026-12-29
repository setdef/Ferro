// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-parking_lot, which builds on Linux and Windows
//! alone.
//!
//! rustc links this extension with `parking_lot`'s shared library,
//! `ferro_parking_lot_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `parking_lot`'s library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/parking_lot/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::ParkingLot::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.
use std::fmt::{self, Debug, Formatter};
use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_parking_lot_dylib::parking_lot::Once;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The extension depends on a library only where it refers to one of its
    // symbols: rustc links with --as-needed on Linux, and a Windows DLL
    // imports only what it refers to. Most of parking_lot is generic or
    // inline, and is compiled where it is used. The extension refers to the
    // Debug of Once (parking_lot 0.12.5, src/once.rs:320), which is neither
    // generic nor marked inline and so is compiled into the library, so that
    // loading the extension loads the library.
    black_box(<Once as Debug>::fmt as fn(&Once, &mut Formatter<'_>) -> fmt::Result);
    ruby.define_module("Ferro")?
        .define_module("ParkingLot")?
        .define_module("Native")?;
    Ok(())
}
