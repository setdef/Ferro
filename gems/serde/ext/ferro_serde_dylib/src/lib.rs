// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `serde` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses (`gems/serde/docs/contributors/design.md`).
//!
//! rustc links `serde` into this library and exports its public symbols, and
//! takes `serde_core` from ferro-`serde_core`'s library. A crate that depends
//! on this one, and on `serde`, finds `serde` already in a shared library,
//! so rustc links its code against this library rather than copying `serde`
//! into the crate.

// rustc takes a crate from a shared library only where the code names the
// library's crate.
use ferro_serde_core_dylib as _;

pub use serde;
