// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `parking` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/parking/docs/contributors/design.md`).
//!
//! rustc links `parking` into this library and exports its public symbols.
//! A crate that depends on this one, and on `parking`, finds `parking`
//! already in a shared library, so rustc links its code against this
//! library rather than copying `parking` into the crate.

pub use parking;
