// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! `potential_utf` as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/potential_utf/docs/contributors/design.md`).

pub use potential_utf;

// potential_utf takes its traits from zerovec and writeable. rustc takes a
// crate from its shared library only where the code refers to the library's
// crate, and would otherwise build each into this one.
use ferro_writeable_dylib as _;
use ferro_zerovec_dylib as _;
