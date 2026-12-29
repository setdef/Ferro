// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! `miette` as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses (`gems/miette/docs/contributors/design.md`).
//!
//! rustc links `miette` into this library and exports its public symbols, and
//! takes cfg-if and unicode-width from their gems' libraries. A crate that
//! depends on this one, and on `miette`, finds `miette` already in a shared
//! library, so rustc links its code against this library rather than copying
//! `miette` into the crate.

// rustc takes a crate from a shared library only where the code names the
// library's crate.
use ferro_cfg_if_dylib as _;
use ferro_unicode_width_dylib as _;

pub use miette;
