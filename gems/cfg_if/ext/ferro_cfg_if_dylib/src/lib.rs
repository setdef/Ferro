// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! cfg-if as a Rust shared library, the one cfg-if that every Ferro gem's
//! Rust is compiled against (`gems/cfg_if/docs/contributors/design.md`).
//!
//! rustc puts cfg-if's metadata, its macro among it, in this library.
//! cfg-if is one macro, which rustc expands where it is called, so the
//! library holds none of its machine code.

pub use cfg_if;
