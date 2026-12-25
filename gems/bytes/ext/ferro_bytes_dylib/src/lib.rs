// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! bytes as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses (`gems/bytes/docs/contributors/design.md`).
//!
//! rustc links bytes into this library and exports its public symbols. A
//! crate that depends on this one, and on bytes, finds bytes already in a
//! shared library, so rustc links its code against this library rather
//! than copying bytes into the crate.

pub use bytes;
