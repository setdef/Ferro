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
//!
//! Any number of threads may wait at once, in one Ractor or several: a
//! frozen `Ferro::Rfd::Future` holds no Ruby lock to order them. None
//! holds a lock while it waits. Each takes the lock on rfd's future
//! only to poll it once, and polls it with one waker that wakes every
//! waiting thread, since rfd's future wakes only the waker of its latest
//! poll.

use std::io;
use std::path::PathBuf;
use std::pin::Pin;
use std::sync::{Arc, Mutex, PoisonError};
use std::task::{Context, Poll, Wake, Waker};

use magnus::{method, prelude::*, Error, Exception, RArray, RModule, RString, Ruby, Value};
use rfd::{FileHandle, MessageDialogResult};

use crate::{
    capture, error_class, gvl, memory, panic_of, panic_text, path_to_ruby, platform, Panic,
};

/// What one of rfd's futures finishes with.
pub enum Output {
    /// A file dialog's `pick_file`, `pick_folder`, or `save_file`.
    Handle(Option<FileHandle>),
    /// A file dialog's `pick_files` or `pick_folders`.
    Handles(Option<Vec<FileHandle>>),
    /// A message dialog's `show`.
    Result(MessageDialogResult),
    /// `FileHandle::read`.
    Bytes(Vec<u8>),
    /// `FileHandle::write`, with the path it wrote to.
    Written(PathBuf, io::Result<()>),
}

/// A future of rfd's, mapped to an `Output`.
pub type Pending = Pin<Box<dyn std::future::Future<Output = Output> + Send>>;

impl Output {
    /// `future`, already started, as a `Pending` that finishes with a
    /// `Handle`. The caller has made rfd's call, so on macOS the dialog is
    /// open before this returns.
    pub fn handle(
        future: impl std::future::Future<Output = Option<FileHandle>> + Send + 'static,
    ) -> Pending {
        Box::pin(async move { Self::Handle(future.await) })
    }

    /// `future` as a `Pending` that finishes with `Handles`.
    pub fn handles(
        future: impl std::future::Future<Output = Option<Vec<FileHandle>>> + Send + 'static,
    ) -> Pending {
        Box::pin(async move { Self::Handles(future.await) })
    }

    /// `future` as a `Pending` that finishes with a `Result`.
    pub fn result(
        future: impl std::future::Future<Output = MessageDialogResult> + Send + 'static,
    ) -> Pending {
        Box::pin(async move { Self::Result(future.await) })
    }

    /// The tagged Array Ruby's `Future#value` turns into its value:
    /// `[:handle, path]`, `[:handles, paths]`, `[:result, result]`,
    /// `[:bytes, bytes]`, `[:written, nil]`, or, for a failed write,
    /// `[:raise, exception]` (`gems/rfd/docs/contributors/design.md`, "Futures").
    fn to_ruby(&self, ruby: &Ruby) -> Result<RArray, Error> {
        let value = match self {
            Self::Handle(Some(handle)) => path_to_ruby(ruby, handle.path())?.as_value(),
            Self::Handles(Some(handles)) => {
                memory::path_array(ruby, handles.iter().map(FileHandle::path))?.as_value()
            }
            Self::Result(result) => crate::dialogs::result_to_ruby(ruby, result)?.as_value(),
            Self::Bytes(bytes) => memory::binary_str(ruby, bytes)?.as_value(),
            Self::Handle(None) | Self::Handles(None) | Self::Written(_, Ok(())) => {
                ruby.qnil().as_value()
            }
            Self::Written(target, Err(error)) => io_error(ruby, target, error)?.as_value(),
        };
        let tag = match self {
            Self::Handle(_) => "handle",
            Self::Handles(_) => "handles",
            Self::Result(_) => "result",
            Self::Bytes(_) => "bytes",
            Self::Written(_, Ok(())) => "written",
            Self::Written(_, Err(_)) => "raise",
        };
        tagged(ruby, tag, value)
    }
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

/// What rfd's future finished with, or the panic that ended it.
type Outcome = Result<Output, Panic>;

/// `outcome` as the tagged Array Ruby's `Future#value` reads: a panic is
/// `[:raise, Ferro::Rfd::Error]`, so Ruby keeps it as the outcome.
fn outcome_to_ruby(ruby: &Ruby, outcome: &Outcome) -> Result<RArray, Error> {
    match outcome {
        Ok(output) => output.to_ruby(ruby),
        Err(panic) => {
            let message = memory::utf8_str(ruby, &panic_text(panic))?;
            let error = error_class(ruby)?.new_instance((message,))?;
            tagged(ruby, "raise", error.as_value())
        }
    }
}

/// What a `Future` holds: rfd's future until it finishes, then what it
/// finished with, which every waiter reads.
enum Slot {
    Pending(Pending),
    Finished(Arc<Outcome>),
}

/// The wakers of the threads waiting on one future. rfd's future keeps
/// only the waker of its latest poll, so each poll hands it this list,
/// which wakes every thread in it. Waking empties the list, and each
/// woken thread puts its waker back when it polls again.
#[derive(Default)]
struct Wakers(Mutex<Vec<Waker>>);

impl Wakers {
    /// Adds `waker`, unless it is there already.
    fn add(&self, waker: &Waker) {
        let mut wakers = self.0.lock().unwrap_or_else(PoisonError::into_inner);
        if !wakers.iter().any(|known| known.will_wake(waker)) {
            wakers.push(waker.clone());
        }
    }

    /// Removes `waker`, if it is there.
    fn remove(&self, waker: &Waker) {
        self.0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .retain(|known| !known.will_wake(waker));
    }
}

impl Wake for Wakers {
    fn wake(self: Arc<Self>) {
        self.wake_by_ref();
    }

    /// Wakes every waiting thread, outside the list's lock, so a thread
    /// that polls at once can put its waker back.
    fn wake_by_ref(self: &Arc<Self>) {
        let wakers = std::mem::take(&mut *self.0.lock().unwrap_or_else(PoisonError::into_inner));
        wakers.into_iter().for_each(Waker::wake);
    }
}

/// rfd's future, shared by every thread that waits on it.
///
/// The slot's lock is held only to poll rfd's future once, or to read what
/// it finished with, and never while Ruby code runs, a Ruby object is
/// made, or the thread waits. So a thread may take it with the GVL held:
/// the holder needs nothing that thread has, not even its Ractor's GVL.
/// rfd's polls are brief and never call Ruby (they check a channel, start
/// the thread a file is read on, or read a dialog's state), and a wake
/// takes only the wakers' lock (`gems/rfd/docs/contributors/design.md`,
/// "Waiters").
struct Shared {
    slot: Mutex<Slot>,
    wakers: Arc<Wakers>,
    /// The waker rfd's future is polled with, which wakes every waiter.
    wake_all: Waker,
    /// Whether rfd's future finishes on the main thread's run loop.
    needs_main_loop: bool,
}

impl Shared {
    fn new(pending: Pending, needs_main_loop: bool) -> Self {
        let wakers = Arc::new(Wakers::default());
        Self {
            slot: Mutex::new(Slot::Pending(pending)),
            wake_all: Waker::from(Arc::clone(&wakers)),
            wakers,
            needs_main_loop,
        }
    }

    /// Polls rfd's future once, unless it has finished, after adding
    /// `waker`, if given, to the wakers a wake reaches. What rfd's future
    /// finishes with, or the panic it raises, is stored here before this
    /// returns, so an interrupt that raises as the wait ends loses
    /// nothing, and rfd's future is never polled again: a finished Rust
    /// future polled again panics ("`async fn` resumed after completion").
    fn poll(&self, waker: Option<&Waker>) -> Poll<Arc<Outcome>> {
        // Added before the slot is read, so a wake that comes between this
        // poll and the thread's park still reaches the thread.
        if let Some(waker) = waker {
            self.wakers.add(waker);
        }
        let mut slot = self.slot.lock().unwrap_or_else(PoisonError::into_inner);
        let pending = match &mut *slot {
            Slot::Finished(outcome) => return Poll::Ready(Arc::clone(outcome)),
            Slot::Pending(pending) => pending,
        };
        let outcome = match capture(|| {
            pending
                .as_mut()
                .poll(&mut Context::from_waker(&self.wake_all))
        }) {
            Ok(Poll::Pending) => return Poll::Pending,
            Ok(Poll::Ready(output)) => Arc::new(Ok(output)),
            Err(panic) => Arc::new(Err(panic)),
        };
        *slot = Slot::Finished(Arc::clone(&outcome));
        drop(slot);
        Poll::Ready(outcome)
    }

    /// [`Self::poll`] for one thread's wait, whose waker `registered`
    /// keeps: a waker of an earlier wait in the same call, which an
    /// interrupt that raised nothing ended, is removed first, so the list
    /// holds one waker per waiting thread.
    fn poll_for(&self, registered: &mut Option<Waker>, waker: &Waker) -> Poll<Arc<Outcome>> {
        if !registered
            .as_ref()
            .is_some_and(|known| known.will_wake(waker))
        {
            if let Some(earlier) = registered.replace(waker.clone()) {
                self.wakers.remove(&earlier);
            }
        }
        self.poll(Some(waker))
    }

    /// Removes the waker a wait registered once the wait is over, however
    /// it ended, so an interrupted thread leaves nothing for a wake to
    /// reach.
    fn forget(&self, registered: Option<&Waker>) {
        if let Some(waker) = registered {
            self.wakers.remove(waker);
        }
    }

    /// Waits for rfd's future, and returns what it finished with. An
    /// exception is an interrupt's, or the refusal to wait on macOS's main
    /// thread; rfd's future then stays pending, unless it finished as the
    /// interrupt arrived, which leaves its outcome stored.
    fn wait(&self, ruby: &Ruby) -> Result<Arc<Outcome>, Error> {
        if let Poll::Ready(outcome) = self.poll(None) {
            return Ok(outcome);
        }
        if let Some(message) = platform::refuse_wait(self.needs_main_loop) {
            return Err(Error::new(ruby.exception_thread_error(), message));
        }
        let mut registered = None;
        let waited = gvl::wait(ruby, |context| {
            self.poll_for(&mut registered, context.waker())
        });
        self.forget(registered.as_ref());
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
        let outcome = rb_self.0.wait(ruby)?;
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

#[cfg(test)]
mod tests {
    use super::{Output, Pending, Shared};
    use crate::gvl::{poll_until, Waiter};
    use std::collections::BTreeSet;
    use std::sync::{mpsc, Arc, Mutex};
    use std::task::{Context, Poll, Waker};
    use std::time::Duration;

    /// A future that finishes once `fire` is called, and wakes only the
    /// waker of its latest poll, as rfd's oneshot channel does.
    #[derive(Default)]
    struct Trigger(Mutex<(bool, Option<Waker>)>);

    impl Trigger {
        fn pending(self: &Arc<Self>) -> Pending {
            let trigger = Arc::clone(self);
            Box::pin(std::future::poll_fn(move |context| {
                let mut state = trigger.0.lock().expect("the trigger's lock");
                if state.0 {
                    Poll::Ready(Output::Bytes(b"fired".to_vec()))
                } else {
                    state.1 = Some(context.waker().clone());
                    Poll::Pending
                }
            }))
        }

        fn fire(&self) {
            let waker = {
                let mut state = self.0.lock().expect("the trigger's lock");
                state.0 = true;
                state.1.take()
            };
            if let Some(waker) = waker {
                waker.wake();
            }
        }
    }

    fn waiting(shared: &Shared) -> usize {
        shared.wakers.0.lock().expect("the wakers' lock").len()
    }

    /// Two threads wait, and rfd's future keeps only the waker of the later
    /// one's poll. Both are woken, and both get the one outcome.
    #[test]
    fn every_waiter_is_woken_and_gets_the_same_outcome() {
        let trigger = Arc::new(Trigger::default());
        let shared = Arc::new(Shared::new(trigger.pending(), false));
        let (polled, polls) = mpsc::channel();
        let (done, answers) = mpsc::channel();
        for index in 0..2 {
            let (shared, polled, done) = (Arc::clone(&shared), polled.clone(), done.clone());
            std::thread::spawn(move || {
                let waiter = Waiter::new();
                let mut registered = None;
                let answer = poll_until(&waiter, |context| {
                    let poll = shared.poll_for(&mut registered, context.waker());
                    let _ = polled.send(index);
                    poll
                });
                let _ = done.send(answer);
            });
        }
        let mut seen = BTreeSet::new();
        while seen.len() < 2 {
            seen.insert(
                polls
                    .recv_timeout(Duration::from_secs(5))
                    .expect("each thread polls"),
            );
        }
        trigger.fire();
        let mut outcomes = (0..2).map(|_| {
            match answers
                .recv_timeout(Duration::from_secs(5))
                .expect("each waiter is woken")
            {
                Poll::Ready(outcome) => outcome,
                Poll::Pending => panic!("a waiter was interrupted"),
            }
        });
        let (first, second) = (outcomes.next().expect("one"), outcomes.next().expect("two"));
        assert!(Arc::ptr_eq(&first, &second));
        assert!(matches!(*first, Ok(Output::Bytes(ref bytes)) if bytes == b"fired"));
    }

    /// A wait keeps one waker in the list, and takes it out when it ends.
    #[test]
    fn a_wait_keeps_one_waker_and_forgets_it_at_its_end() {
        let trigger = Arc::new(Trigger::default());
        let shared = Shared::new(trigger.pending(), false);
        let (earlier, later) = (Waker::from(Waiter::new()), Waker::from(Waiter::new()));
        let mut registered = None;

        assert!(shared.poll_for(&mut registered, &earlier).is_pending());
        assert!(shared.poll_for(&mut registered, &later).is_pending());
        assert_eq!(waiting(&shared), 1);
        shared.forget(registered.as_ref());
        assert_eq!(waiting(&shared), 0);
    }

    fn poll(pending: &mut Pending) -> Poll<Output> {
        pending
            .as_mut()
            .poll(&mut Context::from_waker(Waker::noop()))
    }

    #[test]
    fn a_handle_future_finishes_with_rfds_value() {
        let path = std::path::PathBuf::from("/tmp/x.txt");
        let handle = rfd::FileHandle::from(path.clone());
        let mut pending = Output::handle(std::future::ready(Some(handle)));
        match poll(&mut pending) {
            Poll::Ready(Output::Handle(Some(handle))) => assert_eq!(handle.path(), path),
            _ => panic!("expected a handle"),
        }
    }

    #[test]
    fn mapping_a_future_starts_nothing_before_it_is_polled() {
        let started = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let flag = std::sync::Arc::clone(&started);
        let mut pending = Output::result(async move {
            flag.store(true, std::sync::atomic::Ordering::SeqCst);
            rfd::MessageDialogResult::Ok
        });
        assert!(!started.load(std::sync::atomic::Ordering::SeqCst));
        assert!(matches!(
            poll(&mut pending),
            Poll::Ready(Output::Result(rfd::MessageDialogResult::Ok))
        ));
        assert!(started.load(std::sync::atomic::Ordering::SeqCst));
    }
}
