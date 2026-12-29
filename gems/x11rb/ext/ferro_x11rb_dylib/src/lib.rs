// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `x11rb` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/x11rb/docs/contributors/design.md`).
//!
//! rustc links `x11rb`, with x11rb-protocol and gethostname below it, into
//! this library and exports their public symbols. A crate that depends on
//! this one, and on `x11rb`, finds `x11rb` already in a shared library, so
//! rustc links its code against this library rather than copying `x11rb`
//! into the crate.

// rustc links a crate only where the code names it, so naming the library
// crates of ferro-bitflags and ferro-rustix is what makes rustc take
// bitflags and rustix from those shared libraries.
use ferro_bitflags_dylib as _;
use ferro_rustix_dylib as _;

pub use x11rb;
