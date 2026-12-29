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

use ferro_kdl_dylib::parts::{answers, diagnostic_of, error_of, Fields};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

/// The trait's answers for the `KdlError` the text and the diagnostics'
/// fields stand for (`src/error.rs:52-62`).
fn error_answers(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    answers(ruby, &error_of(ruby, input, diagnostics)?)
}

/// The trait's answers for the `KdlDiagnostic` the fields stand for
/// (`src/error.rs:99-118`).
fn diagnostic_answers(ruby: &Ruby, fields: Fields) -> Result<Value, Error> {
    answers(ruby, &diagnostic_of(ruby, fields)?)
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_answers", function!(error_answers, 2))?;
    native.define_singleton_method("diagnostic_answers", function!(diagnostic_answers, 1))
}
