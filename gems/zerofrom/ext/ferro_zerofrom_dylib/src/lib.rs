// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! zerofrom as a Rust shared library, the one zerofrom every Ferro gem's
//! Rust is compiled against
//! (`gems/zerofrom/docs/contributors/design.md`).
//!
//! rustc puts zerofrom's metadata in this library. zerofrom is a trait whose
//! implementations are generic or inline, so the library holds none of its
//! machine code: each crate that uses it compiles what it calls.

pub use zerofrom;
