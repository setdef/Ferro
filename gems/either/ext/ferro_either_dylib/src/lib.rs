// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! either as a Rust shared library, the one either that every Ferro gem's
//! Rust is compiled against (`gems/either/docs/contributors/design.md`).
//!
//! rustc puts either's metadata in this library. Every item of either is
//! generic, so the library holds none of its machine code: each crate that
//! uses it compiles what it uses.

pub use either;
