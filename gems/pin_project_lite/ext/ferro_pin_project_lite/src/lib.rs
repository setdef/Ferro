// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The native half of ferro-pin_project_lite, which builds on Linux and
//! macOS alone.
//!
//! rustc links this extension with pin-project-lite's shared library,
//! `ferro_pin_project_lite_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library. The extension imports nothing
//! from pin-project-lite's library, which holds no machine code. macOS
//! records the library all the same and loads it with the extension; Linux
//! doesn't
//! (`gems/pin_project_lite/docs/contributors/design.md`, "Where the library
//! is found").
//!
//! The extension defines `Ferro::PinProjectLite::Native`, a private module,
//! with nothing in it: the crate's one item is a macro. It reaches Ruby
//! through magnus.
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where code refers to it.
use ferro_pin_project_lite_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("PinProjectLite")?
        .define_module("Native")?;
    Ok(())
}
