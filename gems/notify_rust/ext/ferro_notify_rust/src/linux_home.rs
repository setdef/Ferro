// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! A thread that owns one of notify-rust's Linux handles, in a build with
//! `d` or `d_vendored` (`gems/notify_rust/docs/contributors/design.md`,
//! "The Linux handle with dbus-rs").
//!
//! With dbus-rs built, notify-rust's `NotificationHandle` is neither
//! `Send` nor `Sync`: its dbus-rs variant holds dbus 0.9.12's
//! `ffidisp::Connection` (notify-rust 4.19.0 `src/xdg/dbus_rs/handle.rs:14-19`),
//! whose state is `Cell`s and `RefCell`s around a raw pointer (dbus
//! `src/ffidisp/connection.rs:16-24`), and the enum makes the whole type
//! neither, whichever stack made the handle. A Rust caller keeps such a
//! handle on the thread that made it. So does the gem: [`Home::show`]
//! starts a thread that makes the handle and keeps it until the Ruby
//! object goes, and every call reaches the handle as a job sent to that
//! thread, answered through a oneshot channel the calling Ruby thread
//! polls with the GVL released, so an interrupt ends its wait.
//!
//! The thread runs notify-rust's futures as a single-threaded executor,
//! so a wait and a close that borrow the handle run at once, as two
//! futures joined on one Rust thread do. A job that needs the handle to
//! itself, as `&mut self` or `self` does, waits until no future borrows it.
//! A future whose caller stopped waiting (an interrupt dropped its
//! receiver) is dropped, as dropping a Rust future cancels it.

use std::collections::VecDeque;
use std::future::Future;
use std::pin::Pin;
use std::rc::Rc;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc};
use std::task::{Context, Wake, Waker};
use std::thread::{self, Thread};

use futures_channel::oneshot;

/// notify-rust's handle, as the home thread shares it with its futures.
pub type Shared = Rc<notify_rust::NotificationHandle>;

/// What a job does on the home thread.
type Job = Box<dyn FnOnce(&mut Local) + Send>;

/// A job that needs the handle to itself: it gets the slot that holds it.
type Alone = Box<dyn FnOnce(&mut Option<Shared>) + Send>;

/// A future the home thread runs, which may borrow the handle.
type Task = Pin<Box<dyn Future<Output = ()>>>;

/// The home thread's state.
struct Local {
    /// The handle, or `None` once a job took it.
    handle: Option<Shared>,
    tasks: Vec<Task>,
    /// Jobs that need the handle to themselves, waiting for the tasks.
    waiting: VecDeque<Alone>,
}

impl Local {
    /// Runs the waiting jobs that need the handle alone, once no task
    /// borrows it.
    fn run_waiting(&mut self) {
        while self.tasks.is_empty() {
            let Some(job) = self.waiting.pop_front() else {
                return;
            };
            job(&mut self.handle);
        }
    }
}

/// Wakes the home thread, from a task's waker or a new job.
struct Alarm {
    thread: Thread,
    rung: AtomicBool,
}

impl Wake for Alarm {
    fn wake(self: Arc<Self>) {
        self.wake_by_ref();
    }

    fn wake_by_ref(self: &Arc<Self>) {
        self.rung.store(true, Ordering::Release);
        self.thread.unpark();
    }
}

/// A handle's home: the thread that owns it, and the way to send it jobs.
/// Dropping it ends the thread once its futures finish, which drops the
/// handle there.
pub struct Home {
    /// `None` once [`Drop`] has closed the channel.
    jobs: Option<mpsc::Sender<Job>>,
    alarm: Arc<Alarm>,
}

/// Why [`Home::show`] made no handle: notify-rust's error, or a panic
/// inside notify-rust, which the home thread caught.
pub enum Failure {
    Notify(notify_rust::error::Error),
    Panicked(crate::Panic),
}

/// What [`Home::show`] reports about the handle it made.
pub struct Made {
    pub home: Home,
    /// Whether dbus-rs made the handle, whose async methods panic.
    pub dbus: bool,
}

impl Home {
    /// Starts a home thread, which runs `make` to show the notification
    /// and keeps the handle it returns. The receiver answers once `make`
    /// returned: the home, or notify-rust's error.
    pub fn show(
        make: impl FnOnce() -> notify_rust::error::Result<notify_rust::NotificationHandle>
            + Send
            + 'static,
    ) -> std::io::Result<oneshot::Receiver<Result<Made, Failure>>> {
        let (ready, answer) = oneshot::channel();
        let (jobs, inbox) = mpsc::channel::<Job>();
        thread::Builder::new()
            .name("ferro-notify_rust handle".into())
            .spawn(move || {
                let alarm = Arc::new(Alarm {
                    thread: thread::current(),
                    rung: AtomicBool::new(false),
                });
                let handle = match crate::capture(make) {
                    Ok(Ok(handle)) => handle,
                    Ok(Err(failure)) => {
                        let _ = ready.send(Err(Failure::Notify(failure)));
                        return;
                    }
                    Err(panic) => {
                        let _ = ready.send(Err(Failure::Panicked(panic)));
                        return;
                    }
                };
                let dbus = format!("{handle:?}").starts_with("NotificationHandle { inner: Dbus(");
                let home = Self {
                    jobs: Some(jobs),
                    alarm: Arc::clone(&alarm),
                };
                if ready.send(Ok(Made { home, dbus })).is_err() {
                    return;
                }
                serve(&alarm, &inbox, handle);
            })?;
        Ok(answer)
    }

    /// Sends `job` and wakes the thread. A home whose thread is gone
    /// drops the job, and its receiver then reports `Canceled`.
    fn send(&self, job: Job) {
        if let Some(jobs) = &self.jobs {
            let _ = jobs.send(job);
        }
        self.alarm.thread.unpark();
    }

    /// Runs `work` on the handle, borrowed, as soon as the thread takes
    /// the job. `None` once a job took the handle.
    pub fn call<R: Send + 'static>(
        &self,
        work: impl FnOnce(&notify_rust::NotificationHandle) -> R + Send + 'static,
    ) -> oneshot::Receiver<Option<R>> {
        let (reply, answer) = oneshot::channel();
        self.send(Box::new(move |local| {
            let _ = reply.send(local.handle.as_deref().map(work));
        }));
        answer
    }

    /// Runs the future `make` builds from the handle until it finishes, or
    /// until the receiver is dropped, which drops it. `None` once a job
    /// took the handle. Only zbus's calls are futures, so a build without
    /// `z` has none.
    #[cfg(feature = "z")]
    pub fn task<R: Send + 'static, F: Future<Output = R> + 'static>(
        &self,
        make: impl FnOnce(Shared) -> F + Send + 'static,
    ) -> oneshot::Receiver<Option<R>> {
        let (mut reply, answer) = oneshot::channel();
        self.send(Box::new(move |local| {
            let Some(handle) = local.handle.clone() else {
                let _ = reply.send(None);
                return;
            };
            let work = make(handle);
            local.tasks.push(Box::pin(async move {
                let outcome = {
                    let cancelled = reply.cancellation();
                    futures_lite::future::or(async { Some(work.await) }, async {
                        cancelled.await;
                        None
                    })
                    .await
                };
                if let Some(value) = outcome {
                    let _ = reply.send(Some(value));
                }
            }));
        }));
        answer
    }

    /// Runs `work` with the handle to itself, once no future borrows it:
    /// the slot that holds it, from which a consuming call takes it.
    pub fn alone<R: Send + 'static>(
        &self,
        work: impl FnOnce(&mut Option<Shared>) -> R + Send + 'static,
    ) -> oneshot::Receiver<R> {
        let (reply, answer) = oneshot::channel();
        self.send(Box::new(move |local| {
            local.waiting.push_back(Box::new(move |slot| {
                let _ = reply.send(work(slot));
            }));
        }));
        answer
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        // The channel closes before the thread wakes: a field drops only
        // after this method returns, so a wake first could find the
        // channel open, sleep again, and never end. The thread then
        // notices the closed channel and ends once its futures do.
        drop(self.jobs.take());
        self.alarm.thread.unpark();
    }
}

/// The home thread's loop: takes jobs, runs the waiting ones, polls the
/// futures, and sleeps until a waker or a job wakes it, until every
/// sender is gone and no future is left.
fn serve(alarm: &Arc<Alarm>, inbox: &mpsc::Receiver<Job>, handle: notify_rust::NotificationHandle) {
    let mut local = Local {
        handle: Some(Rc::new(handle)),
        tasks: Vec::new(),
        waiting: VecDeque::new(),
    };
    let waker = Waker::from(Arc::clone(alarm));
    loop {
        let mut closed = false;
        loop {
            match inbox.try_recv() {
                Ok(job) => job(&mut local),
                Err(mpsc::TryRecvError::Empty) => break,
                Err(mpsc::TryRecvError::Disconnected) => {
                    closed = true;
                    break;
                }
            }
        }
        local.run_waiting();
        let mut context = Context::from_waker(&waker);
        local
            .tasks
            .retain_mut(|task| task.as_mut().poll(&mut context).is_pending());
        local.run_waiting();
        if closed && local.tasks.is_empty() {
            return;
        }
        if !alarm.rung.swap(false, Ordering::AcqRel) {
            thread::park();
        }
    }
}
