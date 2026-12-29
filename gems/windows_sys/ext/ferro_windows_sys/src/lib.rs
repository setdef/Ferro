// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-windows_sys, which builds on Windows alone.
//!
//! rustc links this extension with windows-sys's shared library,
//! `ferro_windows_sys_dylib`, and with the shared libraries of magnus,
//! bytes, rb-sys, and Rust's standard library. The extension imports nothing
//! from windows-sys's library, which holds no machine code, so Windows
//! doesn't load it
//! (`gems/windows_sys/docs/contributors/design.md`, "Where the library is
//! found").
//!
//! The extension defines `Ferro::WindowsSys::Native`, a private module,
//! and nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where code refers to it.
use ferro_windows_sys_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("WindowsSys")?
        .define_module("Native")?;
    Ok(())
}
