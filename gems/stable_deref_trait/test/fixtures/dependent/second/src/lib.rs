// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A type that implements `StableDeref`. Its functions are inline, so the
//! extension doesn't import code from this library.

use std::ops::Deref;

use ferro_stable_deref_trait_dylib as _;
use stable_deref_trait::StableDeref;

/// A byte on the heap, where it stays when the value moves.
pub struct Second(pub Box<u8>);

impl Deref for Second {
    type Target = u8;

    #[inline]
    fn deref(&self) -> &u8 {
        &self.0
    }
}

// SAFETY: deref answers the Box's contents, whose address a move of the
// value leaves alone (stable_deref_trait 1.2.1 src/lib.rs, StableDeref).
unsafe impl StableDeref for Second {}
