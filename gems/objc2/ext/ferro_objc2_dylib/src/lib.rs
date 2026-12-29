// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `objc2` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/objc2/docs/contributors/design.md`).
//!
//! rustc links `objc2` into this library and exports its public
//! symbols. A crate that depends on this one, and on `objc2`, finds
//! `objc2` already in a shared library, so rustc links its code
//! against this library rather than copying `objc2` into the crate.

pub use objc2;
