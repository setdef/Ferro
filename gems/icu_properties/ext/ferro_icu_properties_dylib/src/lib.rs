// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! `icu_properties` as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/icu_properties/docs/contributors/design.md`).

pub use icu_properties;

// icu_properties uses these six crates, and each has a shared library of its
// own. rustc takes a crate from its shared library only where the code refers
// to the library's crate, and would otherwise build it into this one.
use ferro_icu_collections_dylib as _;
use ferro_icu_locale_core_dylib as _;
use ferro_icu_properties_data_dylib as _;
use ferro_icu_provider_dylib as _;
use ferro_zerotrie_dylib as _;
use ferro_zerovec_dylib as _;
