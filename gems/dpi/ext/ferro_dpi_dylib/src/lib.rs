// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! dpi as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the conversions of its values to and
//! from Ruby's and the exceptions its panics become
//! (`gems/dpi/docs/contributors/design.md`).
//!
//! A crate that depends on this one, and on dpi, finds dpi already in a
//! shared library, so rustc links its code against this library rather than
//! copying dpi into the crate. dpi's functions are generic or marked
//! `#[inline]`, so they are compiled into each crate that calls them.

pub use dpi;
pub use ferro_dpi_core;

mod error;
mod values;

pub use error::{caught, raised};
pub use values::{RubyInto, RubyPixel, RubyValue};
