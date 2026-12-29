// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! unicode-width as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/unicode_width/docs/contributors/design.md`).
//!
//! rustc links unicode-width into this library and exports its symbols. A
//! crate that depends on this one, and on unicode-width, finds
//! unicode-width already in a shared library, so rustc links its code
//! against this library rather than copying unicode-width into the crate.

pub use unicode_width;
