// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT

//! `objc2-app-kit` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/objc2_app_kit/docs/contributors/design.md`).
//!
//! rustc links `objc2-app-kit` into this library and exports its public
//! symbols. A crate that depends on this one, and on `objc2-app-kit`, finds
//! `objc2-app-kit` already in a shared library, so rustc links its code
//! against this library rather than copying `objc2-app-kit` into the crate.

// rustc links a crate only where the code names it, so naming the library
// crates of ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags,
// ferro-dispatch2, ferro-objc2_core_foundation, ferro-objc2_foundation,
// ferro-objc2_core_graphics, and ferro-objc2_uniform_type_identifiers is
// what makes rustc take objc2, block2, libc, bitflags, dispatch2,
// objc2-core-foundation, objc2-foundation, objc2-core-graphics, and
// objc2-uniform-type-identifiers from those shared libraries.
use ferro_bitflags_dylib as _;
use ferro_block2_dylib as _;
use ferro_dispatch2_dylib as _;
use ferro_libc_dylib as _;
use ferro_objc2_core_foundation_dylib as _;
use ferro_objc2_core_graphics_dylib as _;
use ferro_objc2_dylib as _;
use ferro_objc2_foundation_dylib as _;
use ferro_objc2_uniform_type_identifiers_dylib as _;

pub use objc2_app_kit;
