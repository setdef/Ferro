// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's `miette` module (usage-lib 7.6.0 `src/miette.rs`): its source
//! types and its errors as the Ruby objects that stand for them, and usage's
//! two other error types (`src/error.rs`).

use std::sync::Arc;

use ferro_usage_lib_core::failure::{rebuild, usage_err_of, Field};
use ferro_usage_lib_core::miette::chained;
use magnus::{prelude::*, typed_data::Obj, Error, RClass, Ruby, TryConvert, Value};
use usage::error::{EnumParseError, UsageErr};
use usage::miette::{self, MietteError, NamedSource, SourceOffset, SourceSpan};

use crate::failure::fields_from;
use crate::from_ruby::{gem_class_name, instance, member, FromRuby};
use crate::native::NativeUsageErr;
use crate::to_ruby::{at, data, ToRuby};

impl FromRuby for SourceSpan {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Miette::SourceSpan")?;
        let offset: usize = member(ruby, value, "offset")?;
        Ok(Self::from((offset, member(ruby, value, "len")?)))
    }
}

impl ToRuby for SourceSpan {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let pair = ruby
            .ary_new_from_values(&[self.offset(), self.len()].map(|each| ruby.into_value(each)));
        at(ruby, "Miette::SourceSpan")?.funcall("from", (pair,))
    }
}

impl FromRuby for SourceOffset {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Miette::SourceOffset")?;
        Ok(Self::from(member::<usize>(ruby, value, "value")?))
    }
}

/// usage's `SourceOffset` keeps its number to itself, and a span that starts
/// there gives it (`src/miette.rs:27-46`).
impl ToRuby for SourceOffset {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        at(ruby, "Miette::SourceOffset")?.funcall("from", (SourceSpan::new(*self, 0).offset(),))
    }
}

impl FromRuby for NamedSource<String> {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Miette::NamedSource")?;
        let name: String = member(ruby, value, "name")?;
        Ok(Self::new(name, member(ruby, value, "inner")?))
    }
}

impl ToRuby for NamedSource<String> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "Miette::NamedSource",
            &[self.name().to_ruby(ruby)?, self.inner().to_ruby(ruby)?],
        )
    }
}

/// The class path and fields of `value`, an exception of the class at `path`
/// or of a subclass of it.
fn error_parts(ruby: &Ruby, value: Value, path: &str) -> Result<(String, Vec<Field>), Error> {
    let value = instance(ruby, value, path)?;
    let class = gem_class_name(ruby, value)?;
    let path = class.trim_start_matches("Ferro::UsageLib::").to_owned();
    Ok((path, fields_from(value.funcall("native_fields", ())?)?))
}

/// The `TypeError` for an exception whose fields stand for no Rust value.
fn no_rust_value(ruby: &Ruby, path: &str) -> Error {
    Error::new(
        ruby.exception_type_error(),
        format!("Ferro::UsageLib::{path} has no Rust value for these fields"),
    )
}

/// The error of usage's that a Ruby `KdlError` or `TeraError` keeps.
fn kept(ruby: &Ruby, value: Value) -> Result<Option<Arc<UsageErr>>, Error> {
    let value = instance(ruby, value, "Error::UsageErr")?;
    let native: Option<Obj<NativeUsageErr>> = value.funcall("kept", ())?;
    Ok(native.and_then(|native| native.0.get().cloned()))
}

/// A `UsageErr` rebuilt from the exception's fields, or, for a `KdlError`,
/// from the error it keeps. A `TeraError` raises `TypeError`, since tera's
/// error has no `Clone`: take it as an `Arc<UsageErr>`.
impl FromRuby for UsageErr {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        if let Some(error) = kept(ruby, value)? {
            if let Self::KdlError(inner) = &*error {
                return Ok(Self::KdlError(inner.clone()));
            }
        }
        let (path, fields) = error_parts(ruby, value, "Error::UsageErr")?;
        usage_err_of(&path, &fields).ok_or_else(|| no_rust_value(ruby, &path))
    }
}

/// Any `UsageErr`, the very error the exception keeps where it keeps one.
impl FromRuby for Arc<UsageErr> {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        kept(ruby, value)?.map_or_else(|| UsageErr::from_ruby(ruby, value).map(Self::new), Ok)
    }
}

/// The error of type `T` that `value`, an exception of the class at `path`,
/// stands for.
fn rebuilt<T: std::error::Error + 'static>(
    ruby: &Ruby,
    value: Value,
    path: &str,
) -> Result<T, Error> {
    let (class, fields) = error_parts(ruby, value, path)?;
    rebuild(&class, &fields)
        .and_then(|error| error.downcast::<T>().ok())
        .map(|error| *error)
        .ok_or_else(|| no_rust_value(ruby, &class))
}

impl FromRuby for EnumParseError {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        rebuilt(ruby, value, "Error::EnumParseError")
    }
}

impl FromRuby for MietteError {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        rebuilt(ruby, value, "Miette::MietteError")
    }
}

/// The error a Ruby `Miette::Error` boxes: one of usage's as itself, and any
/// other exception, or none, as an error with its message, whose sources are
/// the exception's causes.
impl FromRuby for miette::Error {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let class = at(ruby, "Miette::Error")?;
        let value = instance(ruby, value, "Miette::Error")?;
        let inner: Value = value.funcall("downcast_ref", (ruby.class_object(),))?;
        let holds = |path: &str| -> Result<bool, Error> {
            Ok(inner.is_kind_of(RClass::try_convert(at(ruby, path)?)?))
        };
        if holds("Error::UsageErr")? {
            return UsageErr::from_ruby(ruby, inner).map(Self::from);
        }
        if holds("Error::EnumParseError")? {
            return EnumParseError::from_ruby(ruby, inner).map(Self::new);
        }
        if holds("Miette::MietteError")? {
            return MietteError::from_ruby(ruby, inner).map(Self::new);
        }
        let exception = if inner.is_nil() { value } else { inner };
        let messages: Vec<String> = class.funcall("messages_of", (exception,))?;
        chained(messages)
            .map(Self::new)
            .ok_or_else(|| no_rust_value(ruby, "Miette::Error"))
    }
}
