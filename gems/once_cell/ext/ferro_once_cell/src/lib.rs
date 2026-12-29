// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-once_cell.
//!
//! rustc links this extension with `once_cell`'s shared library,
//! `ferro_once_cell_dylib`, and with the shared libraries of magnus, bytes,
//! rb-sys, and Rust's standard library, so the system's loader loads
//! `once_cell`'s library, from beside the extension, when Ruby loads it. Every
//! other Ferro gem whose extension rustc linked the same way then finds the
//! library already loaded, by its name, and uses this copy
//! (`gems/once_cell/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::OnceCell::Native`, a private module, and
//! nothing in it yet: the gem's items are still to be bound. It reaches Ruby
//! through magnus.

use std::hint::black_box;

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
use ferro_once_cell_dylib::once_cell::sync::OnceCell;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to.
    // once_cell's cells are generic, so their code is compiled where they are
    // used, but waiting for a cell that another thread is filling is not: it is
    // one function for every type (once_cell 1.21.4, src/imp_std.rs,
    // initialize_or_wait), which the library defines. The extension fills a
    // cell, which calls it, so that loading the extension loads the library.
    static LINK: OnceCell<()> = OnceCell::new();
    black_box(LINK.get_or_init(|| black_box(())));
    ruby.define_module("Ferro")?
        .define_module("OnceCell")?
        .define_module("Native")?;
    Ok(())
}
