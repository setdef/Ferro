// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-log.
//!
//! rustc links this extension with `log`'s shared library,
//! `ferro_log_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `log`'s library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/log/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Log::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.

use std::hint::black_box;

use ferro_log_dylib::log;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to.
    // Much of log is macros and inline functions, which are compiled where they
    // are used. The extension refers to log::logger (log 0.4.35, src/lib.rs),
    // which is neither generic nor marked inline and so is compiled into the
    // library, so that loading the extension loads the library.
    black_box(log::logger as fn() -> &'static dyn log::Log);
    ruby.define_module("Ferro")?
        .define_module("Log")?
        .define_module("Native")?;
    Ok(())
}
