// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/percent_encoding/docs/contributors/design.md`).
//!
//! rustc links percent-encoding into this library and exports its public
//! symbols. A crate that depends on this one, and on percent-encoding,
//! finds percent-encoding already in a shared library, so rustc links its
//! code against this library rather than copying percent-encoding into
//! the crate.

pub use percent_encoding;
