// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! A failure as ferro-usage_lib's Ruby reads one, and the fields of an
//! exception as the native layer reads them back
//! (`ferro_usage_lib_core`'s `failure.rs`).

use std::sync::OnceLock;

use ferro_usage_lib_core::failure::{Failure, Field};
use magnus::{prelude::*, Error, IntoValue, RArray, RString, Ruby, Symbol, TryConvert, Value};

use crate::native::NativeUsageErr;
use crate::report;

/// What a `Failure` is in Ruby.
pub trait Tagged {
    /// The `[:error, path, message, debug, fields]` Ruby reads.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the Array.
    fn to_ruby(&self, ruby: &Ruby) -> Result<RArray, Error>;
}

impl Tagged for Failure {
    fn to_ruby(&self, ruby: &Ruby) -> Result<RArray, Error> {
        let fields = ruby.ary_new();
        for field in &self.fields {
            fields.push(field_value(ruby, field)?)?;
        }
        Ok(ruby.ary_new_from_values(&[
            ruby.to_symbol("error").as_value(),
            ruby.str_new(&self.path).as_value(),
            ruby.str_new(&self.message).as_value(),
            ruby.str_new(&self.debug).as_value(),
            fields.as_value(),
        ]))
    }
}

/// A tagged Array: `[tag, values...]`.
fn tagged(ruby: &Ruby, tag: &str, values: &[Value]) -> Value {
    let array = ruby.ary_new_from_values(&[ruby.to_symbol(tag).as_value()]);
    for value in values {
        // An Array just made has room for any number of values.
        let _ = array.push(*value);
    }
    array.as_value()
}

/// A field as Ruby reads it: `nil`, a String, an Integer, or a tagged
/// Array (`[:names, [...]]`, `[:bytes, binary]`, `[:span, offset, len]`,
/// `[:named, name, source]`, `[:io, code, text]`, `[:path, bytes]`,
/// `[:error, ...]`, `[:report, answers, error]`).
fn field_value(ruby: &Ruby, field: &Field) -> Result<Value, Error> {
    Ok(match field {
        Field::Nil => ruby.qnil().as_value(),
        Field::Text(text) => ruby.str_new(text).as_value(),
        Field::Path(bytes) => tagged(ruby, "path", &[ruby.str_from_slice(bytes).as_value()]),
        Field::Int(number) => (*number).into_value_with(ruby),
        Field::Names(names) => tagged(
            ruby,
            "names",
            &[ruby
                .ary_from_iter(names.iter().map(|name| ruby.str_new(name)))
                .as_value()],
        ),
        Field::Bytes(bytes) => tagged(ruby, "bytes", &[ruby.str_from_slice(bytes).as_value()]),
        Field::Span(offset, len) => tagged(
            ruby,
            "span",
            &[
                (*offset).into_value_with(ruby),
                (*len).into_value_with(ruby),
            ],
        ),
        Field::Named(name, source) => tagged(
            ruby,
            "named",
            &[
                ruby.str_new(name).as_value(),
                ruby.str_new(source).as_value(),
            ],
        ),
        Field::Io(code, text) => tagged(
            ruby,
            "io",
            &[(*code).into_value_with(ruby), ruby.str_new(text).as_value()],
        ),
        Field::Error(failure) => failure.to_ruby(ruby)?.as_value(),
        Field::Report(report, kept) => {
            let error = kept.0.as_ref().map_or_else(
                || ruby.qnil().as_value(),
                |error| {
                    let native = ruby.obj_wrap(NativeUsageErr(OnceLock::from(error.clone())));
                    native.freeze();
                    native.as_value()
                },
            );
            tagged(ruby, "report", &[report::to_ruby(ruby, report)?, error])
        }
    })
}

/// A field Ruby gave, read back.
fn field_from(value: Value) -> Result<Field, Error> {
    if value.is_nil() {
        return Ok(Field::Nil);
    }
    if let Some(text) = RString::from_value(value) {
        return Ok(Field::Text(text.to_string()?));
    }
    let Some(array) = RArray::from_value(value) else {
        return Ok(Field::Int(usize::try_convert(value)?));
    };
    let tag: Symbol = array.entry(0)?;
    Ok(match tag.name()?.as_ref() {
        "names" => Field::Names(array.entry(1)?),
        "bytes" => Field::Bytes(array.entry(1)?),
        "path" => Field::Path(array.entry(1)?),
        "span" => Field::Span(array.entry(1)?, array.entry(2)?),
        "named" => Field::Named(array.entry(1)?, array.entry(2)?),
        "io" => Field::Io(array.entry(1)?, array.entry(2)?),
        _ => {
            let path: String = array.entry(1)?;
            let fields: RArray = array.entry(2)?;
            Field::Error(Box::new(Failure {
                path,
                message: String::new(),
                debug: String::new(),
                fields: fields_from(fields)?,
            }))
        }
    })
}

/// Fields Ruby gave, read back.
///
/// # Errors
///
/// The error magnus raises for a field that is none of the kinds a field
/// crosses as.
pub fn fields_from(fields: RArray) -> Result<Vec<Field>, Error> {
    fields.into_iter().map(field_from).collect()
}
