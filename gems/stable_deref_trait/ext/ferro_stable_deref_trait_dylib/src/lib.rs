// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `stable_deref_trait` as a Rust shared library, the one copy that every
//! Ferro gem whose Rust uses it compiles against
//! (`gems/stable_deref_trait/docs/contributors/design.md`).
//!
//! The crate is two marker traits and their impls, which compile to no
//! machine code. The library carries Rust's metadata for them, so rustc
//! takes the crate from here for every crate that depends on this one.

pub use stable_deref_trait;
