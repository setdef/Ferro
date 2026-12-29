// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `parking_lot` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/parking_lot/docs/contributors/design.md`).
//!
//! rustc links `parking_lot`, with `parking_lot_core`, `lock_api`, and
//! scopeguard below it, into this library and exports their public symbols.
//! A crate that depends on this one, and on `parking_lot`, finds
//! `parking_lot` already in a shared library, so rustc links its code against
//! this library rather than copying `parking_lot` into the crate.

// rustc links a crate only where the code names it, so naming the library
// crates is what makes rustc take each crate below parking_lot from its
// shared library.
use ferro_cfg_if_dylib as _;
#[cfg(target_os = "linux")]
use ferro_libc_dylib as _;
use ferro_smallvec_dylib as _;
#[cfg(windows)]
use ferro_windows_link_dylib as _;

pub use parking_lot;
