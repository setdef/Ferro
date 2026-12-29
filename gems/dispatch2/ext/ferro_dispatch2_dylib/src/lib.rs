// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT

//! `dispatch2` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/dispatch2/docs/contributors/design.md`).
//!
//! rustc links `dispatch2` into this library and exports its public
//! symbols. A crate that depends on this one, and on `dispatch2`, finds
//! `dispatch2` already in a shared library, so rustc links its code
//! against this library rather than copying `dispatch2` into the crate.

// rustc links a crate only where the code names it, so naming the library
// crates of ferro-objc2, ferro-block2, ferro-libc, and ferro-bitflags is
// what makes rustc take objc2, block2, libc, and bitflags from those shared
// libraries.
use ferro_bitflags_dylib as _;
use ferro_block2_dylib as _;
use ferro_libc_dylib as _;
use ferro_objc2_dylib as _;

pub use dispatch2;
