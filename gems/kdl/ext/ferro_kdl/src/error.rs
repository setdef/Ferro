// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

use crate::Raise;
use crate::{capture, Panic};
use ferro_kdl_dylib::parts::{diagnostic_of, error_of, Fields};
use magnus::{function, prelude::*, Error, RModule, Ruby};

/// Formats `value` with `Debug`, a panic caught and raised as the gem's
/// base `Error`.
fn formatted(ruby: &Ruby, value: impl std::fmt::Debug) -> Result<String, Error> {
    capture(|| format!("{value:?}")).map_err(|panic: Panic| panic.into_error(ruby))
}

/// `KdlDiagnostic`'s derived `Debug` (`src/error.rs:67`).
fn diagnostic_debug(ruby: &Ruby, fields: Fields) -> Result<String, Error> {
    formatted(ruby, diagnostic_of(ruby, fields)?)
}

/// `KdlError`'s derived `Debug` (`src/error.rs:36`): the text and each
/// diagnostic's fields.
fn error_debug(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<String, Error> {
    formatted(ruby, error_of(ruby, input, diagnostics)?)
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_debug", function!(error_debug, 2))?;
    native.define_singleton_method("diagnostic_debug", function!(diagnostic_debug, 1))
}
