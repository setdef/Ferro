// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! libc as a Rust shared library, the one libc that every Ferro gem's Rust
//! is compiled against (`gems/libc/docs/contributors/design.md`).
//!
//! rustc puts libc's metadata in this library. libc declares the C library's
//! functions and types, and what it defines in Rust is inline, so the library
//! holds none of its machine code: each crate that uses it links the C
//! library's functions itself.

pub use libc;
