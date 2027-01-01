// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that hold kdl's
//! values and the conversions of its values to and from Ruby's
//! (`gems/kdl/docs/contributors/design.md`, "The crates").
//!
//! rustc links kdl, and the crates that only kdl uses, into this library,
//! and exports their public symbols. A crate that depends on this one, and
//! on kdl, finds kdl already in a shared library, so rustc links its code
//! against this library rather than copying kdl into the crate.
//!
//! magnus takes a Ruby object as a wrapped type only where the object's type
//! record is the one that type's `TypedData` answers (magnus 0.10.0
//! `src/r_typed_data.rs:363-403`). The record is a static of the crate that
//! wraps the type, so every wrapped type is here (`native.rs`), in the one
//! copy of the library in a process (`docs/contributors/adr/010.md`). Their
//! methods are the extension's.

pub use ferro_kdl_core;
pub use kdl;

pub mod gvl;
pub mod native;
pub mod parts;
pub mod place;
pub mod raise;
pub mod values;

pub use values::RubyValue;

// The crates below kdl that other gems hold as shared libraries. rustc
// takes a crate from its shared library only where the code refers to the
// library's crate, and would otherwise build it into this one.
use ferro_magnus_dylib as _;
#[cfg(feature = "v1")]
use ferro_memchr_dylib as _;
use ferro_miette_dylib as _;
use ferro_num_traits_dylib as _;
#[cfg(feature = "v1")]
use ferro_once_cell_dylib as _;
use ferro_serde_dylib as _;
