// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's field types as Ruby reads them: the reverse of `FromRuby`.

use std::path::PathBuf;

use magnus::{prelude::*, Error, IntoValue, Ruby, Value};

use crate::raise::gem;

/// A Rust value as Ruby reads it (`gems/usage_lib/docs/contributors/design.md`,
/// "Owned values").
pub trait ToRuby {
    /// A frozen copy, deeply: what a reader answers, as Rust's `&` lets a
    /// caller read a field and not write through it.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the value.
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error>;
}

/// A frozen String of `text`.
fn frozen_str(ruby: &Ruby, text: &str) -> Value {
    let string = ruby.str_new(text);
    string.freeze();
    string.as_value()
}

impl ToRuby for String {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen_str(ruby, self))
    }
}

impl ToRuby for &str {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen_str(ruby, self))
    }
}

impl ToRuby for char {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let mut buffer = [0; 4];
        Ok(frozen_str(ruby, self.encode_utf8(&mut buffer)))
    }
}

/// A path as Ruby text: UTF-8, as every String this gem answers is, where the
/// path is valid UTF-8, and otherwise its bytes, as magnus converts a path,
/// since no UTF-8 String holds them. magnus alone tags a Windows path with the
/// filesystem's encoding.
fn path_text(ruby: &Ruby, path: &std::path::Path) -> Value {
    path.to_str().map_or_else(
        || path.to_path_buf().into_value_with(ruby),
        |text| ruby.str_new(text).as_value(),
    )
}

impl ToRuby for PathBuf {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let path = path_text(ruby, self);
        path.freeze();
        Ok(path)
    }
}

macro_rules! plain {
    ($($type:ty),+) => {$(
        impl ToRuby for $type {
            fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
                Ok((*self).into_value_with(ruby))
            }
        }
    )+};
}

plain!(bool, usize, i64);

impl<T: ToRuby> ToRuby for Option<T> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        self.as_ref()
            .map_or_else(|| Ok(ruby.qnil().as_value()), |value| value.to_ruby(ruby))
    }
}

impl<A: ToRuby, B: ToRuby> ToRuby for (A, B) {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let pair = ruby.ary_new_from_values(&[self.0.to_ruby(ruby)?, self.1.to_ruby(ruby)?]);
        pair.freeze();
        Ok(pair.as_value())
    }
}

impl<T: ToRuby> ToRuby for Vec<T> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        list(ruby, self.iter())
    }
}

/// An Array of `items`, frozen.
///
/// # Errors
///
/// An exception raised as Ruby makes the Array.
pub fn list<'a, T: ToRuby + 'a>(
    ruby: &Ruby,
    items: impl IntoIterator<Item = &'a T>,
) -> Result<Value, Error> {
    let array = ruby.ary_new();
    for item in items {
        array.push(item.to_ruby(ruby)?)?;
    }
    array.freeze();
    Ok(array.as_value())
}

/// A Hash of `entries` with String keys, in their order, frozen: an
/// `IndexMap` or `BTreeMap` of usage's.
///
/// # Errors
///
/// An exception raised as Ruby makes the Hash.
pub fn map<'a, T: ToRuby + 'a>(
    ruby: &Ruby,
    entries: impl IntoIterator<Item = (&'a String, &'a T)>,
) -> Result<Value, Error> {
    let hash = ruby.hash_new();
    for (key, value) in entries {
        hash.aset(ruby.str_new(key), value.to_ruby(ruby)?)?;
    }
    hash.freeze();
    Ok(hash.as_value())
}

/// The class or module at `path` under `Ferro::UsageLib`.
///
/// # Errors
///
/// An exception raised as Ruby looks it up.
pub fn at(ruby: &Ruby, path: &str) -> Result<Value, Error> {
    let root = gem(ruby)?.as_value();
    path.split("::").try_fold(root, |namespace, name| {
        namespace.funcall::<_, _, Value>("const_get", (name, false))
    })
}

/// A Ruby `Data` value of the class at `path`, from its members in order.
///
/// # Errors
///
/// An exception raised as Ruby makes the value.
pub fn data(ruby: &Ruby, path: &str, members: &[Value]) -> Result<Value, Error> {
    at(ruby, path)?.funcall("new", members)
}

/// A frozen object of a wrapped class.
pub fn frozen<T: magnus::TypedData>(ruby: &Ruby, value: T) -> Value {
    let object = ruby.obj_wrap(value);
    object.freeze();
    object.as_value()
}
