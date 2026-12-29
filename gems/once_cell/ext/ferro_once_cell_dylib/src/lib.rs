// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `once_cell` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/once_cell/docs/contributors/design.md`).
//!
//! rustc links `once_cell` into this library and exports its public
//! symbols. A crate that depends on this one, and on `once_cell`, finds
//! `once_cell` already in a shared library, so rustc links its code
//! against this library rather than copying `once_cell` into the crate.

pub use once_cell;
