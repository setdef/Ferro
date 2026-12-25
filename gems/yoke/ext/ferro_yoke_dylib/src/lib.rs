// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! yoke as a Rust shared library, the one that every Ferro gem's extension
//! in a process uses (`gems/yoke/docs/contributors/design.md`).
//!
//! yoke's functions are generic or inline, so the library holds one item of
//! the crate and no function of it: the static that stands for `None` in a
//! `CartableOptionPointer`. A crate built against this library that uses a
//! `CartableOptionPointer` reads that one static.

pub use yoke;

// yoke's traits come from stable_deref_trait and zerofrom. rustc takes a
// crate from its shared library only where the code refers to the library's
// crate, and would otherwise build each into this one.
use ferro_stable_deref_trait_dylib as _;
use ferro_zerofrom_dylib as _;
