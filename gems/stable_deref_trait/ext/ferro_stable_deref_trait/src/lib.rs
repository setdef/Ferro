// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-stable_deref_trait.
//!
//! rustc links this extension with `stable_deref_trait`'s shared library,
//! `ferro_stable_deref_trait_dylib`, and with the shared libraries of
//! magnus, bytes, rb-sys, and Rust's standard library. The extension refers
//! to nothing in the first, which has no code
//! (`gems/stable_deref_trait/docs/contributors/design.md`, "What each
//! system loads").
//!
//! The extension defines `Ferro::StableDerefTrait::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It reaches Ruby through magnus.

use ferro_magnus_dylib::magnus::{self, Error, Module, Ruby};
// rustc links a crate only where the code refers to it.
use ferro_stable_deref_trait_dylib as _;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("StableDerefTrait")?
        .define_module("Native")?;
    Ok(())
}
