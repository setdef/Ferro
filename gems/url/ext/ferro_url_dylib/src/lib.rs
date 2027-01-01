// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! url as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that stand for its
//! `Url` and `OpaqueOrigin` (`gems/url/docs/contributors/design.md`).
//!
//! rustc links url into this library and exports its public symbols. A crate
//! that depends on this one, and on url, finds url already in a shared
//! library, so rustc links its code against this library rather than copying
//! url into the crate.
//!
//! magnus takes a Ruby object as a wrapped type only where the object's type
//! record is the one that type's `TypedData` answers (magnus 0.10.0
//! `src/r_typed_data.rs:363-403`). The record is a static of the crate that
//! wraps the type, so the types are here, in the one copy of the library in a
//! process: every Ferro gem's extension that takes or makes a `Url` then
//! shares one record, and each takes the values the others made
//! (`gems/url/docs/contributors/design.md`, "Wrapped types").

pub use url;

use std::ops::Deref;

use ferro_magnus_dylib::magnus;
use ferro_url_core::native_url::UrlCell;
use url::{OpaqueOrigin, Url};

// The crates below url that other gems hold as shared libraries. rustc takes
// a crate from its shared library only where the code refers to the
// library's crate, and would otherwise build it into this one.
use ferro_form_urlencoded_dylib as _;
use ferro_idna_dylib as _;
use ferro_percent_encoding_dylib as _;

/// The Ruby `Ferro::Url::Native::Url`, which `Ferro::Url::Url` holds.
///
/// It holds the `Url` in a `UrlCell`, which it derefs to, so that a gem that
/// takes a `Url` reads it under the same lock this gem changes it under.
#[magnus::wrap(
    class = "Ferro::Url::Native::Url",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeUrl(UrlCell);

impl NativeUrl {
    /// `url`, to wrap as a Ruby object.
    #[must_use]
    pub const fn new(url: Url) -> Self {
        Self(UrlCell::new(url))
    }
}

impl Deref for NativeUrl {
    type Target = UrlCell;

    fn deref(&self) -> &UrlCell {
        &self.0
    }
}

/// The `Url` a Ruby allocator makes (`UrlCell::default`).
impl Default for NativeUrl {
    fn default() -> Self {
        Self(UrlCell::default())
    }
}

/// The Ruby `Ferro::Url::Native::OpaqueOrigin`, which
/// `Ferro::Url::OpaqueOrigin` holds. url keeps its number private
/// (`src/origin.rs:115-117`), so Ruby holds the value itself.
#[magnus::wrap(
    class = "Ferro::Url::Native::OpaqueOrigin",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeOpaqueOrigin(pub OpaqueOrigin);
