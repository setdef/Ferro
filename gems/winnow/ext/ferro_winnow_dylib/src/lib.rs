// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `winnow` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses (`gems/winnow/docs/contributors/design.md`).
//!
//! rustc links `winnow` into this library and exports its public symbols. A
//! crate that depends on this one, and on `winnow`, finds `winnow` already in a
//! shared library, so rustc links its code against this library rather than
//! copying `winnow` into the crate.

pub use winnow;
