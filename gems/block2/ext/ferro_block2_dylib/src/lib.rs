// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `block2` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/block2/docs/contributors/design.md`).
//!
//! rustc links `block2` into this library and exports its public
//! symbols. A crate that depends on this one, and on `block2`, finds
//! `block2` already in a shared library, so rustc links its code
//! against this library rather than copying `block2` into the crate.

// rustc links a crate only where the code names it, so naming the library
// crate of ferro-objc2 is what makes rustc take objc2 from that shared
// library.
use ferro_objc2_dylib as _;

pub use block2;
