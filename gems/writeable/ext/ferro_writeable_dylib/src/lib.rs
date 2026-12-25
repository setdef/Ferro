// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! writeable as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/writeable/docs/contributors/design.md`).
//!
//! rustc links writeable into this library and exports its public
//! symbols. A crate that depends on this one, and on writeable,
//! finds writeable already in a shared library, so rustc links its
//! code against this library rather than copying writeable into
//! the crate.

pub use writeable;
