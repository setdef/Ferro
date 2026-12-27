// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: (MIT OR Apache-2.0) AND Unicode-3.0

//! `unicode_ident` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/unicode_ident/docs/contributors/design.md`).
//!
//! rustc links `unicode_ident` into this library and exports its public
//! symbols. A crate that depends on this one, and on `unicode_ident`, finds
//! `unicode_ident` already in a shared library, so rustc links its code
//! against this library rather than copying `unicode_ident` into the crate.

pub use unicode_ident;
