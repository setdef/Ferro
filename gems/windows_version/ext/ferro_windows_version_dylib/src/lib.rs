// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! windows-version as a Rust shared library, the one copy that every Ferro
//! gem's Rust is compiled against
//! (`gems/windows_version/docs/contributors/design.md`).
//!
//! rustc links windows-version into this library and exports its public
//! symbols. A crate that depends on this one, and on windows-version, finds
//! windows-version already in a shared library, so rustc links its code
//! against this library rather than copying windows-version into the crate.

// rustc links a crate only where the code names it, so naming
// ferro-windows_link's library crate is what makes rustc take windows-link
// from that shared library rather than copy it into this one.
use ferro_windows_link_dylib as _;

pub use windows_version;
