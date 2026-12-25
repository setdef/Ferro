// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! litemap as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/litemap/docs/contributors/design.md`).
//!
//! litemap's items are generic or inline, so the library holds no machine
//! code of them, only the metadata a crate compiles against. It exists
//! because rustc refuses to build a crate that uses two shared libraries
//! which both contain litemap, so each library that uses litemap takes it
//! from this one.

pub use litemap;
