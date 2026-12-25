// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! magnus as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses (`gems/magnus/docs/contributors/design.md`).
//!
//! rustc links magnus into this library and exports its public symbols. A
//! crate that depends on this one, and on magnus, finds magnus already in a
//! shared library, so rustc links its code against this library rather
//! than copying magnus into the crate. magnus's rb-sys and bytes stay in
//! the shared libraries of ferro-rb_sys and ferro-bytes, which rustc reads
//! a dependency of only where the code names it.

pub use magnus;

use ferro_bytes_dylib as _;
use ferro_rb_sys_dylib as _;
