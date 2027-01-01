// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! idna as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby object that stands for its
//! `AsciiDenyList` (`gems/idna/docs/contributors/design.md`).
//!
//! rustc links idna, and `idna_adapter`, `icu_normalizer`, and
//! `icu_normalizer_data`, which only idna uses, into this library, and
//! exports their public symbols. A crate that depends on this one, and on idna, finds
//! idna already in a shared library, so rustc links its code against this
//! library rather than copying idna into the crate.

pub use idna;

use ferro_magnus_dylib::magnus;
use idna::uts46::AsciiDenyList;

// The crates below idna that other gems hold as shared libraries. rustc
// takes a crate from its shared library only where the code refers to the
// library's crate, and would otherwise build it into this one.
use ferro_icu_collections_dylib as _;
use ferro_icu_properties_dylib as _;
use ferro_icu_provider_dylib as _;
use ferro_smallvec_dylib as _;
use ferro_utf8_iter_dylib as _;
use ferro_zerovec_dylib as _;

/// The Ruby `Ferro::Idna::Native::AsciiDenyList`, which
/// `Ferro::Idna::Uts46::AsciiDenyList` holds.
///
/// idna's `AsciiDenyList` keeps its bits private (`src/uts46.rs:269-274`),
/// so Ruby holds the value itself. It is `Copy` and nothing changes it, so
/// a frozen one is shareable.
///
/// magnus takes a Ruby object as this type only where the object's type
/// record is the one this type's `TypedData` answers (magnus 0.10.0
/// `src/r_typed_data.rs:363-403`). The record is a static of the crate that
/// wraps the type, so it is here, in the one copy of the library in a
/// process: every Ferro gem's extension that takes or makes a deny list
/// then shares one record, and each takes the deny lists the others made
/// (`gems/idna/docs/contributors/design.md`, "Wrapped types").
#[magnus::wrap(
    class = "Ferro::Idna::Native::AsciiDenyList",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct DenyList(pub AsciiDenyList);
