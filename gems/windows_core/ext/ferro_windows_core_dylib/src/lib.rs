// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! windows-core as a Rust shared library, the one copy that every Ferro
//! gem's Rust is compiled against
//! (`gems/windows_core/docs/contributors/design.md`).
//!
//! rustc links windows-core into this library, with windows-result and
//! windows-strings, the crates below it that no gem binds, and exports their
//! public symbols. A crate that depends on this one, and on windows-core,
//! links against this library rather than copying any of them into itself.

// rustc links a crate only where the code names it, so naming
// ferro-windows_link's library crate is what makes rustc take windows-link
// from that shared library rather than copy it into this one.
use ferro_windows_link_dylib as _;

pub use windows_core;
