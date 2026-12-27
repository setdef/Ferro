// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Lending a place to a block, as the crate's `&mut` accessors lend one
//! (`gems/kdl/docs/contributors/design.md`, "Borrows").
//!
//! Ruby's accessor lends its receiver's place, yields a copy, and stores
//! the copy back when the block ends, through a function that ends the
//! loan and changes the place under one lock (`Loan::Ends`). While the
//! loan runs, every other change to the receiver raises `RuntimeError`,
//! from any thread, so no change made during the block is lost when the
//! copy is stored over it.

use crate::Raise;
use magnus::{function, prelude::*, typed_data::Obj, Error, RModule, Ruby, TryConvert, Value};

use crate::document::Document;
use crate::entry::Entry;
use crate::node::Node;
use crate::place::Holder;

/// Lends `native`'s place to the block of `method`, refusing a frozen one.
fn lent<T: Holder>(ruby: &Ruby, native: Obj<T>, method: String) -> Result<(), Error> {
    native.check_frozen()?;
    native
        .held()
        .lend(method)
        .map_err(|fault| fault.into_error(ruby))
}

/// `Native.lend`: lends the place of a native document, node, or entry to
/// the block of `method`, the Ruby method's name, which the `RuntimeError`
/// of a refused change names.
fn lend(ruby: &Ruby, native: Value, method: String) -> Result<(), Error> {
    if let Ok(document) = Obj::<Document>::try_convert(native) {
        lent(ruby, document, method)
    } else if let Ok(node) = Obj::<Node>::try_convert(native) {
        lent(ruby, node, method)
    } else {
        lent(ruby, Obj::<Entry>::try_convert(native)?, method)
    }
}

/// `Native.release`: ends a loan with nothing stored, as when the block
/// raised before it had a value to store.
fn release(native: Value) -> Result<(), Error> {
    if let Ok(document) = Obj::<Document>::try_convert(native) {
        document.held().release();
    } else if let Ok(node) = Obj::<Node>::try_convert(native) {
        node.held().release();
    } else {
        Obj::<Entry>::try_convert(native)?.held().release();
    }
    Ok(())
}

/// Defines `Native.lend` and `Native.release`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("lend", function!(lend, 2))?;
    native.define_singleton_method("release", function!(release, 1))?;
    Ok(())
}
