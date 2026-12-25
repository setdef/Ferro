// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! `icu_collections` as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/icu_collections/docs/contributors/design.md`).

pub use icu_collections;

// icu_collections takes its types and traits from these crates. rustc takes a
// crate from its shared library only where the code refers to the library's
// crate, and would otherwise build each into this one.
use ferro_potential_utf_dylib as _;
use ferro_utf8_iter_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerovec_dylib as _;
