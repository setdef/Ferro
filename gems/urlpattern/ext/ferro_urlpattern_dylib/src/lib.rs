// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! urlpattern as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that stand for its
//! types (`gems/urlpattern/docs/contributors/design.md`, "Wrapped types").
//!
//! magnus takes a Ruby object as a wrapped type only where the object's type
//! record is the one that type's `TypedData` answers (magnus 0.10.0
//! `src/r_typed_data.rs:363-403`). The record is a static of the crate that
//! wraps the type, so the types are here, in the one copy of the library in a
//! process.

pub use urlpattern;

pub mod caller;
pub mod ecma;
pub mod pattern;

// The crates below urlpattern that other gems hold as shared libraries.
// rustc takes a crate from its shared library only where the code refers to
// the library's crate, and would otherwise build it into this one.
use ferro_icu_properties_dylib as _;
use ferro_regex_dylib as _;
use ferro_serde_dylib as _;
use ferro_url_dylib as _;
