// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! How a Ruby object holds one of usage's values
//! (`doc/contributors/design/gems/usage_lib.md`, "How an object holds its
//! value").
//!
//! The value sits in an `Arc` behind a `Mutex`. A reader takes the `Arc`,
//! a pointer's copy, and reads the value through it with the lock already
//! released, so a parse that runs without the GVL keeps reading the value
//! it started with. A writer replaces the value in place when nothing else
//! holds its `Arc`, and otherwise copies it first (`Arc::make_mut`), so it
//! never waits for a parse and never changes a value under one. The lock is
//! held only to copy or replace the pointer.
//!
//! An object Ruby allocated holds no value until `initialize_copy` or a
//! Ractor's `_load_data` gives it one; reading it before then raises
//! `TypeError`, `uninitialized Ferro::UsageLib::SpecFlag`, as
//! `Time.allocate.year` raises `uninitialized Time`.

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use magnus::{Error, Ruby};

/// A usage type's Ruby class, by name.
pub trait Named {
    /// The class's full name.
    const CLASS: &'static str;
}

/// One of usage's values, as a Ruby object holds it.
#[derive(Debug)]
pub struct Held<T>(Mutex<Option<Arc<T>>>);

impl<T> Default for Held<T> {
    fn default() -> Self {
        Self(Mutex::new(None))
    }
}

impl<T: Named> Held<T> {
    /// Holds `value`.
    pub fn new(value: T) -> Self {
        Self::shared(Arc::new(value))
    }

    /// Holds the value `value` points to, keeping its identity: a flag a parse
    /// hands out is the parse's own `Arc`
    /// (`doc/contributors/design/gems/usage_lib.md`, "`ParseOutput`").
    pub const fn shared(value: Arc<T>) -> Self {
        Self(Mutex::new(Some(value)))
    }

    /// The lock. No code panics while holding it (it only clones, replaces,
    /// or assigns into a value converted beforehand), so a poisoned lock
    /// holds a whole value.
    fn lock(&self) -> MutexGuard<'_, Option<Arc<T>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The value, as it is now.
    pub fn get(&self, ruby: &Ruby) -> Result<Arc<T>, Error> {
        let value = self.lock().clone();
        value.ok_or_else(|| uninitialized::<T>(ruby))
    }

    /// Replaces the value with `value`, the one `other` holds.
    pub fn set(&self, value: Arc<T>) {
        *self.lock() = Some(value);
    }
}

impl<T: Named + Clone> Held<T> {
    /// Runs `change` on the value, which it may change in place: the
    /// value's own, or a copy when anything else holds its `Arc`.
    pub fn change<R>(&self, ruby: &Ruby, change: impl FnOnce(&mut T) -> R) -> Result<R, Error> {
        let mut slot = self.lock();
        let value = slot.as_mut().ok_or_else(|| uninitialized::<T>(ruby))?;
        let answer = change(Arc::make_mut(value));
        drop(slot);
        Ok(answer)
    }
}

/// The `TypeError` an allocated object with no value raises.
fn uninitialized<T: Named>(ruby: &Ruby) -> Error {
    Error::new(
        ruby.exception_type_error(),
        format!("uninitialized {}", T::CLASS),
    )
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::{Held, Named};

    #[derive(Clone, Debug, PartialEq)]
    struct Probe(u8);

    impl Named for Probe {
        const CLASS: &'static str = "Probe";
    }

    #[test]
    fn a_shared_value_keeps_its_identity() {
        let value = Arc::new(Probe(7));
        let held = Held::shared(Arc::clone(&value));
        let inner = held.0.lock().unwrap().clone().unwrap();
        assert!(Arc::ptr_eq(&inner, &value));
    }

    #[test]
    fn a_change_copies_a_value_something_else_holds() {
        let held = Held::new(Probe(1));
        let before = held.0.lock().unwrap().clone().unwrap();
        let mut slot = held.0.lock().unwrap();
        Arc::make_mut(slot.as_mut().unwrap()).0 = 2;
        drop(slot);
        let after = held.0.lock().unwrap().clone().unwrap();
        assert_eq!(*before, Probe(1));
        assert_eq!(*after, Probe(2));
    }
}
