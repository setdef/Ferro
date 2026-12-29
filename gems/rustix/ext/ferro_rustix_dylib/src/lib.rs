// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT

//! `rustix` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/rustix/docs/contributors/design.md`).
//!
//! rustc links `rustix`, and linux-raw-sys below it, into this library and
//! exports their public symbols. A crate that depends on this one, and on
//! `rustix`, finds `rustix` already in a shared library, so rustc links its
//! code against this library rather than copying `rustix` into the crate.

// rustc links a crate only where the code names it, so naming the library
// crate of ferro-bitflags is what makes rustc take bitflags
// from that shared library.
use ferro_bitflags_dylib as _;

pub use rustix;
