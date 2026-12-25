// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! `icu_provider` as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/icu_provider/docs/contributors/design.md`).

pub use icu_provider;

// icu_provider uses these seven crates, and each has a shared library of its
// own. rustc takes a crate from its shared library only where the code refers
// to the library's crate, and would otherwise build it into this one.
use ferro_icu_locale_core_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_writeable_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerotrie_dylib as _;
use ferro_zerovec_dylib as _;
