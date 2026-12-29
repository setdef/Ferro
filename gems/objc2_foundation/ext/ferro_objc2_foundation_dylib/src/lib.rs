// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `objc2-foundation` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/objc2_foundation/docs/contributors/design.md`).
//!
//! rustc links `objc2-foundation` into this library and exports its public
//! symbols. A crate that depends on this one, and on `objc2-foundation`, finds
//! `objc2-foundation` already in a shared library, so rustc links its code
//! against this library rather than copying `objc2-foundation` into the crate.

// rustc links a crate only where the code names it, so naming the library
// crates of ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags,
// ferro-dispatch2, and ferro-objc2_core_foundation is what makes rustc take
// objc2, block2, libc, bitflags, dispatch2, and objc2-core-foundation from
// those shared libraries.
use ferro_bitflags_dylib as _;
use ferro_block2_dylib as _;
use ferro_dispatch2_dylib as _;
use ferro_libc_dylib as _;
use ferro_objc2_core_foundation_dylib as _;
use ferro_objc2_dylib as _;

pub use objc2_foundation;
