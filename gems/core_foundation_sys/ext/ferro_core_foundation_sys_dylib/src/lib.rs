// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `core-foundation-sys` as a Rust shared library, the one copy that every
//! Ferro gem's extension in a process uses
//! (`gems/core_foundation_sys/docs/contributors/design.md`).
//!
//! rustc links `core-foundation-sys` into this library and exports its public
//! symbols. A crate that depends on this one, and on `core-foundation-sys`,
//! finds `core-foundation-sys` already in a shared library, so rustc links
//! its code against this library rather than copying `core-foundation-sys`
//! into the crate.

pub use core_foundation_sys;
