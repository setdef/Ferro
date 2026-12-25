// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! zerotrie as a Rust shared library, the one that every Ferro gem's
//! extension in a process uses (`gems/zerotrie/docs/contributors/design.md`).

pub use zerotrie;

// zerotrie takes LiteMap from litemap, Yokeable from yoke, ZeroFrom from
// zerofrom, and ZeroVec from zerovec. rustc takes a crate from its shared
// library only where the code refers to the library's crate, and would
// otherwise build each into this one.
use ferro_litemap_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerovec_dylib as _;
