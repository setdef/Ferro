// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! thiserror as a Rust shared library, the one thiserror 2 that every Ferro
//! gem's Rust is compiled against
//! (`gems/thiserror/docs/contributors/design.md`).
//!
//! rustc puts thiserror's metadata in this library. What the crate defines in
//! Rust is generic or inline, so the library holds none of its machine code.

pub use thiserror;
