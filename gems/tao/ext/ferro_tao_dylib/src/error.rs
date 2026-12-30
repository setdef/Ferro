// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Panics inside tao, caught before they reach magnus, which would turn
//! them into Ruby's uncatchable `fatal` (magnus 0.9.4 `src/error.rs:295-307`).

pub use ferro_tao_core::panic::{capture, Panic};

use ferro_tao_core::panic::off_main_thread;
use magnus::{prelude::*, Error, ExceptionClass, RModule, Ruby};

/// The gem's base `Error` class, which Ruby defines.
fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get::<_, RModule>("Tao")?
        .const_get("Error")
}

/// The Ruby exception a caught panic becomes.
///
/// By `docs/contributors/design/translation.md`, the error rule, that is
/// `ThreadError` with tao's text for tao's refusal of a thread, and the
/// gem's base `Error` as "tao panicked: ..." for any other.
#[must_use]
pub fn raised(ruby: &Ruby, panic: Panic) -> Error {
    if off_main_thread(&panic) {
        return Error::new(ruby.exception_thread_error(), panic.0);
    }
    match base_error(ruby) {
        Ok(class) => Error::new(class, format!("tao panicked: {}", panic.0)),
        Err(error) => error,
    }
}
