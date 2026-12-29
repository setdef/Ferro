// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! windows as a Rust shared library, the one copy that every Ferro
//! gem's Rust is compiled against
//! (`gems/windows/docs/contributors/design.md`).
//!
//! rustc links windows into this library, with windows-collections,
//! windows-future, windows-numerics, and windows-threading, the crates below
//! it that no gem binds, and exports their public symbols. A crate that
//! depends on this one, and on windows, links against this library rather
//! than copying any of them into itself.

// rustc links a crate only where the code names it, so naming the library
// crates of ferro-windows_core and ferro-windows_link is what makes rustc
// take windows-core, windows-result, windows-strings, and windows-link from
// those shared libraries rather than copy them into this one.
use ferro_windows_core_dylib as _;
use ferro_windows_link_dylib as _;

pub use windows;
