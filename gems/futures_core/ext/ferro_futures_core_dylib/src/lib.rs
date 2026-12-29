// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `futures-core` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/futures_core/docs/contributors/design.md`).
//!
//! rustc links `futures-core` into this library and exports its public symbols.
//! A crate that depends on this one, and on `futures-core`, finds `futures-core`
//! already in a shared library, so rustc links its code against this
//! library rather than copying `futures-core` into the crate.

pub use futures_core;
