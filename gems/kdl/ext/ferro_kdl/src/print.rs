// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The `RangeError` for a print kdl would panic on
//! (`ferro_kdl_core`'s `print.rs`).

pub use ferro_kdl_core::print::{document, node, Refused, OUT_OF_RANGE};
use magnus::{Error, Ruby};

/// The `RangeError` that refuses a print, with the panic's text
/// (`docs/contributors/design/translation.md`, "The error rule").
pub fn refusal(ruby: &Ruby) -> Error {
    Error::new(ruby.exception_range_error(), OUT_OF_RANGE)
}
