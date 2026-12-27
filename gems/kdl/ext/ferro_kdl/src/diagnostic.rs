// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! miette's `Diagnostic` trait (miette 7.6.0 `src/protocol.rs:20-70`), as
//! kdl implements it for `KdlError` (kdl 6.7.1 `src/error.rs:52-62`),
//! `KdlDiagnostic` (`:99-118`), and `de::Error` (`src/de.rs:287-313`).
//!
//! Ruby asks for the answers of all eight trait methods at once, and each
//! comes from the crate's impl, or the trait's default where kdl keeps it,
//! so a release that changes one changes the gem's answer with it. Each
//! answer crosses as the Ruby value the translation table gives its type
//! (`docs/contributors/design/translation.md`, the row for a trait of
//! another crate): a boxed `Display` as its text, `Severity` by its
//! variant's name, a `LabeledSpan` as its label, offset, length, and
//! whether it is primary, the `&dyn SourceCode` as the whole text it reads,
//! and each `&dyn Diagnostic` as the `KdlDiagnostic` behind it
//! (`gems/kdl/docs/contributors/design.md`,
//! "How the halves divide the work").

use crate::error::{self, Fields};
use crate::Raise;
use crate::{base_error, capture, document, Panic};
use ferro_kdl_core::diagnostic::Answers;
use kdl::KdlDiagnostic;
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};
use miette::Diagnostic;

/// A `KdlDiagnostic` as Ruby makes one: its input, and the six fields
/// `document.rs` sends for one.
fn kdl_diagnostic(ruby: &Ruby, diagnostic: &KdlDiagnostic) -> Value {
    ruby.ary_new_from_values(&[
        ruby.str_new(&diagnostic.input).as_value(),
        document::diagnostic(ruby, diagnostic),
    ])
    .as_value()
}

/// The answers for `diagnostic`, as `into_value` gives them, with
/// a panic or an answer the gem has no Ruby value for raised as the gem's
/// base `Error`.
pub fn answers(ruby: &Ruby, diagnostic: &dyn Diagnostic) -> Result<Value, Error> {
    let answered = capture(|| Answers::of(diagnostic))
        .map_err(|panic: Panic| panic.into_error(ruby))?
        .map_err(|message| match base_error(ruby) {
            Ok(class) => Error::new(class, message),
            Err(error) => error,
        })?;
    into_value(answered, ruby)
}

/// The trait's answers for the `KdlError` the text and the diagnostics'
/// fields stand for (`src/error.rs:52-62`).
fn error_answers(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    answers(ruby, &error::kdl_error(ruby, input, diagnostics)?)
}

/// The trait's answers for the `KdlDiagnostic` the fields stand for
/// (`src/error.rs:99-118`).
fn diagnostic_answers(ruby: &Ruby, fields: Fields) -> Result<Value, Error> {
    answers(ruby, &error::diagnostic(ruby, fields)?)
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_answers", function!(error_answers, 2))?;
    native.define_singleton_method("diagnostic_answers", function!(diagnostic_answers, 1))
}

/// The Ruby Array `Diagnosis` reads (`lib/ferro/kdl/internal/diagnosis.rb`).
fn into_value(answered: Answers, ruby: &Ruby) -> Result<Value, Error> {
    let text = |text: Option<String>| -> Value {
        text.map_or_else(
            || ruby.qnil().as_value(),
            |text| ruby.str_new(&text).as_value(),
        )
    };
    let labels = match answered.labels {
        None => ruby.qnil().as_value(),
        Some(labels) => {
            let array = ruby.ary_new();
            for labeled in labels {
                array.push(ruby.ary_new_from_values(&[
                    text(labeled.label().map(str::to_owned)),
                    ruby.into_value(labeled.offset()),
                    ruby.into_value(labeled.len()),
                    ruby.into_value(labeled.primary()),
                ]))?;
            }
            array.as_value()
        }
    };
    let related = match answered.related {
        None => ruby.qnil().as_value(),
        Some(related) => {
            let array = ruby.ary_new();
            for diagnostic in &related {
                array.push(kdl_diagnostic(ruby, diagnostic))?;
            }
            array.as_value()
        }
    };
    let source = answered.diagnostic_source.as_ref().map_or_else(
        || ruby.qnil().as_value(),
        |diagnostic| kdl_diagnostic(ruby, diagnostic),
    );
    // miette's `Severity` is read by its `Debug` text, the variant's
    // name, as `document.rs` reads a diagnostic's.
    let severity = answered.severity.map_or_else(
        || ruby.qnil().as_value(),
        |severity| ruby.to_symbol(format!("{severity:?}")).as_value(),
    );
    Ok(ruby
        .ary_new_from_values(&[
            text(answered.code),
            severity,
            text(answered.help),
            text(answered.url),
            text(answered.source_code),
            labels,
            related,
            source,
        ])
        .as_value())
}
