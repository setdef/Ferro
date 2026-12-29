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
pub use ferro_usage_lib_dylib::failure::{fields_from, Tagged};
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};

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
