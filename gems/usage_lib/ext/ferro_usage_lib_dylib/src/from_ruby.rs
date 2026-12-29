// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! A Ruby value as one of usage's field types, for the writers: the reverse of
//! `ToRuby`.
//!
//! Each conversion raises what Ruby raises for the same mistake: a String goes
//! through the gem's `Arguments.string`, as every String argument does; a wrong
//! class raises `TypeError` as `wrong argument type Integer (expected true or
//! false)`; an Integer out of the Rust type's range raises magnus's
//! `RangeError`.

use std::collections::BTreeMap;
use std::path::PathBuf;

use indexmap::IndexMap;
use magnus::{prelude::*, r_hash::ForEach, Error, RArray, RHash, Ruby, TryConvert, Value};

use crate::to_ruby::at;

/// A Ruby value as a Rust one.
pub trait FromRuby: Sized {
    /// The Rust value `value` stands for.
    ///
    /// # Errors
    ///
    /// The exception Ruby raises for the same mistake (the module's
    /// documentation).
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error>;
}

/// The `TypeError` for `value`, which is not `expected`.
#[must_use]
pub fn wrong_type(ruby: &Ruby, value: Value, expected: &str) -> Error {
    let class = value.class().inspect();
    Error::new(
        ruby.exception_type_error(),
        format!("wrong argument type {class} (expected {expected})"),
    )
}

/// The value of a field of `T`, for the field `_field` picks: lets a
/// writer convert before taking the lock, with the type its field has.
///
/// # Errors
///
/// What `F::from_ruby` raises.
pub fn field_value<T, F: FromRuby>(
    ruby: &Ruby,
    value: Value,
    _field: impl Fn(&T) -> &F,
) -> Result<F, Error> {
    F::from_ruby(ruby, value)
}

/// `value`, which must be an instance of the class at `path` under
/// `Ferro::UsageLib`, or `TypeError`.
///
/// # Errors
///
/// `TypeError` for an object of another class.
pub fn instance(ruby: &Ruby, value: Value, path: &str) -> Result<Value, Error> {
    let class = at(ruby, path)?;
    if value.funcall::<_, _, bool>("is_a?", (class,))? {
        Ok(value)
    } else {
        Err(wrong_type(ruby, value, &format!("Ferro::UsageLib::{path}")))
    }
}

/// The name of `value`'s class in this gem: its own, or its nearest
/// ancestor's when it is an instance of a subclass, named or anonymous, so
/// that a subclass's instance is read as the variant it extends.
///
/// # Errors
///
/// `TypeError` for an object of a class that isn't this gem's.
pub fn gem_class_name(ruby: &Ruby, value: Value) -> Result<String, Error> {
    let mut class: Option<Value> = Some(value.class().as_value());
    while let Some(current) = class {
        let name: Option<String> = current.funcall("name", ())?;
        if let Some(name) = name.filter(|name| name.starts_with("Ferro::UsageLib::")) {
            return Ok(name);
        }
        class = current.funcall("superclass", ())?;
    }
    Err(wrong_type(
        ruby,
        value,
        "an instance of a Ferro::UsageLib class",
    ))
}

/// The member `name` of `value`, a `Data` of this gem's.
///
/// # Errors
///
/// What `T::from_ruby` raises.
pub fn member<T: FromRuby>(ruby: &Ruby, value: Value, name: &str) -> Result<T, Error> {
    T::from_ruby(ruby, value.funcall(name, ())?)
}

impl FromRuby for String {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let utf8: Value = at(ruby, "Arguments")?.funcall("string", (value,))?;
        Self::try_convert(utf8)
    }
}

impl FromRuby for bool {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        if value.is_kind_of(ruby.class_true_class()) {
            Ok(true)
        } else if value.is_kind_of(ruby.class_false_class()) {
            Ok(false)
        } else {
            Err(wrong_type(ruby, value, "true or false"))
        }
    }
}

impl FromRuby for char {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let text = String::from_ruby(ruby, value)?;
        let mut chars = text.chars();
        match (chars.next(), chars.next()) {
            (Some(one), None) => Ok(one),
            _ => Err(Error::new(
                ruby.exception_type_error(),
                format!("{text:?} is not one character, as a char is"),
            )),
        }
    }
}

macro_rules! integer {
    ($($type:ty),+) => {$(
        impl FromRuby for $type {
            fn from_ruby(_ruby: &Ruby, value: Value) -> Result<Self, Error> {
                Self::try_convert(value)
            }
        }
    )+};
}

integer!(usize, i64, u8);

impl FromRuby for PathBuf {
    fn from_ruby(_ruby: &Ruby, value: Value) -> Result<Self, Error> {
        Self::try_convert(value)
    }
}

impl<T: FromRuby> FromRuby for Option<T> {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        if value.is_nil() {
            Ok(None)
        } else {
            T::from_ruby(ruby, value).map(Some)
        }
    }
}

impl<T: FromRuby> FromRuby for Vec<T> {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        RArray::try_convert(value)?
            .into_iter()
            .map(|item| T::from_ruby(ruby, item))
            .collect()
    }
}

impl<A: FromRuby, B: FromRuby> FromRuby for (A, B) {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let pair = RArray::try_convert(value)?;
        if pair.len() != 2 {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("wrong array length (given {}, expected 2)", pair.len()),
            ));
        }
        Ok((
            A::from_ruby(ruby, pair.entry(0)?)?,
            B::from_ruby(ruby, pair.entry(1)?)?,
        ))
    }
}

/// A Hash's entries in its order, keys and values converted.
fn entries<K: FromRuby, V: FromRuby>(ruby: &Ruby, value: Value) -> Result<Vec<(K, V)>, Error> {
    let hash = RHash::try_convert(value)?;
    let mut pairs = Vec::with_capacity(hash.len());
    hash.foreach(|key: Value, value: Value| {
        pairs.push((K::from_ruby(ruby, key)?, V::from_ruby(ruby, value)?));
        Ok(ForEach::Continue)
    })?;
    Ok(pairs)
}

impl<K: FromRuby + std::hash::Hash + Eq, V: FromRuby> FromRuby for IndexMap<K, V> {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        Ok(entries(ruby, value)?.into_iter().collect())
    }
}

impl<K: FromRuby + Ord, V: FromRuby> FromRuby for BTreeMap<K, V> {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        Ok(entries(ruby, value)?.into_iter().collect())
    }
}
