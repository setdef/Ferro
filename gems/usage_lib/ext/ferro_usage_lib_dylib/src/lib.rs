// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage-lib as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that hold usage's
//! values and the conversions of its values to and from Ruby's
//! (`gems/usage_lib/docs/contributors/design.md`, "The crates").
//!
//! rustc links usage-lib, and the crates that only usage-lib uses, into this
//! library, and exports their public symbols. A crate that depends on this
//! one, and on usage-lib, finds usage-lib already in a shared library, so
//! rustc links its code against this library rather than copying usage-lib
//! into the crate.
//!
//! magnus takes a Ruby object as a wrapped type only where the object's type
//! record is the one that type's `TypedData` answers (magnus 0.10.0
//! `src/r_typed_data.rs:363-403`). The record is a static of the crate that
//! wraps the type, so every wrapped type that holds one of usage's values is
//! here, in the one copy of the library in a process
//! (`docs/contributors/adr/010.md`). Their methods are the extension's.

pub use ferro_usage_lib_core;
pub use usage;

pub mod builder;
pub mod config;
#[cfg(feature = "cli-help")]
pub mod docs;
pub mod failure;
pub mod from_ruby;
pub mod gvl;
pub mod held;
#[cfg(feature = "manpage")]
pub mod manpage;
#[cfg(feature = "markdown")]
pub mod markdown;
pub mod miette;
pub mod model;
pub mod native;
pub mod options;
pub mod parse;
pub mod parser;
pub mod raise;
pub mod report;
pub mod spec;
pub mod to_ruby;
pub mod values;

pub use values::{Lent, RubyValue};

// The crates below usage-lib that other gems hold as shared libraries. rustc
// takes a crate from its shared library only where the code refers to the
// library's crate, and would otherwise build it into this one.
#[cfg(feature = "markdown")]
use ferro_bitflags_dylib as _;
use ferro_either_dylib as _;
#[cfg(feature = "validation")]
use ferro_libc_dylib as _;
use ferro_log_dylib as _;
use ferro_magnus_dylib as _;
use ferro_miette_dylib as _;
use ferro_num_traits_dylib as _;
use ferro_regex_dylib as _;
use ferro_serde_dylib as _;
use ferro_thiserror_dylib as _;
use ferro_winnow_dylib as _;
