// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `proc_macro2` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/proc_macro2/docs/contributors/design.md`).
//!
//! rustc links `proc_macro2` into this library and exports its public
//! symbols. A crate that depends on this one, and on `proc_macro2`, finds
//! `proc_macro2` already in a shared library, so rustc links its code against
//! this library rather than copying `proc_macro2` into the crate.
//! `proc_macro2`'s `unicode_ident` stays in the shared library of
//! ferro-unicode_ident, which rustc reads a dependency of only where the
//! code names it.

pub use proc_macro2;

use ferro_unicode_ident_dylib as _;
