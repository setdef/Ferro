// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for Windows: the toast handle.
//!
//! `show` builds and shows a toast, and the handle's waits block on a
//! channel the toast's callbacks feed (notify-rust 4.19.0
//! `src/windows.rs:14-48`, `:109-144`). Nothing outside notify-rust can
//! close that channel, so the waits run on a thread of the gem's, which an
//! interrupt does not wait for (`wait_thread.rs`).

use std::sync::{Mutex, MutexGuard, PoisonError, TryLockError};

use ferro_notify_rust_core::slot::Slot;
use magnus::{Error, Ruby};
use notify_rust::{CloseReason, NotificationResponse};

use crate::notification::Holds;
use crate::{error, finish, gvl, wait_thread};

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "windows";

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on Windows
/// (`src/windows.rs:99-107`).
///
/// A wait takes notify-rust's handle out, as
/// notify-rust's waits take `self` (`:111`, `:123`, `:136`), and so does the
/// end of `show`'s block, where Rust drops it; afterwards every call raises
/// `IOError` naming the call that took it
/// (`slot.rs`; `docs/contributors/design/translation.md`).
///
/// The type is this library's, so that a process has one type record for it,
/// and every Ferro gem's extension uses the handles another makes
/// (`docs/contributors/adr/010.md`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle(Mutex<Slot<notify_rust::NotificationHandle>>);

impl Handle {
    const fn new(handle: notify_rust::NotificationHandle) -> Self {
        Self(Mutex::new(Slot::Live(handle)))
    }

    fn lock(&self) -> MutexGuard<'_, Slot<notify_rust::NotificationHandle>> {
        match self.0.try_lock() {
            Ok(guard) => guard,
            Err(TryLockError::Poisoned(poisoned)) => poisoned.into_inner(),
            Err(TryLockError::WouldBlock) => self.0.lock().unwrap_or_else(PoisonError::into_inner),
        }
    }

    /// Takes notify-rust's handle out for the wait `by` and runs `work` on
    /// it on a thread of the gem's, waiting for it with the GVL released in
    /// a wait an interrupt ends (`wait_thread.rs`); raises `IOError` if a
    /// consuming call already took it.
    fn consume<T: Send + 'static>(
        &self,
        ruby: &Ruby,
        by: &'static str,
        work: impl FnOnce(notify_rust::NotificationHandle) -> T + Send + 'static,
    ) -> Result<T, Error> {
        let taken = self.lock().take(by);
        let handle = taken.map_err(|earlier| error::consumed(ruby, earlier))?;
        finish(ruby, wait_thread::run(ruby, move || work(handle))?)
    }

    /// Shows `notification`, and answers its handle (`src/notification.rs:582-586`).
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which takes effect once the toast is shown.
    pub fn show(ruby: &Ruby, notification: &notify_rust::Notification) -> Result<Self, Error> {
        finish(ruby, gvl::without_gvl(ruby, || notification.show())?)?
            .map(Self::new)
            .map_err(|failure| error::notify_error(ruby, &failure))
    }

    /// Ends the handle's scope, which `by` names, where Rust drops it, unless
    /// a wait has used it up.
    ///
    /// # Errors
    ///
    /// None on Windows.
    pub fn release(&self, _ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let handle = self.lock().release(by);
        drop(handle);
        Ok(())
    }

    /// notify-rust's derived `Debug` (`src/windows.rs:103`).
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up.
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let text = self.lock().get_mut().map(|handle| format!("{handle:?}"));
        text.map_err(|by| error::consumed(ruby, by))
    }

    /// Waits for the person, and answers the string `wait_for_action` passes its
    /// closure (`src/windows.rs:110-120`). It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn wait_for_action(&self, ruby: &Ruby) -> Result<Option<String>, Error> {
        self.consume(ruby, "NotificationHandle#wait_for_action", |handle| {
            let mut seen = None;
            handle.wait_for_action(|action| seen = Some(action.to_owned()));
            seen
        })
    }

    /// Waits for the person, and answers what they did (`src/windows.rs:122-133`). It uses the
    /// handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, the exception for
    /// notify-rust's error, `Ferro::NotifyRust::Error` for its panic, and the one an
    /// interrupt raised.
    pub fn wait_for_response(&self, ruby: &Ruby) -> Result<Option<NotificationResponse>, Error> {
        let outcome = self.consume(ruby, "NotificationHandle#wait_for_response", |handle| {
            let mut seen = None;
            handle
                .wait_for_response(|response: &NotificationResponse| {
                    seen = Some(response.clone());
                })
                .map(|()| seen)
        })?;
        outcome.map_err(|failure| error::notify_error(ruby, &failure))
    }

    /// Waits for the notification to close, and answers why, or `None` where
    /// the person acted on it instead (`src/windows.rs:135-143`). It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn on_close(&self, ruby: &Ruby) -> Result<Option<CloseReason>, Error> {
        self.consume(ruby, "NotificationHandle#on_close", |handle| {
            // A close handler is `Fn` (`src/response.rs:145-166`), so it
            // records the reason through a `Cell`.
            let seen = std::cell::Cell::new(None);
            handle.on_close(|reason: CloseReason| seen.set(Some(reason)));
            seen.get()
        })
    }
}

impl Holds for Handle {
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        let mut guard = self.lock();
        // The handle dereferences to its notification, as notify-rust's
        // Windows NotificationHandle does; the call coerces it.
        let outcome = guard.get_mut().map(|handle| operation(handle));
        drop(guard);
        outcome.map_err(|by| error::consumed(ruby, by))
    }

    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.with(ruby, |notification| operation(&*notification))
    }
}
