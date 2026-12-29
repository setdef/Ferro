// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `Ferro::Rfd::Native::Future`: one of rfd's futures, waited on from Ruby
//! through `Ferro::Rfd::Future` (`gems/rfd/docs/contributors/design.md`,
//! "Futures").
//!
//! rfd's async methods return `impl Future`. Ruby has no futures to poll,
//! so this type keeps rfd's future as it is and polls it when Ruby asks
//! for its value: once with the GVL held, in case it is ready, then with
//! the GVL released until rfd's waker wakes the thread (`gvl::wait`).
//! Once rfd's future finishes, this keeps what it finished with in its
//! place and never polls it again: every later call returns that.
//! `ferro_rfd_core`'s `future.rs` holds rfd's future and polls it.
//!
//! The type is this library's, so that a process has one type record for it
//! and every Ferro gem's extension takes the futures another makes
//! (`docs/contributors/adr/010.md`). Its Ruby method is the extension's.

use std::io;
use std::sync::Arc;
use std::task::Poll;

use ferro_rfd_core::future::{Outcome, Output, Pending, Shared};
use ferro_rfd_core::{panic_of, panic_text, platform};
use magnus::{prelude::*, Error, Exception, RArray, RClass, RString, Ruby, Value};
use rfd::FileHandle;

use crate::{error_class, gem, gvl, memory, path_to_ruby, rfd_error};

/// The tagged Array Ruby's `Future#value` turns into its value:
/// `[:handle, path]`, `[:handles, paths]`, `[:result, result]`,
/// `[:bytes, bytes]`, `[:written, nil]`, or, for a failed write,
/// `[:raise, exception]` (`gems/rfd/docs/contributors/design.md`, "Futures").
fn output_to_ruby(ruby: &Ruby, output: &Output) -> Result<RArray, Error> {
    let value = match output {
        Output::Handle(Some(handle)) => path_to_ruby(ruby, handle.path())?.as_value(),
        Output::Handles(Some(handles)) => {
            memory::path_array(ruby, handles.iter().map(FileHandle::path))?.as_value()
        }
        Output::Result(result) => crate::parts::result_to_ruby(ruby, result)?.as_value(),
        Output::Bytes(bytes) => memory::binary_str(ruby, bytes)?.as_value(),
        Output::Handle(None) | Output::Handles(None) | Output::Written(_, Ok(())) => {
            ruby.qnil().as_value()
        }
        Output::Written(target, Err(error)) => io_error(ruby, target, error)?.as_value(),
    };
    let tag = match output {
        Output::Handle(_) => "handle",
        Output::Handles(_) => "handles",
        Output::Result(_) => "result",
        Output::Bytes(_) => "bytes",
        Output::Written(_, Ok(())) => "written",
        Output::Written(_, Err(_)) => "raise",
    };
    tagged(ruby, tag, value)
}

/// `[tag, value]`, for Ruby's `Future#value`.
fn tagged(ruby: &Ruby, tag: &str, value: Value) -> Result<RArray, Error> {
    memory::array(ruby, &[memory::symbol(ruby, tag)?.as_value(), value])
}

/// The Ruby exception for a failed write: the `Errno` class for its OS
/// error on Unix, naming the path as Ruby's own file methods do, or
/// `IOError` with Rust's message where there is no errno (Windows' codes
/// are not errno values).
fn io_error(ruby: &Ruby, path: &std::path::Path, error: &io::Error) -> Result<Exception, Error> {
    #[cfg(unix)]
    if let Some(errno) = error.raw_os_error() {
        return ruby
            .exception_system_call_error()
            .new_instance((path_to_ruby(ruby, path)?, errno));
    }
    let _ = path;
    let message: RString = memory::utf8_str(ruby, &error.to_string())?;
    ruby.exception_io_error().new_instance((message,))
}

/// `outcome` as the tagged Array Ruby's `Future#value` reads: a panic is
/// `[:raise, Ferro::Rfd::Error]`, so Ruby keeps it as the outcome.
///
/// # Errors
///
/// An exception raised as Ruby makes the Array, such as `NoMemoryError`.
pub fn outcome_to_ruby(ruby: &Ruby, outcome: &Outcome) -> Result<RArray, Error> {
    match outcome {
        Ok(output) => output_to_ruby(ruby, output),
        Err(panic) => {
            let message = memory::utf8_str(ruby, &panic_text(panic))?;
            let error = error_class(ruby)?.new_instance((message,))?;
            tagged(ruby, "raise", error.as_value())
        }
    }
}

/// What one of rfd's futures finished with, as `Output` has it.
pub struct Answer(Arc<Outcome>);

impl Answer {
    /// What rfd's future finished with.
    ///
    /// # Panics
    ///
    /// Never: [`Future::answer`] makes an `Answer` of an output alone.
    #[must_use]
    pub fn output(&self) -> &Output {
        self.0.as_ref().as_ref().unwrap_or_else(|_| unreachable!())
    }

    /// What `Future#value` answers for it: a `FileHandle`, an Array of them, a
    /// `MessageDialogResult`, a binary String of a file's bytes, or `nil`.
    ///
    /// # Errors
    ///
    /// The exception `Future#value` raises for a write that failed, or one
    /// raised as Ruby makes the value.
    pub fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let outcome = outcome_to_ruby(ruby, &self.0)?;
        gem(ruby)?
            .const_get::<_, RClass>("Future")?
            .funcall("answer", (outcome,))
    }
}

/// The Ruby `Ferro::Rfd::Native::Future`, which `Ferro::Rfd::Future` holds.
///
/// rfd's futures are `Send` (rfd `src/backend.rs:64-65`), and a Ruby
/// object may be reached from several threads, so the future sits behind
/// a `Mutex`, and so does the list of its waiters. A `Mutex` is `Sync`
/// when what it holds is `Send`, so a frozen instance may be shared
/// between Ractors, whose threads change it only under those locks
/// (`docs/contributors/design/translation.md`, "Sending to another
/// Ractor").
#[magnus::wrap(
    class = "Ferro::Rfd::Native::Future",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Future(Shared);

impl Future {
    /// Holds `pending`, which finishes on the main thread's run loop where
    /// `needs_main_loop`.
    #[must_use]
    pub fn new(pending: Pending, needs_main_loop: bool) -> Self {
        Self(Shared::new(pending, needs_main_loop))
    }

    /// Waits for rfd's future, and returns what it finished with, which stays
    /// here: every later wait, on any thread, returns the same outcome. Other
    /// Ruby threads run meanwhile, and a thread that waits while another does
    /// waits too.
    ///
    /// # Errors
    ///
    /// The exception an interrupt raised, which ends the wait at once and
    /// leaves rfd's future pending, unless it finished as the interrupt
    /// arrived, which leaves its outcome stored. `ThreadError` on macOS's main
    /// thread for a dialog that finishes on that thread's run loop.
    pub fn wait(&self, ruby: &Ruby) -> Result<Arc<Outcome>, Error> {
        if let Poll::Ready(outcome) = self.0.poll(None) {
            return Ok(outcome);
        }
        if let Some(message) = platform::refuse_wait(self.0.needs_main_loop()) {
            return Err(Error::new(ruby.exception_thread_error(), message));
        }
        let mut registered = None;
        let waited = gvl::wait(ruby, |context| {
            self.0.poll_for(&mut registered, context.waker())
        });
        self.0.forget(registered.as_ref());
        match waited? {
            Ok(outcome) => Ok(outcome),
            // `poll` catches rfd's panics, so this one is the gem's, and
            // rfd's future stays as it was.
            Err(payload) => Err(Error::new(
                error_class(ruby)?,
                panic_text(&panic_of(&payload)),
            )),
        }
    }

    /// Waits as [`Future::wait`] does, and answers what rfd's future finished
    /// with.
    ///
    /// # Errors
    ///
    /// What [`Future::wait`] raises, and `Ferro::Rfd::Error` where rfd's
    /// future panicked, as a read of a file that is missing does.
    pub fn answer(&self, ruby: &Ruby) -> Result<Answer, Error> {
        let outcome = self.wait(ruby)?;
        if let Err(panic) = outcome.as_ref() {
            return Err(rfd_error(ruby, panic_text(panic)));
        }
        Ok(Answer(outcome))
    }
}
