// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `futures-io` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/futures_io/docs/contributors/design.md`).
//!
//! rustc links `futures-io` into this library and exports its public symbols.
//! A crate that depends on this one, and on `futures-io`, finds `futures-io`
//! already in a shared library, so rustc links its code against this
//! library rather than copying `futures-io` into the crate.

pub use futures_io;
