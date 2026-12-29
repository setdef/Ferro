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

use std::io;
use std::sync::Arc;
use std::task::Poll;

use ferro_rfd_core::future::{Outcome, Output, Pending, Shared};
use ferro_rfd_core::{panic_of, panic_text, platform};
use magnus::{method, prelude::*, Error, Exception, RArray, RModule, RString, Ruby, Value};
use rfd::FileHandle;

use crate::{error_class, gvl, memory, path_to_ruby};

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
        Output::Result(result) => crate::dialogs::result_to_ruby(ruby, result)?.as_value(),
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
fn outcome_to_ruby(ruby: &Ruby, outcome: &Outcome) -> Result<RArray, Error> {
    match outcome {
        Ok(output) => output_to_ruby(ruby, output),
        Err(panic) => {
            let message = memory::utf8_str(ruby, &panic_text(panic))?;
            let error = error_class(ruby)?.new_instance((message,))?;
            tagged(ruby, "raise", error.as_value())
        }
    }
}

/// Waits for rfd's future, and returns what it finished with. An
/// exception is an interrupt's, or the refusal to wait on macOS's main
/// thread; rfd's future then stays pending, unless it finished as the
/// interrupt arrived, which leaves its outcome stored.
fn wait(ruby: &Ruby, shared: &Shared) -> Result<Arc<Outcome>, Error> {
    if let Poll::Ready(outcome) = shared.poll(None) {
        return Ok(outcome);
    }
    if let Some(message) = platform::refuse_wait(shared.needs_main_loop()) {
        return Err(Error::new(ruby.exception_thread_error(), message));
    }
    let mut registered = None;
    let waited = gvl::wait(ruby, |context| {
        shared.poll_for(&mut registered, context.waker())
    });
    shared.forget(registered.as_ref());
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
    pub fn new(pending: Pending, needs_main_loop: bool) -> Self {
        Self(Shared::new(pending, needs_main_loop))
    }

    /// `Native::Future#native_value` (private): waits for rfd's future and
    /// returns its tagged output, and returns the same output on every
    /// later call, to any thread. A panic is kept as `[:raise,
    /// Ferro::Rfd::Error]`. A thread that calls this while another waits
    /// waits too, and gets the same output.
    ///
    /// Ruby checks for interrupts as this method returns (`vm_pop_frame`,
    /// `vm_insnhelper.c:452` at Ruby v4.0.9, from
    /// `vm_call_cfunc_with_frame_`, `:3914`), so an interrupt may also
    /// discard the Array before Ruby stores it. The output stays here, and
    /// the next call builds the Array again.
    fn native_value(ruby: &Ruby, rb_self: &Self) -> Result<RArray, Error> {
        let outcome = wait(ruby, &rb_self.0)?;
        outcome_to_ruby(ruby, &outcome)
    }
}

/// Defines `Ferro::Rfd::Native::Future` under `native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Future", ruby.class_object())?;
    class.undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, as
    // ferro-arboard does: two Ractors making their first future at once
    // would otherwise race to fill it.
    let _ = <Future as magnus::TypedData>::class(ruby);
    class.define_private_method("native_value", method!(Future::native_value, 0))?;
    Ok(())
}
