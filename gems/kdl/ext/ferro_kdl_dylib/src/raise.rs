// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The Ruby exceptions for the faults `ferro_kdl_core` answers, which only a
//! crate that knows Ruby can make.

use ferro_kdl_core::edit::Refusal;
use ferro_kdl_core::place::{lent_message, Fault};
use ferro_kdl_core::span::{Span, INCLUSIVE_RANGE_OVERFLOW};
use ferro_kdl_core::Panic;
use magnus::{prelude::*, Error, ExceptionClass, RModule, Ruby};

/// `Ferro::Kdl`, which `ferro/kdl` defines before any extension that uses
/// this library loads.
///
/// # Errors
///
/// An exception raised as Ruby looks the module up.
pub fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Kdl")
}

/// `Ferro::Kdl::Error`, the class a caught panic raises.
///
/// # Errors
///
/// An exception raised as Ruby looks the class up.
pub fn base_error(ruby: &Ruby) -> Result<ExceptionClass, Error> {
    gem(ruby)?.const_get("Error")
}

/// Raises what the core answers for a fault as the Ruby exception for it.
pub trait Raise {
    /// The Ruby exception.
    fn into_error(self, ruby: &Ruby) -> Error;
}

impl Raise for Panic {
    /// The gem's base `Error`, with this panic's message.
    fn into_error(self, ruby: &Ruby) -> Error {
        match base_error(ruby) {
            Ok(class) => Error::new(class, self.message()),
            Err(error) => error,
        }
    }
}

impl Raise for Fault {
    /// The Ruby exception for this fault.
    fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Panic(panic) => panic.into_error(ruby),
            Self::Lost => lost(ruby),
            Self::Uninitialized => {
                Error::new(ruby.exception_type_error(), "uninitialized ferro-kdl value")
            }
            Self::Lent(method) => Error::new(ruby.exception_runtime_error(), lent_message(&method)),
        }
    }
}

impl Raise for Refusal {
    fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Argument(text) => Error::new(ruby.exception_arg_error(), text),
            Self::Index(text) => Error::new(ruby.exception_index_error(), text),
        }
    }
}

/// The error for a place its tree does not have. The gem makes every path
/// from a tree that does not change, so no call raises it.
#[must_use]
pub fn lost(ruby: &Ruby) -> Error {
    match base_error(ruby) {
        Ok(class) => Error::new(class, "ferro-kdl found no value at a place in its tree"),
        Err(error) => error,
    }
}

/// The span Ruby's two numbers and `shape` stand for.
///
/// # Errors
///
/// `RangeError`, with the text miette panics with, for an inclusive range
/// over every `usize`.
pub fn span_of(ruby: &Ruby, first: usize, second: usize, shape: usize) -> Result<Span, Error> {
    Span::new(first, second, shape)
        .ok_or_else(|| Error::new(ruby.exception_range_error(), INCLUSIVE_RANGE_OVERFLOW))
}
