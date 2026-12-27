// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Unlicense

//! `memchr` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/memchr/docs/contributors/design.md`).
//!
//! rustc links `memchr` into this library and exports its public
//! symbols. A crate that depends on this one, and on `memchr`, finds
//! `memchr` already in a shared library, so rustc links its code
//! against this library rather than copying `memchr` into the crate.

pub use memchr;
