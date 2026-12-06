// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Debug` for `KdlError` and `KdlDiagnostic` (kdl 6.7.1 `src/error.rs:36`
//! and `:67`).
//!
//! Both derive `Debug`, and the derive prints miette's `SourceSpan` and
//! `Severity`, which only miette builds. So Ruby sends the fields of the
//! value it holds, and this builds the crate's value from them and formats
//! it, so a `KdlError` made by hand has the crate's `Debug` text too
//! (`gems/kdl/docs/contributors/design.md`,
//! "How the halves divide the work"). A diagnostic crosses
//! as a tuple of its input, its span as the three numbers `span.rs` reads,
//! its three optional texts, and its severity's name.

use std::sync::Arc;

use kdl::{KdlDiagnostic, KdlError};
use magnus::{function, prelude::*, Error, RModule, Ruby};
use miette::Severity;

use crate::span::Span;
use crate::{capture, Panic};

/// A diagnostic as Ruby sends it: `input`, the span's `first`, `second`,
/// and `shape` (`span.rs`), `message`, `label`, `help`, and the severity's
/// name.
pub type Fields = (
    String,
    usize,
    usize,
    usize,
    Option<String>,
    Option<String>,
    Option<String>,
    String,
);

/// The severity named `name`, one of the three variants of miette's
/// `Severity` (miette 7.6.0 `src/protocol.rs:186-198`). Anything else is
/// refused with `ArgumentError`, since the enum has no other value.
fn severity(ruby: &Ruby, name: &str) -> Result<Severity, Error> {
    match name {
        "Advice" => Ok(Severity::Advice),
        "Warning" => Ok(Severity::Warning),
        "Error" => Ok(Severity::Error),
        _ => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no severity named {name}; miette's Severity is Advice, Warning, or Error"),
        )),
    }
}

/// The `KdlDiagnostic` that `fields` stand for, a struct literal as Rust
/// code builds one (`src/error.rs:67-86`).
pub fn diagnostic(ruby: &Ruby, fields: Fields) -> Result<KdlDiagnostic, Error> {
    let (input, first, second, shape, message, label, help, name) = fields;
    Ok(KdlDiagnostic {
        input: Arc::new(input),
        span: Span::of(ruby, first, second, shape)?.source_span(),
        message,
        label,
        help,
        severity: severity(ruby, &name)?,
    })
}

/// Formats `value` with `Debug`, a panic caught and raised as the gem's
/// base `Error`.
fn formatted(ruby: &Ruby, value: impl std::fmt::Debug) -> Result<String, Error> {
    capture(|| format!("{value:?}")).map_err(|panic: Panic| panic.into_error(ruby))
}

/// `KdlDiagnostic`'s derived `Debug` (`src/error.rs:67`).
fn diagnostic_debug(ruby: &Ruby, fields: Fields) -> Result<String, Error> {
    formatted(ruby, diagnostic(ruby, fields)?)
}

/// The `KdlError` that the text and each diagnostic's fields stand for, a
/// struct literal as Rust code builds one (`src/error.rs:36-43`).
pub fn kdl_error(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<KdlError, Error> {
    let diagnostics = diagnostics
        .into_iter()
        .map(|fields| diagnostic(ruby, fields))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(KdlError {
        input: Arc::new(input),
        diagnostics,
    })
}

/// `KdlError`'s derived `Debug` (`src/error.rs:36`): the text and each
/// diagnostic's fields.
fn error_debug(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<String, Error> {
    formatted(ruby, kdl_error(ruby, input, diagnostics)?)
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_debug", function!(error_debug, 2))?;
    native.define_singleton_method("diagnostic_debug", function!(diagnostic_debug, 1))
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use kdl::KdlDiagnostic;
    use miette::{Severity, SourceSpan};

    /// Rust prints miette's `SourceSpan` and `Severity` as the Ruby tests
    /// pin them.
    #[test]
    fn a_diagnostic_prints_miettes_span_and_severity() {
        let diagnostic = KdlDiagnostic {
            input: Arc::new("y".to_owned()),
            span: SourceSpan::from(0..=0),
            message: None,
            label: Some("l".to_owned()),
            help: None,
            severity: Severity::Advice,
        };
        assert_eq!(
            format!("{diagnostic:?}"),
            "KdlDiagnostic { input: \"y\", span: SourceSpan { offset: SourceOffset(0), length: 1 }, message: None, label: Some(\"l\"), help: None, severity: Advice }"
        );
    }
}
