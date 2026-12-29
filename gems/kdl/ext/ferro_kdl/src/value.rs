// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! `KdlValue` (kdl 6.7.1 `src/value.rs`) and the conversions the gem's
//! other values share.
//!
//! Ruby holds a `KdlValue` as a frozen variant object, and the native layer
//! reads one as `[tag, field]`: the tag is the variant's place in the
//! enum's declaration (`String` 0, `Integer` 1, `Float` 2, `Bool` 3, `Null`
//! 4), which is also the order the derived `PartialOrd` sorts them in. The
//! functions here rebuild the crate's value from that pair and call the
//! crate's own methods on it, so what Ruby answers cannot drift from the
//! crate (`gems/kdl/docs/contributors/design.md`, "Values").

use crate::Raise;
use crate::{capture, digest};
use ferro_kdl_core::value::order;
use ferro_kdl_dylib::parts::value_of;
use kdl::KdlValue;
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

/// Runs a call into kdl, raising a caught panic as the gem's base `Error`.
fn guarded<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    capture(call).map_err(|panic| panic.into_error(ruby))
}

/// `text`, as magnus converts a String for Rust's `String` (the encoding
/// rules of `sig/ferro/kdl.rbs`, "Text arguments"): a new String in UTF-8.
const fn text(text: String) -> String {
    text
}

/// `integer`, converted to Rust's `i128` and back: the Integer itself, or
/// the `RangeError` magnus raises for one outside `i128`.
const fn i128_of(integer: i128) -> i128 {
    integer
}

/// `KdlValue`'s `Display` (`src/value.rs:132-154`).
fn to_s(ruby: &Ruby, value: (usize, Value)) -> Result<String, Error> {
    let value = value_of(value)?;
    guarded(ruby, || value.to_string())
}

/// `KdlValue`'s `Debug` (`src/value.rs:4`).
fn debug(ruby: &Ruby, value: (usize, Value)) -> Result<String, Error> {
    let value = value_of(value)?;
    guarded(ruby, || format!("{value:?}"))
}

/// `KdlValue`'s `PartialEq` (`src/value.rs:36-46`), which compares NaN as 0.0
/// and an infinity as the largest finite Float.
fn eq(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    let (left, right) = (value_of(left)?, value_of(right)?);
    guarded(ruby, || left == right)
}

/// `KdlValue`'s `Hash` (`src/value.rs:50-65`), through std's default hasher.
fn hash(ruby: &Ruby, value: (usize, Value)) -> Result<i64, Error> {
    let value = value_of(value)?;
    guarded(ruby, || digest(&value))
}

/// `KdlValue`'s derived `PartialOrd::partial_cmp` (`src/value.rs:4`).
fn partial_cmp(
    ruby: &Ruby,
    left: (usize, Value),
    right: (usize, Value),
) -> Result<Option<i8>, Error> {
    let (left, right) = (value_of(left)?, value_of(right)?);
    guarded(ruby, || order(left.partial_cmp(&right)))
}

/// `PartialOrd::lt`, `le`, `gt`, or `ge` of the two values.
fn compare(
    ruby: &Ruby,
    left: (usize, Value),
    right: (usize, Value),
    operator: fn(&KdlValue, &KdlValue) -> bool,
) -> Result<bool, Error> {
    let (left, right) = (value_of(left)?, value_of(right)?);
    guarded(ruby, || operator(&left, &right))
}

fn lt(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::lt)
}

fn le(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::le)
}

fn gt(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::gt)
}

fn ge(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::ge)
}

/// Defines the functions on `Native` that `KdlValue` and the other values
/// use.
pub fn define(_ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("text", function!(text, 1))?;
    native.define_singleton_method("i128", function!(i128_of, 1))?;
    native.define_singleton_method("value_to_s", function!(to_s, 1))?;
    native.define_singleton_method("value_debug", function!(debug, 1))?;
    native.define_singleton_method("value_eq", function!(eq, 2))?;
    native.define_singleton_method("value_hash", function!(hash, 1))?;
    native.define_singleton_method("value_cmp", function!(partial_cmp, 2))?;
    native.define_singleton_method("value_lt", function!(lt, 2))?;
    native.define_singleton_method("value_le", function!(le, 2))?;
    native.define_singleton_method("value_gt", function!(gt, 2))?;
    native.define_singleton_method("value_ge", function!(ge, 2))?;
    Ok(())
}
