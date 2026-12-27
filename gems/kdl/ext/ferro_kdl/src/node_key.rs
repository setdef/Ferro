// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! `NodeKey` (kdl 6.7.1 `src/node.rs:754-779`).
//!
//! Ruby holds a `NodeKey` as a frozen variant object, and the native layer
//! reads one as `[tag, field]`: `Key` is 0 and holds a `Native::Identifier`,
//! and `Index` is 1 and holds an Integer.

use crate::capture;
use crate::identifier::Identifier;
use crate::Raise;
use kdl::NodeKey;
use magnus::{function, prelude::*, Error, RModule, Ruby, TryConvert, Value};

/// The key `(tag, field)` stands for.
pub fn key_of((tag, field): (usize, Value)) -> Result<NodeKey, Error> {
    Ok(if tag == 0 {
        NodeKey::Key(<&Identifier>::try_convert(field)?.0.clone())
    } else {
        NodeKey::Index(usize::try_convert(field)?)
    })
}

/// `integer`, converted to Rust's `usize`: the Integer itself, or the
/// `RangeError` magnus raises for a negative one or one outside `usize`.
const fn usize_of(integer: usize) -> usize {
    integer
}

/// `NodeKey`'s `Debug` (`src/node.rs:755`).
fn debug(ruby: &Ruby, key: (usize, Value)) -> Result<String, Error> {
    let key = key_of(key)?;
    capture(|| format!("{key:?}")).map_err(|panic| panic.into_error(ruby))
}

/// Defines the functions on `Native` that `NodeKey` uses.
pub fn define(_ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("usize", function!(usize_of, 1))?;
    native.define_singleton_method("node_key_debug", function!(debug, 1))?;
    Ok(())
}
