// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `utf8_iter` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/utf8_iter/docs/contributors/design.md`).
//!
//! rustc links `utf8_iter`, and `utf_types` below it, into this library
//! and exports their public symbols. A crate that depends on this one, and
//! on `utf8_iter`, finds `utf8_iter` already in a shared library, so rustc
//! links its code against this library rather than copying `utf8_iter`
//! into the crate.

pub use utf8_iter;
