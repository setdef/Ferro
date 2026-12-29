// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! miette's `Diagnostic` trait (miette 7.6.0 `src/protocol.rs:20-70`), as
//! usage-lib 7.6.0 implements it for `UsageErr` (`src/error.rs:208-244`).
//!
//! A `Report` holds what the eight trait methods answer for one value, and
//! each answer comes from the crate's impl, or the trait's default where
//! usage-lib keeps it, so a release that changes one changes the gem's
//! answer with it. The `related` items and the `diagnostic_source` are
//! `&dyn Diagnostic` too, and a `Report` holds what the same eight methods
//! answer for each. Each answer is plain data that Ruby turns into the
//! value the translation table gives its type
//! (`docs/contributors/design/translation.md`, the row for a trait of
//! another crate): a boxed `Display` as its text, `Severity` by its
//! variant's name, a `LabeledSpan` as its label, offset, length, and
//! whether it is primary, and a `&dyn SourceCode` as the text it reads, with
//! the name it reports, if it has one.
//!
//! A `&dyn SourceCode` keeps its name, unlike ferro-kdl's, which answers the
//! text alone since kdl's sources have none: the text alone would drop the
//! name `NamedSource` exists to carry. A `&dyn Diagnostic` that `related`
//! yields is a Hash of the trait's answers, and two other forms lost: a Hash
//! of `KdlDiagnostic`'s public fields reaches them only through usage-lib's
//! hidden `kdl` module and leaves a caller to repeat usage-lib's defaults for
//! `message` and `label`, and a class of the gem's would name a type usage-lib
//! hides, which ferro-kdl's `KdlDiagnostic` already names for kdl.

use ferro_usage_lib_core::diagnostic::Report;
use ferro_usage_lib_dylib::report::to_ruby;
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};

use crate::failure::{fields_from, usage_err_of, Field};

/// `Native.error_report(path, fields)`: the report of the `UsageErr` the
/// class at `path` and its fields stand for, as `to_ruby` gives it, or
/// `nil` when the native layer cannot rebuild the error, as for a field
/// of the wrong kind or a variant that holds a value only the crate makes
/// (`KdlError`, `TeraError`), whose report the exception carries from the
/// moment it was raised.
fn error_report(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields: Vec<Field> = fields_from(fields)?;
    let report =
        crate::capture(move || usage_err_of(&path, &fields).map(|error| Report::of(&error)))
            .map_err(|panic| crate::panic_error(ruby, &panic))?;
    match report {
        None => Ok(ruby.qnil().as_value()),
        Some(Ok(report)) => to_ruby(ruby, &report),
        Some(Err(message)) => Err(Error::new(crate::base_error(ruby)?, message)),
    }
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_report", function!(error_report, 2))
}
