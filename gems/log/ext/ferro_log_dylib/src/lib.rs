// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `log` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/log/docs/contributors/design.md`).
//!
//! rustc links `log` into this library and exports its public
//! symbols. A crate that depends on this one, and on `log`, finds
//! `log` already in a shared library, so rustc links its code
//! against this library rather than copying `log` into the crate.

pub use log;
