// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! rb-sys as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses (`gems/rb_sys/docs/contributors/design.md`).
//!
//! rustc links rb-sys into this library and exports its public symbols. A
//! crate that depends on this one, and on rb-sys, finds rb-sys already in a
//! shared library, so rustc links its code against this library rather than
//! copying rb-sys into the crate.

pub use rb_sys;
