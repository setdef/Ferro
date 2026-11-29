// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! How a Ruby object holds one of usage's values (plan 026, decision 1).
//!
//! The value sits in an `Arc` behind a `Mutex`. A reader takes the `Arc`,
//! a pointer's copy, and reads the value through it with the lock already
//! released, so a parse that runs without the GVL keeps reading the value
//! it started with. A writer replaces the value in place when nothing else
//! holds its `Arc`, and otherwise copies it first (`Arc::make_mut`), so it
//! never waits for a parse and never changes a value under one. The lock is
//! held only to copy or replace the pointer.

use std::sync::{Arc, Mutex, PoisonError};

/// One of usage's values, as a Ruby object holds it.
#[derive(Debug)]
pub struct Held<T>(Mutex<Arc<T>>);

impl<T> Held<T> {
    /// Holds `value`.
    pub fn new(value: T) -> Self {
        Self::shared(Arc::new(value))
    }

    /// Holds the value `value` points to, keeping its identity: a flag a
    /// parse hands out is the parse's own `Arc` (plan 025, decision 8).
    pub const fn shared(value: Arc<T>) -> Self {
        Self(Mutex::new(value))
    }

    /// The value, as it is now.
    pub fn get(&self) -> Arc<T> {
        // No code panics while holding the lock (it only clones or
        // replaces an `Arc`), so a poisoned lock holds a whole value.
        Arc::clone(&self.0.lock().unwrap_or_else(PoisonError::into_inner))
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use super::Held;

    #[test]
    fn a_shared_value_keeps_its_identity() {
        let value = Arc::new(7);
        let held = Held::shared(Arc::clone(&value));
        assert!(Arc::ptr_eq(&held.get(), &value));
    }
}
