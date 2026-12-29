// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `image` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/image/docs/contributors/design.md`).
//!
//! rustc links `image` into this library and exports its public symbols. A
//! crate that depends on this one, and on `image`, finds `image` already in a
//! shared library, so rustc links its code against this library rather than
//! copying `image` into the crate.

pub use image;

// image depends on these crates, each of which has a shared library of its
// own. rustc takes a crate from its shared library only where the code refers
// to the library's crate, and would otherwise build it into this one.
use ferro_bitflags_dylib as _;
use ferro_cfg_if_dylib as _;
use ferro_crossbeam_utils_dylib as _;
use ferro_either_dylib as _;
use ferro_libc_dylib as _;
use ferro_log_dylib as _;
use ferro_memchr_dylib as _;
use ferro_num_traits_dylib as _;
use ferro_smallvec_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_thiserror_dylib as _;
