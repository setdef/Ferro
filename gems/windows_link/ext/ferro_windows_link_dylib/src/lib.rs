// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! windows-link as a Rust shared library, the one copy that every Ferro
//! gem's Rust is compiled against
//! (`gems/windows_link/docs/contributors/design.md`).
//!
//! rustc puts windows-link's metadata, its macro among it, in this
//! library. The crate is one macro, which rustc expands where it is called,
//! so the library holds none of its machine code.

pub use windows_link;
