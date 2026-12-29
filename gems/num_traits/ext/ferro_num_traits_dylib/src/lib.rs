// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! num-traits as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses
//! (`gems/num_traits/docs/contributors/design.md`).
//!
//! rustc links num-traits into this library and exports its public symbols.
//! A crate that depends on this one, and on num-traits, finds num-traits
//! already in a shared library, so rustc links its code against this
//! library rather than copying num-traits into the crate.

pub use num_traits;
