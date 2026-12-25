// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `form_urlencoded` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/form_urlencoded/docs/contributors/design.md`).
//!
//! rustc links `form_urlencoded` into this library and exports its public
//! symbols. A crate that depends on this one, and on `form_urlencoded`,
//! finds `form_urlencoded` already in a shared library, so rustc links its
//! code against this library rather than copying `form_urlencoded` into
//! the crate.

pub use form_urlencoded;

// rustc links a crate only where code refers to it. This takes
// percent-encoding, which form_urlencoded uses, from its library.
use ferro_percent_encoding_dylib as _;
