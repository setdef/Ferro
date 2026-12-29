// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `crossbeam-channel` as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses
//! (`gems/crossbeam_channel/docs/contributors/design.md`).
//!
//! rustc links `crossbeam-channel` into this library and exports its public
//! symbols. A crate that depends on this one, and on `crossbeam-channel`, finds
//! `crossbeam-channel` already in a shared library, so rustc links its code
//! against this library rather than copying `crossbeam-channel` into the crate.

pub use crossbeam_channel;

// crossbeam-channel depends on crossbeam-utils, which has a shared library of
// its own. rustc takes a crate from its shared library only where the code
// refers to the library's crate, and would otherwise build it into this one.
use ferro_crossbeam_utils_dylib as _;
