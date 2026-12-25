// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! zerovec as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/zerovec/docs/contributors/design.md`).

pub use zerovec;

// zerovec takes ZeroFrom from zerofrom and Yokeable from yoke. rustc takes a
// crate from its shared library only where the code refers to the library's
// crate, and would otherwise build each into this one.
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
