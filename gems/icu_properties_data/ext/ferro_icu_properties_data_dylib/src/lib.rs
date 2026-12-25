// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! `icu_properties_data` as a Rust shared library, the one that every Ferro
//! gem's Rust is compiled against
//! (`gems/icu_properties_data/docs/contributors/design.md`).
//!
//! `icu_properties_data` is macros that write the code and the data of a
//! data provider into the crate that calls them, so the library holds no
//! machine code of it, only the metadata a crate compiles against. It exists
//! because rustc refuses to build a crate that uses two shared libraries
//! which both contain `icu_properties_data`, so each library that uses
//! `icu_properties_data` takes it from this one.

pub use icu_properties_data;
