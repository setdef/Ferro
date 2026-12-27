// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Work that runs without the GVL.
//!
//! The work the extension runs with Ruby's global VM lock released, and the
//! function Ruby calls to run it (`gems/kdl/docs/contributors/design.md`,
//! "The GVL"). The work touches no Ruby API, and it catches its own panics,
//! since a panic cannot unwind out of an `extern "C"` function.

use std::{ffi::c_void, ptr};

use crate::{capture, Panic};

/// One piece of work and the slot its outcome lands in.
pub struct Call<F, T> {
    pub work: Option<F>,
    pub outcome: Option<Result<T, Panic>>,
}

impl<F: FnOnce() -> T, T> Call<F, T> {
    pub const fn new(work: F) -> Self {
        Self {
            work: Some(work),
            outcome: None,
        }
    }

    /// Runs the work, once, catching a panic as the outcome.
    pub fn run(&mut self) {
        if let Some(work) = self.work.take() {
            self.outcome = Some(capture(work));
        }
    }

    /// The outcome. Were there none, the work did not run, which
    /// `rb_thread_call_without_gvl` never allows (`thread.c:1628-1631`),
    /// so only a panic could explain it.
    ///
    /// # Errors
    ///
    /// The panic the work raised, or one saying it never ran.
    pub fn into_outcome(self) -> Result<T, Panic> {
        self.outcome
            .unwrap_or_else(|| Err(Panic("the call did not run".to_owned())))
    }
}

/// The function Ruby runs without the GVL. It runs the work once and
/// touches nothing of Ruby's.
pub extern "C" fn run<F: FnOnce() -> T, T>(data: *mut c_void) -> *mut c_void {
    // SAFETY: `data` is the `&mut Call` that `released` passed in, and it
    // outlives this call: `rb_nogvl` calls `func` synchronously on the
    // calling thread and returns only after it does (`thread.c:1628-1631`
    // at Ruby v4.0.9), so nothing else holds the reference meanwhile.
    #[allow(unsafe_code)]
    let call = unsafe { &mut *data.cast::<Call<F, T>>() };
    call.run();
    ptr::null_mut()
}

#[cfg(test)]
mod tests {
    use super::{run, Call};
    use crate::Panic;
    use std::cell::Cell;
    use std::ffi::c_void;
    use std::ptr;

    /// The function Ruby calls, driven without Ruby.
    fn call_run<F: FnOnce() -> T, T>(call: &mut Call<F, T>) {
        run::<F, T>(ptr::from_mut(call).cast::<c_void>());
    }

    #[test]
    fn the_function_runs_the_work_once_and_keeps_its_value() {
        let runs = Cell::new(0);
        let mut call = Call::new(|| {
            runs.set(runs.get() + 1);
            7
        });
        call_run(&mut call);
        call_run(&mut call);
        assert_eq!(runs.get(), 1);
        assert_eq!(call.into_outcome(), Ok(7));
    }

    #[test]
    fn the_function_catches_a_panic_as_the_outcome() {
        let mut call = Call::new(|| -> u8 { panic!("inside") });
        call_run(&mut call);
        assert_eq!(call.into_outcome(), Err(Panic("inside".to_owned())));
    }

    #[test]
    fn work_that_never_ran_is_a_panic_not_a_value() {
        let call = Call::new(|| 7);
        assert_eq!(
            call.into_outcome(),
            Err(Panic("the call did not run".to_owned()))
        );
    }
}
