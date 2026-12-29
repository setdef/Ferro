// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! windows-sys as a Rust shared library, the one copy that every Ferro
//! gem's Rust is compiled against
//! (`gems/windows_sys/docs/contributors/design.md`).
//!
//! rustc puts windows-sys's metadata in this library. The crate declares
//! Windows' functions, types, and constants, which rustc compiles into each
//! crate that uses them, so the library holds none of their machine code.

// rustc links a crate only where the code names it, so naming
// ferro-windows_link's library crate is what makes rustc take windows-link
// from that shared library rather than copy it into this one.
use ferro_windows_link_dylib as _;

pub use windows_sys;
