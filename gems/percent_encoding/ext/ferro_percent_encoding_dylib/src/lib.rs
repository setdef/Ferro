// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding as a Rust shared library, the one copy that every Ferro
//! gem's extension in a process uses, with the Ruby object that stands for
//! its `AsciiSet` (`gems/percent_encoding/docs/contributors/design.md`).
//!
//! rustc links percent-encoding into this library and exports its public
//! symbols. A crate that depends on this one, and on percent-encoding,
//! finds percent-encoding already in a shared library, so rustc links its
//! code against this library rather than copying percent-encoding into
//! the crate.

pub use percent_encoding;

use ferro_magnus_dylib::magnus;
use percent_encoding::AsciiSet;

/// The Ruby `Ferro::PercentEncoding::AsciiSet`: percent-encoding's
/// `AsciiSet` (`src/ascii_set.rs:27-100`, at 2.3.2), wrapped.
///
/// magnus takes a Ruby object as this type only where the object's type
/// record is the one this type's `TypedData` answers (magnus 0.10.0
/// `src/r_typed_data.rs:363-403`). The record is a static of the crate that
/// wraps the type, so it is here, in the one copy of the library in a
/// process: every Ferro gem's extension that takes or makes a set then
/// shares one record, and each takes the sets the others made
/// (`gems/percent_encoding/docs/contributors/design.md`, "Wrapped types").
///
/// No method of the crate's changes a set, so ferro-percent_encoding
/// freezes each set as it makes one, and Ractors share it.
#[magnus::wrap(
    class = "Ferro::PercentEncoding::AsciiSet",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeAsciiSet(AsciiSet);

impl NativeAsciiSet {
    /// `set`, to wrap as a Ruby object.
    #[must_use]
    pub const fn new(set: AsciiSet) -> Self {
        Self(set)
    }

    /// The crate's set.
    #[must_use]
    pub const fn set(&self) -> &AsciiSet {
        &self.0
    }
}
