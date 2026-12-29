// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! How a Ruby object holds one of usage's values.
//!
//! It does in a `held::Cell` (`ferro_usage_lib_core`). Reading a value an object doesn't hold yet
//! raises `TypeError`, `uninitialized Ferro::UsageLib::SpecFlag`, as
//! `Time.allocate.year` raises `uninitialized Time`.

use std::sync::Arc;

use ferro_usage_lib_core::held::Cell;
use ferro_usage_lib_core::stack::Nested;
use magnus::{Error, Ruby};

/// A usage type's Ruby class, by name, and how it nests.
pub trait Named: Nested + Send + Sync {
    /// The class's full name.
    const CLASS: &'static str;
}

/// One of usage's values, as a Ruby object holds it.
#[derive(Debug)]
pub struct Held<T: Named>(Cell<T>);

impl<T: Named> Default for Held<T> {
    fn default() -> Self {
        Self(Cell::default())
    }
}

impl<T: Named> Held<T> {
    /// Holds `value`.
    pub fn new(value: T) -> Self {
        Self::shared(Arc::new(value))
    }

    /// Holds the value `value` points to, keeping its identity: a flag a parse
    /// hands out is the parse's own `Arc`.
    pub const fn shared(value: Arc<T>) -> Self {
        Self(Cell::shared(value))
    }

    /// The value, as it is now.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object Ruby allocated and never gave a value.
    pub fn get(&self, ruby: &Ruby) -> Result<Arc<T>, Error> {
        self.0.get().ok_or_else(|| uninitialized::<T>(ruby))
    }

    /// Replaces the value with `value`, the one `other` holds.
    pub fn set(&self, value: Arc<T>) {
        self.0.set(value);
    }
}

impl<T: Named + Clone> Held<T> {
    /// Runs `change` on the value, which it may change in place: the
    /// value's own, or a copy when anything else holds its `Arc`.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object Ruby allocated and never gave a value.
    pub fn change<R>(&self, ruby: &Ruby, change: impl FnOnce(&mut T) -> R) -> Result<R, Error> {
        self.0
            .change(|value| cloned(ruby, value), change)?
            .ok_or_else(|| uninitialized::<T>(ruby))
    }
}

/// A copy of `value`, made on a stack large enough for its levels
/// (`stack.rs`).
///
/// # Errors
///
/// `Ferro::UsageLib::Error` for a panic in usage's `Clone`.
pub fn cloned<T: Named + Clone>(ruby: &Ruby, value: &T) -> Result<T, Error> {
    crate::raise::over(ruby, value.levels(), || value.clone())
}

/// The value `value` points to, taken when nothing else holds it and copied
/// otherwise, as `Arc::unwrap_or_clone` does.
///
/// # Errors
///
/// As `cloned`'s.
pub fn unwrap_or_clone<T: Named + Clone>(ruby: &Ruby, value: Arc<T>) -> Result<T, Error> {
    match Arc::try_unwrap(value) {
        Ok(value) => Ok(value),
        Err(shared) => cloned(ruby, &*shared),
    }
}

/// The `TypeError` an allocated object with no value raises.
fn uninitialized<T: Named>(ruby: &Ruby) -> Error {
    Error::new(
        ruby.exception_type_error(),
        format!("uninitialized {}", T::CLASS),
    )
}
