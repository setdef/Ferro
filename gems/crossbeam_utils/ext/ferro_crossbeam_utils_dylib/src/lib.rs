// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `crossbeam-utils` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/crossbeam_utils/docs/contributors/design.md`).
//!
//! rustc links `crossbeam-utils` into this library and exports its public
//! symbols. A crate that depends on this one, and on `crossbeam-utils`, finds
//! `crossbeam-utils` already in a shared library, so rustc links its code
//! against this library rather than copying `crossbeam-utils` into the crate.

pub use crossbeam_utils;
