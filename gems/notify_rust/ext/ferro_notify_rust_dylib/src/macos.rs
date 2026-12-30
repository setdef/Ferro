// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for macOS without `preview-macos-un`: the
//! `NSUserNotificationCenter` handle, scheduling, and mac-notification-sys's
//! two application functions.
//!
//! mac-notification-sys waits on the main thread's run loop or a condition
//! variable that nothing outside it can signal (mac-notification-sys 0.6.16
//! `objc/notify.m:250-282`). A send that does not wait for the person runs
//! with the GVL released and no unblocking function, and lasts about two
//! seconds at most (`:5`, `:250-270`). The handle's waits for the person
//! run on a thread of the gem's, which an interrupt does not wait for
//! (`wait_thread.rs`).

use std::sync::{Mutex, PoisonError};

use ferro_notify_rust_core::capture;
use ferro_notify_rust_core::mac_os_error::{application_parts, notification_leaf};
use ferro_notify_rust_core::slot::Slot;
use magnus::{prelude::*, Error, Exception, Ruby};
use notify_rust::error::MacOsError;
use notify_rust::{CloseReason, NotificationResponse};

use crate::{error, finish, gvl, settle, wait_thread};

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "macos";

/// The Ruby `Ferro::NotifyRust::NotificationHandle` on macOS
/// (`src/macos/nsusernotifications.rs:5-12`).
///
/// It holds notify-rust's handle
/// until a wait or the end of `show` takes it, as notify-rust's waits take
/// `self` (`:32`, `:73`, `:113`) and Rust drops a handle at the end of its
/// scope; then every call raises `IOError` naming the call that took it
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

    fn slot(&self) -> std::sync::MutexGuard<'_, Slot<notify_rust::NotificationHandle>> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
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
        let taken = self.slot().take(by);
        let handle = taken.map_err(|earlier| error::consumed(ruby, earlier))?;
        finish(ruby, wait_thread::run(ruby, move || work(handle))?)
    }

    /// Runs `operation`, a call that answers a handle, with the GVL released.
    fn shown(
        ruby: &Ruby,
        operation: impl FnOnce() -> notify_rust::error::Result<notify_rust::NotificationHandle>,
    ) -> Result<Self, Error> {
        finish(ruby, gvl::without_gvl(ruby, operation)?)?
            .map(Self::new)
            .map_err(|failure| error::raised(ruby, failure))
    }

    /// A handle that holds a copy of `notification` (`src/notification.rs:567-572`).
    /// notify-rust sends it when a wait takes the handle, or when the handle
    /// drops, as [`Handle::release`] has it.
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which takes effect once notify-rust returns.
    pub fn show(ruby: &Ruby, notification: &notify_rust::Notification) -> Result<Self, Error> {
        Self::shown(ruby, || notification.show())
    }

    /// `NotificationHandle::new` (`nsusernotifications.rs:14-20`): a handle that
    /// holds `notification`, as `show` makes one (`:268-273`).
    ///
    /// # Errors
    ///
    /// `Ferro::NotifyRust::Error` for notify-rust's panic.
    pub fn of(ruby: &Ruby, notification: notify_rust::Notification) -> Result<Self, Error> {
        let made = capture(move || notify_rust::NotificationHandle::new(notification));
        settle(ruby, made).map(Self::new)
    }

    /// Schedules `notification` for `time` (`src/notification.rs:521-528`).
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which takes effect once notify-rust returns.
    pub fn schedule(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
        time: chrono::DateTime<chrono::Utc>,
    ) -> Result<Self, Error> {
        Self::shown(ruby, || notification.schedule(time))
    }

    /// Schedules `notification` for `timestamp`, in seconds since the epoch
    /// (`src/notification.rs:530-537`).
    ///
    /// Unlike UN's, it needs no guard against a timestamp no `Duration` holds:
    /// it hands the timestamp to Objective-C as text. On macOS 27 with
    /// mac-notification-sys 0.6.15 it returned for infinity, `1e300`, and `2e19`,
    /// and raised `Error::MacNotificationSys`, as for a time in the past, for
    /// `f64::NAN` and negative infinity.
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which takes effect once notify-rust returns.
    pub fn schedule_raw(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
        timestamp: f64,
    ) -> Result<Self, Error> {
        Self::shown(ruby, || notification.schedule_raw(timestamp))
    }

    /// Ends the handle's scope, which `by` names: drops notify-rust's handle,
    /// which sends the notification (`nsusernotifications.rs:142-162`), unless
    /// a wait has used it up; a drop does nothing to a handle moved away
    /// before.
    ///
    /// # Errors
    ///
    /// The exception for notify-rust's error or panic, and the one an interrupt
    /// raised, which takes effect once notify-rust returns.
    pub fn release(&self, ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let Some(handle) = self.slot().release(by) else {
            return Ok(());
        };
        finish(ruby, gvl::without_gvl(ruby, || drop(handle))?)
    }

    /// notify-rust's derived `Debug` (`nsusernotifications.rs:9`), which shows
    /// the notification the handle holds, `None` once one was sent.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up.
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let text = self.slot().get_mut().map(|handle| format!("{handle:?}"));
        text.map_err(|by| error::consumed(ruby, by))
    }

    /// Waits for the person, and answers the string `wait_for_action` passes its
    /// closure (`nsusernotifications.rs:23-62`). It uses the handle up.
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

    /// Waits for the person, and answers what they did (`nsusernotifications.rs:64-106`). It uses the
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
        outcome.map_err(|failure| error::raised(ruby, failure))
    }

    /// Waits for the notification to close, and answers why, or `None` where
    /// the person acted on it instead (`nsusernotifications.rs:108-139`). It uses the handle up.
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

/// A handle the garbage collector frees while it still holds a
/// notification (an interrupt between `show` and its block's `ensure` can
/// leave one) drops notify-rust's handle on a thread of its own: the drop
/// sends the notification (`nsusernotifications.rs:142-162`) and waits up
/// to about two seconds, which must not happen inside the collector with
/// the GVL held. A process that exits first may never send it.
impl Drop for Handle {
    fn drop(&mut self) {
        let held = self
            .0
            .get_mut()
            .unwrap_or_else(PoisonError::into_inner)
            .release("the garbage collector");
        if let Some(handle) = held {
            std::thread::spawn(move || drop(handle));
        }
    }
}

/// Sets the application that notifications come from (mac-notification-sys
/// `src/lib.rs:146-158`), which is one for the process: the first call wins,
/// whichever gem makes it.
///
/// # Errors
///
/// `Ferro::NotifyRust::MacOsError::Application`, whose error is an
/// `ApplicationError::AlreadySet` for any later call.
pub fn set_application(ruby: &Ruby, bundle_ident: &str) -> Result<(), Error> {
    settle(ruby, capture(|| notify_rust::set_application(bundle_ident)))?
        .map_err(|failure| mac_os_error(ruby, &failure))
}

/// The `Ferro::NotifyRust::MacOsError` for `failure`.
///
/// Ruby makes it from the names of its variant and its inner error's, and the bundle identifier that an
/// `ApplicationError` holds (mac-notification-sys 0.6.16 `src/error.rs:9-79`).
#[must_use]
pub fn mac_os_error(ruby: &Ruby, failure: &MacOsError) -> Error {
    error::raising(mac_os_exception(ruby, failure))
}

/// The exception that [`mac_os_error`] raises.
pub(crate) fn mac_os_exception(ruby: &Ruby, failure: &MacOsError) -> Result<Exception, Error> {
    let (outer, leaf, name) = match failure {
        MacOsError::Application(inner) => {
            let (leaf, name) = application_parts(inner);
            ("Application", leaf, Some(name))
        }
        MacOsError::Notification(inner) => ("Notification", notification_leaf(inner), None),
    };
    let names = (ruby.to_symbol(outer), ruby.to_symbol(leaf), name);
    error::class_at(ruby, &["MacOsError"])?.funcall("from_native", names)
}

/// The bundle identifier of the application `app_name`, or Finder's
/// (mac-notification-sys `src/lib.rs:119-123`). It runs `AppleScript`, so the
/// GVL is released.
///
/// # Errors
///
/// `Ferro::NotifyRust::Error` for a panic, and the exception an interrupt
/// raised.
pub fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: &str) -> Result<String, Error> {
    let found = gvl::without_gvl(ruby, || {
        notify_rust::get_bundle_identifier_or_default(app_name)
    })?;
    finish(ruby, found)
}
