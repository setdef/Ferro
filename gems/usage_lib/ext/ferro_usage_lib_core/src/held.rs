// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Where one of usage's values lives while a Ruby object holds it.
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
//! Ractor's `_load_data` gives it one.

use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use crate::stack::Nested;

/// One of usage's values, or none yet.
#[derive(Debug)]
pub struct Cell<T: Nested>(Mutex<Option<Arc<T>>>);

impl<T: Nested> Default for Cell<T> {
    fn default() -> Self {
        Self(Mutex::new(None))
    }
}

impl<T: Nested> Drop for Cell<T> {
    /// Takes a spec apart without recursion when this is the last
    /// reference to it, since Ruby frees the object on whichever thread
    /// its garbage collector runs (`stack.rs`).
    fn drop(&mut self) {
        let slot = self.0.get_mut().unwrap_or_else(PoisonError::into_inner);
        if let Some(value) = slot.take().and_then(Arc::into_inner) {
            value.dismantle();
        }
    }
}

impl<T: Nested> Cell<T> {
    /// Holds the value `value` points to, keeping its identity: a flag a parse
    /// hands out is the parse's own `Arc`.
    #[must_use]
    pub const fn shared(value: Arc<T>) -> Self {
        Self(Mutex::new(Some(value)))
    }

    /// The lock. No code panics while holding it (it only clones, replaces,
    /// or assigns into a value converted beforehand), so a poisoned lock
    /// holds a whole value.
    fn lock(&self) -> MutexGuard<'_, Option<Arc<T>>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The value, as it is now, or `None` before it has one.
    pub fn get(&self) -> Option<Arc<T>> {
        self.lock().clone()
    }

    /// Replaces the value with `value`.
    pub fn set(&self, value: Arc<T>) {
        let old = self.lock().replace(value);
        if let Some(old) = old.and_then(Arc::into_inner) {
            old.dismantle();
        }
    }
}

impl<T: Nested + Clone> Cell<T> {
    /// Runs `change` on the value, which it may change in place: the
    /// value's own, or the copy `copy` makes when anything else holds its
    /// `Arc`. Answers `None` before the cell has a value.
    ///
    /// # Errors
    ///
    /// What `copy` answers, leaving the value as it was.
    pub fn change<R, E>(
        &self,
        copy: impl FnOnce(&T) -> Result<T, E>,
        change: impl FnOnce(&mut T) -> R,
    ) -> Result<Option<R>, E> {
        let mut slot = self.lock();
        let Some(value) = slot.as_mut() else {
            return Ok(None);
        };
        if Arc::get_mut(value).is_none() {
            *value = Arc::new(copy(value)?);
        }
        let answer = change(Arc::make_mut(value));
        drop(slot);
        Ok(Some(answer))
    }
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;
    use std::thread;

    use super::Cell;
    use crate::stack::{nested_command, Nested};

    #[derive(Clone, Debug, PartialEq)]
    struct Probe(u8);

    impl Nested for Probe {}

    fn holding<T: Nested>(value: T) -> Cell<T> {
        Cell::shared(Arc::new(value))
    }

    /// Runs `work` on a thread with a 64 KiB stack, where usage-lib's
    /// recursive `Drop` could not take apart a command 100,000 levels deep.
    fn on_a_small_stack(work: impl FnOnce() + Send + 'static) {
        assert!(thread::Builder::new()
            .stack_size(64 << 10)
            .spawn(work)
            .unwrap()
            .join()
            .is_ok());
    }

    #[test]
    fn a_held_command_drops_without_recursion() {
        let cell = holding(nested_command(100_000));
        on_a_small_stack(move || drop(cell));
    }

    #[test]
    fn the_last_of_two_holders_drops_the_value_without_recursion() {
        let first = holding(nested_command(100_000));
        let second = Cell::shared(first.get().unwrap());
        drop(first);
        on_a_small_stack(move || drop(second));
    }

    #[test]
    fn replacing_a_value_drops_the_old_one_without_recursion() {
        let cell = holding(nested_command(100_000));
        on_a_small_stack(move || cell.set(Arc::new(usage::SpecCommand::default())));
    }

    #[test]
    fn a_shared_value_keeps_its_identity() {
        let value = Arc::new(Probe(7));
        let cell = Cell::shared(Arc::clone(&value));
        assert!(Arc::ptr_eq(&cell.get().unwrap(), &value));
    }

    #[test]
    fn a_change_copies_a_value_something_else_holds() {
        let cell = holding(Probe(1));
        let before = cell.get().unwrap();
        let changed = cell.change(|probe| Ok::<_, ()>(probe.clone()), |probe| probe.0 = 2);
        assert_eq!(changed, Ok(Some(())));
        assert_eq!(*before, Probe(1));
        assert_eq!(*cell.get().unwrap(), Probe(2));
    }

    #[test]
    fn a_change_with_no_value_does_nothing() {
        let cell: Cell<Probe> = Cell::default();
        let changed = cell.change(|probe| Ok::<_, ()>(probe.clone()), |probe| probe.0 = 2);
        assert_eq!(changed, Ok(None));
    }

    #[test]
    fn a_change_whose_copy_fails_leaves_the_value() {
        let cell = holding(Probe(1));
        let held = cell.get().unwrap();
        let changed = cell.change(|_| Err("no copy"), |probe| probe.0 = 2);
        assert_eq!(changed, Err("no copy"));
        assert!(Arc::ptr_eq(&cell.get().unwrap(), &held));
    }
}
