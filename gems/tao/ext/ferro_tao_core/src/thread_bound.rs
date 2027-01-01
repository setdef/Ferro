// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! A value of tao's that belongs to the thread that made it.
//!
//! tao's `EventLoop` and `EventLoopWindowTarget` are neither `Send` nor
//! `Sync` (tao 0.38.0 `src/event_loop.rs:35-43`, `:52-55`), so Rust code
//! reaches one only on its thread. magnus wraps only `Send` types (magnus
//! 0.10.0 `src/typed_data.rs:468-470`), since Ruby's garbage collector
//! frees an object on whichever thread sweeps it, and Ruby can hand any
//! object to any thread. So the value lives in a table of its thread's own
//! (`thread_local!`), and the wrapped object holds only its key: on
//! another thread the key finds nothing, and a key freed there leaves the
//! value in its thread's table, which drops it when that thread ends.

use std::any::Any;
use std::cell::RefCell;
use std::collections::HashMap;
use std::marker::PhantomData;
use std::rc::Rc;
use std::sync::atomic::{AtomicU64, Ordering};

thread_local! {
    /// The values this thread made, by key.
    static VALUES: RefCell<HashMap<u64, Rc<dyn Any>>> = RefCell::new(HashMap::new());
}

/// The next key, unique in the process.
static NEXT_KEY: AtomicU64 = AtomicU64::new(0);

/// The key to a value of type `T` in the table of the thread that made
/// it. `fn() -> T` makes the key `Send` and `Sync` whatever `T` is, since
/// the key holds no `T`.
pub struct ThreadBound<T: 'static> {
    key: u64,
    value: PhantomData<fn() -> T>,
}

impl<T: 'static> ThreadBound<T> {
    /// Puts `value` in the current thread's table.
    #[must_use]
    pub fn new(value: T) -> Self {
        let key = NEXT_KEY.fetch_add(1, Ordering::Relaxed);
        let cell: Rc<dyn Any> = Rc::new(RefCell::new(value));
        VALUES.with(|values| values.borrow_mut().insert(key, cell));
        Self {
            key,
            value: PhantomData,
        }
    }

    /// The value, on the thread that made it; `None` on any other.
    #[must_use]
    pub fn get(&self) -> Option<Rc<RefCell<T>>> {
        VALUES
            .with(|values| values.borrow().get(&self.key).cloned())
            .and_then(|cell| cell.downcast::<RefCell<T>>().ok())
    }
}

impl<T: 'static> Drop for ThreadBound<T> {
    fn drop(&mut self) {
        // The table's borrow ends before the value drops, since dropping a
        // tao value can run code that makes or frees another. A thread
        // whose table is gone has dropped its values already.
        let removed = VALUES
            .try_with(|values| values.borrow_mut().remove(&self.key))
            .ok()
            .flatten();
        drop(removed);
    }
}

#[cfg(test)]
mod tests {
    use super::ThreadBound;
    use std::rc::Rc;
    use std::thread;

    #[test]
    fn lends_its_value_on_the_thread_that_made_it() {
        let bound = ThreadBound::new(7);
        assert_eq!(*bound.get().unwrap().borrow(), 7);
    }

    #[test]
    fn lends_nothing_on_another_thread_and_leaves_the_value_with_its_thread() {
        let value = Rc::new(());
        let bound = ThreadBound::new(Rc::clone(&value));
        thread::spawn(move || {
            assert!(bound.get().is_none());
            drop(bound);
        })
        .join()
        .unwrap();
        assert_eq!(Rc::strong_count(&value), 2);
    }

    #[test]
    fn drops_its_value_on_the_thread_that_made_it() {
        let value = Rc::new(());
        drop(ThreadBound::new(Rc::clone(&value)));
        assert_eq!(Rc::strong_count(&value), 1);
    }
}
