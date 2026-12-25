// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! `icu_locale_core` as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses
//! (`gems/icu_locale_core/docs/contributors/design.md`).

pub use icu_locale_core;

// icu_locale_core uses these four crates, and each has a shared library of
// its own. rustc takes a crate from its shared library only where the code
// refers to the library's crate, and would otherwise build it into this one.
use ferro_litemap_dylib as _;
use ferro_tinystr_dylib as _;
use ferro_writeable_dylib as _;
use ferro_zerovec_dylib as _;
