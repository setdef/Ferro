// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `serde_core` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/serde_core/docs/contributors/design.md`).
//!
//! rustc links `serde_core` into this library and exports its public symbols.
//! A crate that depends on this one, and on `serde_core`, finds `serde_core`
//! already in a shared library, so rustc links its code against this
//! library rather than copying `serde_core` into the crate.

pub use serde_core;
