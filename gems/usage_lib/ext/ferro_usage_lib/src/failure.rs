// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's errors as Ruby reads them: `UsageErr` (`src/error.rs:10-169`),
//! `EnumParseError` (`:6-8`), and the `miette` module's `Error` and
//! `MietteError` (`src/miette.rs:104-176`), with the `SourceSpan` and
//! `NamedSource` they carry (`:11-77`).
//!
//! A failure crosses as `[:error, path, message, debug, fields]`: the class
//! path under `Ferro::UsageLib`, the crate's `Display` and `Debug` texts, and
//! the variant's fields in the crate's order, each a plain value or a tagged
//! Array (`Field`). Ruby builds the exception. An error built in Ruby crosses
//! back as its path and fields, and `rebuild` makes the Rust value again to
//! give its texts.

pub use ferro_usage_lib_core::failure::{
    classify, enum_parse_error, rebuild, usage_err_of, Failure, Field,
};
use ferro_usage_lib_core::failure::{named_source_debug, offset_debug, span_debug};
use magnus::{
    function, prelude::*, Error, IntoValue, RArray, RModule, RString, Ruby, Symbol, TryConvert,
    Value,
};

use crate::diagnostic;

/// What a `Failure` is in Ruby.
pub trait Tagged {
    /// The `[:error, path, message, debug, fields]` Ruby reads.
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
/// `[:error, ...]`).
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
        Field::Report(report) => diagnostic::to_ruby(ruby, report)?,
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
pub fn fields_from(fields: RArray) -> Result<Vec<Field>, Error> {
    fields.into_iter().map(field_from).collect()
}

/// `Native.error_texts(path, fields)`: the `Display` and `Debug` texts of
/// the error an exception built in Ruby stands for, or `nil` when the
/// native layer cannot rebuild it, as for a field of the wrong kind.
fn error_texts(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields = fields_from(fields)?;
    let rebuilt = crate::capture(move || {
        rebuild(&path, &fields).map(|error| (error.to_string(), format!("{error:?}")))
    });
    Ok(match rebuilt {
        Ok(Some((message, debug))) => ruby
            .ary_new_from_values(&[
                ruby.str_new(&message).as_value(),
                ruby.str_new(&debug).as_value(),
            ])
            .as_value(),
        _ => ruby.qnil().as_value(),
    })
}

pub fn init(_ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_texts", function!(error_texts, 2))?;
    native.define_singleton_method("span_debug", function!(span_debug, 2))?;
    native.define_singleton_method("offset_debug", function!(offset_debug, 1))?;
    native.define_singleton_method("named_source_debug", function!(named_source_debug, 2))?;
    Ok(())
}
