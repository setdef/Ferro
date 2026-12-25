// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroStableDerefTraitDependent` with
//! magnus's code.

use std::sync::Arc;

// rustc links a crate only where the code refers to it, so these lines are
// what makes rustc take each crate from its shared library.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use first::First;
use magnus::{prelude::*, Error, Ruby};
use second::Second;
use stable_deref_trait::{CloneStableDeref, StableDeref};

/// The byte `value` derefs to.
fn byte<T: StableDeref<Target = u8>>(value: &T) -> u8 {
    **value
}

/// The byte a clone of `value` derefs to.
fn cloned_byte<T: CloneStableDeref<Target = u8>>(value: &T) -> u8 {
    byte(&value.clone())
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let sum = byte(&First(Box::new(1))) + byte(&Second(Box::new(2))) + cloned_byte(&Arc::new(3));
    ruby.define_module("FerroStableDerefTraitDependent")?
        .const_set("SUM", sum)?;
    Ok(())
}
