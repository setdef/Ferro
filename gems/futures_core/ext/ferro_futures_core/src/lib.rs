// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-futures_core, which builds on Linux and macOS alone.
//!
//! rustc links this extension with `futures-core`'s shared library,
//! `ferro_futures_core_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `futures-core`'s library, from beside the extension, when Ruby loads it.
//! Every other Ferro gem whose extension rustc linked the same way then
//! finds the library already loaded, by its name, and uses this copy
//! (`gems/futures_core/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::FuturesCore::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches
//! Ruby through magnus.
use std::hint::black_box;

use ferro_futures_core_dylib::futures_core::task::__internal::AtomicWaker;
use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with --as-needed on
    // Linux. futures-core's public items are traits with generic
    // implementations, compiled where they are used. The extension refers to
    // AtomicWaker::wake (futures-core 0.3.34,
    // src/task/__internal/atomic_waker.rs:364), a hidden item the crates of
    // futures call, which is neither generic nor marked inline and so is
    // compiled into the library, so that loading the extension loads the
    // library.
    black_box(AtomicWaker::wake as fn(&AtomicWaker));
    ruby.define_module("Ferro")?
        .define_module("FuturesCore")?
        .define_module("Native")?;
    Ok(())
}
