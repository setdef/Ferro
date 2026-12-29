// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The exceptions that dpi's panics become, which this gem's extension and
//! every other gem's raise. dpi has no error type.

use ferro_dpi_core::{capture, Panic};
use ferro_magnus_dylib::magnus::{Error, Ruby};

/// What a function called from Ruby returns to raise `panic`.
///
/// `ArgumentError` with dpi's text for a panic an argument causes, and
/// `RuntimeError` as "dpi panicked: ..." for any other
/// (`docs/contributors/design/translation.md`, "The error rule").
#[must_use]
pub fn raised(ruby: &Ruby, panic: &Panic) -> Error {
    if panic.blames_an_argument() {
        Error::new(ruby.exception_arg_error(), panic.0.clone())
    } else {
        Error::new(
            ruby.exception_runtime_error(),
            format!("dpi panicked: {}", panic.0),
        )
    }
}

/// Runs `operation`, a call into dpi, under `catch_unwind`, and raises the
/// exception `raised` answers for a panic.
///
/// # Errors
///
/// That exception.
pub fn caught<T>(ruby: &Ruby, operation: impl FnOnce() -> T) -> Result<T, Error> {
    capture(operation).map_err(|panic| raised(ruby, &panic))
}
