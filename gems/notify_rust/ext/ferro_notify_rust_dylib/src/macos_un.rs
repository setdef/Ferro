// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for macOS with `preview-macos-un`.
//!
//! It is the `UNUserNotificationCenter` handle, scheduling, the authorization
//! and settings functions, and mac-notification-sys's two application
//! functions, which notify-rust deprecates there.
//!
//! notify-rust's `show`, `update`, and the waits block in
//! mac-usernotifications's `block_on_current`, which on the main thread
//! runs the main run loop and elsewhere waits for it to run
//! (mac-usernotifications 0.3.1 `src/lib.rs:211-225`); nothing outside it
//! can end that, so they run with the GVL released and no unblocking
//! function. The async functions wait on channels the notification
//! center's queue answers, from any thread, so the gem polls them as it
//! polls Linux's futures, and an interrupt ends the wait.

use std::future::Future;
use std::pin::pin;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, TryLockError};

use ferro_notify_rust_core::bundle::{record_bundle, refusal, refused_show};
use ferro_notify_rust_core::capture;
use ferro_notify_rust_core::durations::schedule_delay;
use ferro_notify_rust_core::slot::Slot;
use mac_usernotifications::NotificationSettings;
use magnus::rb_sys::{AsRawValue, FromRawValue};
use magnus::{prelude::*, Error, Exception, Ruby, TryConvert, Value};
use notify_rust::error::MacOsError;
use notify_rust::{CloseReason, NotificationId, NotificationResponse};

use crate::kept::{CrateError, Kept, KEPT};
use crate::notification::Holds;
use crate::{error, finish, gvl, settle};

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "macos";

/// What a call raises on the thread whose own `update`, `update_async`, or
/// `close_async` holds the handle, as from a signal trap that runs during
/// it: waiting would wait for itself.
const BORROWED: &str =
    "already borrowed: this thread's own update or close is using this NotificationHandle";

/// The Ruby `Ferro::NotifyRust::NotificationHandle` with `preview-macos-un`
/// (`src/macos/unusernotifications.rs:12-23`).
///
/// A wait takes notify-rust's
/// handle out, as its waits take `self` (`:112`, `:139`, `:155`), and so
/// does the end of `show`'s block, where Rust drops it; afterwards every
/// call raises `IOError` naming the call that took it. Every other call
/// borrows it under a mutex, waited for with the GVL released.
///
/// The type is this library's, so that a process has one type record for it,
/// and every Ferro gem's extension uses the handles another makes
/// (`docs/contributors/adr/010.md`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::NotificationHandle",
    free_immediately,
    size
)]
pub struct Handle(Arc<Held>);

/// What a [`Handle`] holds.
///
/// Another gem may keep a handle's Ruby object nowhere that Ruby's collector
/// looks, and Ruby collects while the GVL is released, so each call keeps this
/// until it returns.
struct Held {
    slot: Mutex<Slot<notify_rust::NotificationHandle>>,
    /// The Ruby thread (`object_id`) holding the mutex across a release of
    /// the GVL, or 0.
    holder: AtomicU64,
}

/// The current Ruby thread's `object_id`.
fn owner(ruby: &Ruby) -> Result<u64, Error> {
    let thread = ruby.thread_current();
    // SAFETY: `rb_obj_id` (`gc.c:2233-2240` at Ruby v4.0.9) takes any
    // object's `VALUE` and returns an Integer `VALUE`; `thread` is a live
    // Thread, and this runs with the GVL held. Unlike `funcall("__id__")`,
    // no Ruby method that code could redefine is dispatched.
    #[allow(unsafe_code)]
    let id = unsafe { Value::from_raw(rb_sys::rb_obj_id(thread.as_raw())) };
    u64::try_convert(id)
}

/// Clears the handle's holder when the turn that set it ends.
struct Turn<'a>(&'a AtomicU64);

impl Drop for Turn<'_> {
    fn drop(&mut self) {
        self.0.store(0, Ordering::Release);
    }
}

impl Held {
    /// The mutex: at once when it is free, else waited for with the GVL
    /// released, so the thread holding it, which may need the GVL back to
    /// finish, can; `ThreadError` when this thread holds it already.
    fn lock(
        &self,
        ruby: &Ruby,
    ) -> Result<MutexGuard<'_, Slot<notify_rust::NotificationHandle>>, Error> {
        match self.slot.try_lock() {
            Ok(guard) => return Ok(guard),
            Err(TryLockError::Poisoned(poisoned)) => return Ok(poisoned.into_inner()),
            Err(TryLockError::WouldBlock) => {}
        }
        if self.holder.load(Ordering::Acquire) == owner(ruby)? {
            return Err(Error::new(ruby.exception_thread_error(), BORROWED));
        }
        let locked = gvl::without_gvl(ruby, || {
            self.slot.lock().unwrap_or_else(PoisonError::into_inner)
        })?;
        finish(ruby, locked)
    }

    /// Runs `work` on the handle with the GVL released, holding the mutex
    /// and recording this thread as its holder meanwhile.
    fn borrowed<T>(
        &self,
        ruby: &Ruby,
        work: impl FnOnce(&mut notify_rust::NotificationHandle) -> T,
    ) -> Result<T, Error> {
        let mut guard = self.lock(ruby)?;
        let handle = guard.get_mut().map_err(|by| error::consumed(ruby, by))?;
        let held = self.hold(ruby)?;
        let outcome = gvl::without_gvl(ruby, || work(handle));
        drop(held);
        drop(guard);
        finish(ruby, outcome?)
    }

    /// Records this thread as the holder of the mutex until the guard it
    /// returns drops, for a call that holds the mutex across a release of
    /// the GVL.
    fn hold(&self, ruby: &Ruby) -> Result<Turn<'_>, Error> {
        self.holder.store(owner(ruby)?, Ordering::Release);
        Ok(Turn(&self.holder))
    }

    /// Takes notify-rust's handle out for the consuming call `by` and runs
    /// `work` on it with the GVL released; raises `IOError` if a consuming
    /// call already took it.
    fn consume<T>(
        &self,
        ruby: &Ruby,
        by: &'static str,
        work: impl FnOnce(notify_rust::NotificationHandle) -> T,
    ) -> Result<T, Error> {
        let taken = self.lock(ruby)?.take(by);
        let handle = taken.map_err(|earlier| error::consumed(ruby, earlier))?;
        finish(ruby, gvl::without_gvl(ruby, || work(handle))?)
    }
}

impl Handle {
    fn new(handle: notify_rust::NotificationHandle) -> Self {
        Self(Arc::new(Held {
            slot: Mutex::new(Slot::Live(handle)),
            holder: AtomicU64::new(0),
        }))
    }

    /// Runs `operation`, a call that answers a handle and blocks, with the GVL
    /// released, or refuses it.
    fn shown(
        ruby: &Ruby,
        operation: impl FnOnce() -> notify_rust::error::Result<notify_rust::NotificationHandle>,
    ) -> Result<Self, Error> {
        let shown = gvl::without_gvl(ruby, || refused_show().and_then(|()| operation()))?;
        finish(ruby, shown)?
            .map(Self::new)
            .map_err(|failure| error::raised(ruby, failure))
    }

    /// Sends `notification`, and answers its handle (`src/notification.rs:567-572`;
    /// `unusernotifications.rs:273-283`).
    ///
    /// # Errors
    ///
    /// `Ferro::NotifyRust::Error::MacUserNotifications` outside an application
    /// bundle, the exception for notify-rust's error or panic, and the one an
    /// interrupt raised, which takes effect once notify-rust returns.
    pub fn show(ruby: &Ruby, notification: &notify_rust::Notification) -> Result<Self, Error> {
        Self::shown(ruby, || notification.show())
    }

    /// Sends `notification` as `show_async` does (`src/notification.rs:574-580`),
    /// polled until the notification center has the request.
    ///
    /// # Errors
    ///
    /// `Ferro::NotifyRust::Error::MacUserNotifications` outside an application
    /// bundle, the exception for notify-rust's error or panic, and the one an
    /// interrupt raised.
    pub fn show_async(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
    ) -> Result<Self, Error> {
        refused_show().map_err(|failure| error::raised(ruby, failure))?;
        let sent = gvl::wait(ruby, pin!(notification.show_async()))?;
        finish(ruby, sent)?
            .map(Self::new)
            .map_err(|failure| error::raised(ruby, failure))
    }

    /// `NotificationHandle::new` (`unusernotifications.rs:25-40`): sends
    /// `notification` at once. notify-rust panics when the center refuses it,
    /// which raises `Ferro::NotifyRust::Error` with the panic's message.
    ///
    /// # Errors
    ///
    /// `Ferro::NotifyRust::Error::MacUserNotifications` outside an application
    /// bundle, the exception for notify-rust's error or panic, and the one an
    /// interrupt raised, which takes effect once notify-rust returns.
    pub fn of(ruby: &Ruby, notification: notify_rust::Notification) -> Result<Self, Error> {
        refused_show().map_err(|failure| error::raised(ruby, failure))?;
        let sent = gvl::without_gvl(ruby, move || {
            notify_rust::NotificationHandle::new(notification)
        })?;
        finish(ruby, sent).map(Self::new)
    }

    /// Schedules `notification` for `time` (`src/notification.rs:521-528`).
    ///
    /// # Errors
    ///
    /// `Ferro::NotifyRust::Error::MacUserNotifications` outside an application
    /// bundle, the exception for notify-rust's error or panic, and the one an
    /// interrupt raised, which takes effect once notify-rust returns.
    pub fn schedule(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
        time: chrono::DateTime<chrono::Utc>,
    ) -> Result<Self, Error> {
        Self::shown(ruby, || notification.schedule(time))
    }

    /// Schedules `notification` for `timestamp`, in seconds since the epoch
    /// (`src/notification.rs:530-537`; `unusernotifications.rs:293-307`).
    ///
    /// # Errors
    ///
    /// As [`Handle::schedule`], and `ArgumentError` for a timestamp whose delay
    /// no `Duration` holds.
    pub fn schedule_raw(
        ruby: &Ruby,
        notification: &notify_rust::Notification,
        timestamp: f64,
    ) -> Result<Self, Error> {
        // notify-rust gives `Duration::from_secs_f64` the seconds to wait,
        // which panics for one it cannot hold: refused first, with the panic's
        // text (`docs/contributors/design/translation.md`, "The error rule").
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs_f64();
        schedule_delay(timestamp, now)
            .map_err(|message| Error::new(ruby.exception_arg_error(), message))?;
        Self::shown(ruby, || notification.schedule_raw(timestamp))
    }

    /// Ends the handle's scope, which `by` names: drops notify-rust's handle,
    /// which stops observing the notification and leaves it shown
    /// (`unusernotifications.rs:12-18`), unless a wait has used it up.
    ///
    /// # Errors
    ///
    /// `ThreadError` where this thread's own update or close holds the handle,
    /// and the exception an interrupt raised.
    pub fn release(&self, ruby: &Ruby, by: &'static str) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        let handle = held.lock(ruby)?.release(by);
        drop(handle);
        Ok(())
    }

    /// notify-rust's derived `Debug` (`unusernotifications.rs:19`), which shows
    /// the notification and mac-usernotifications's handle.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn debug(&self, ruby: &Ruby) -> Result<String, Error> {
        let held = Arc::clone(&self.0);
        let text = held
            .lock(ruby)?
            .get_mut()
            .map(|handle| format!("{handle:?}"));
        text.map_err(|by| error::consumed(ruby, by))
    }

    /// The notification's identifier: `id` (`unusernotifications.rs:61-64`).
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn id(&self, ruby: &Ruby) -> Result<NotificationId, Error> {
        let held = Arc::clone(&self.0);
        let id = held.lock(ruby)?.get_mut().map(|handle| handle.id());
        id.map_err(|by| error::consumed(ruby, by))
    }

    /// Sends the changed notification again under its identifier: `update`
    /// (`unusernotifications.rs:79-88`), which blocks on the main run loop.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, the exception for
    /// notify-rust's error or panic, a missing bundle among them, and the one an interrupt raised, which takes
    /// effect once notify-rust returns.
    pub fn update(&self, ruby: &Ruby) -> Result<(), Error> {
        Arc::clone(&self.0)
            .borrowed(ruby, |handle| refused_show().and_then(|()| handle.update()))?
            .map_err(|failure| error::raised(ruby, failure))
    }

    /// Sends the changed notification again as `update_async` does
    /// (`unusernotifications.rs:90-96`), polled until it is sent.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, the exception for
    /// notify-rust's error or panic, a missing bundle among them, and the one an interrupt raised.
    pub fn update_async(&self, ruby: &Ruby) -> Result<(), Error> {
        refused_show().map_err(|failure| error::raised(ruby, failure))?;
        let held = Arc::clone(&self.0);
        let mut guard = held.lock(ruby)?;
        let handle = guard.get_mut().map_err(|by| error::consumed(ruby, by))?;
        let turn = held.hold(ruby)?;
        let outcome = gvl::wait(ruby, pin!(handle.update_async()));
        drop(turn);
        drop(guard);
        finish(ruby, outcome?)?.map_err(|failure| error::raised(ruby, failure))
    }

    /// Asks the notification center to remove the notification, and returns at
    /// once: `close` (`unusernotifications.rs:98-101`).
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised, which takes
    /// effect once notify-rust returns.
    pub fn close(&self, ruby: &Ruby) -> Result<(), Error> {
        Arc::clone(&self.0).borrowed(ruby, |handle| handle.close())
    }

    /// Removes the notification as `close_async` does
    /// (`unusernotifications.rs:103-107`), polled until the notification center
    /// has removed it.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised.
    pub fn close_async(&self, ruby: &Ruby) -> Result<(), Error> {
        let held = Arc::clone(&self.0);
        let mut guard = held.lock(ruby)?;
        let handle = guard.get_mut().map_err(|by| error::consumed(ruby, by))?;
        let turn = held.hold(ruby)?;
        let outcome = gvl::wait(ruby, pin!(handle.close_async()));
        drop(turn);
        drop(guard);
        finish(ruby, outcome?)
    }

    /// Waits for the person, and answers the string `wait_for_action` passes
    /// its closure (`unusernotifications.rs:109-132`). It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised, which takes
    /// effect once notify-rust returns.
    pub fn wait_for_action(&self, ruby: &Ruby) -> Result<Option<String>, Error> {
        Arc::clone(&self.0).consume(ruby, "NotificationHandle#wait_for_action", |handle| {
            let mut seen = None;
            handle.wait_for_action(|action| seen = Some(action.to_owned()));
            seen
        })
    }

    /// Waits for the person, and answers what they did
    /// (`unusernotifications.rs:134-152`). It uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, the exception for
    /// notify-rust's error or panic, and the one an interrupt raised, which takes
    /// effect once notify-rust returns.
    pub fn wait_for_response(&self, ruby: &Ruby) -> Result<Option<NotificationResponse>, Error> {
        let by = "NotificationHandle#wait_for_response";
        let outcome = Arc::clone(&self.0).consume(ruby, by, |handle| {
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
    /// the person acted on it instead (`unusernotifications.rs:154-169`). It
    /// uses the handle up.
    ///
    /// # Errors
    ///
    /// `IOError` for a handle already used up, `ThreadError` where this
    /// thread's own update or close holds it, `Ferro::NotifyRust::Error` for
    /// notify-rust's panic, and the exception an interrupt raised, which takes
    /// effect once notify-rust returns.
    pub fn on_close(&self, ruby: &Ruby) -> Result<Option<CloseReason>, Error> {
        Arc::clone(&self.0).consume(ruby, "NotificationHandle#on_close", |handle| {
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
        let held = Arc::clone(&self.0);
        let mut guard = held.lock(ruby)?;
        // The handle dereferences to its notification, as notify-rust's
        // does (`unusernotifications.rs:211-223`); the call coerces it.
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

/// The variants of mac-usernotifications's `Error` at 0.3.1
/// (`src/error.rs:1-20`), each a class under Ruby's `MacOsError`.
const MAC_OS_ERRORS: &[&str] = &[
    "NoBundleIdentifier",
    "NotificationRejected",
    "ResponseDeliveryInterupted",
    "MainThreadNotRunning",
];

/// The `MacOsError` Ruby raises for `failure`.
///
/// It has the class of the variant, which its derived `Debug` text names, or
/// the base class for a variant a later release adds, since the enum is
/// `#[non_exhaustive]`, with its `Display` text and its `Debug` text.
#[must_use]
pub fn mac_os_error(ruby: &Ruby, failure: &MacOsError) -> Error {
    error::raising(mac_os_exception(ruby, failure))
}

/// The exception that [`mac_os_error`] raises.
pub(crate) fn mac_os_exception(ruby: &Ruby, failure: &MacOsError) -> Result<Exception, Error> {
    let debug = format!("{failure:?}");
    let name: String = debug
        .chars()
        .take_while(|character| character.is_alphanumeric() || *character == '_')
        .collect();
    let path = MAC_OS_ERRORS
        .iter()
        .find(|known| **known == name)
        .map_or_else(|| vec!["MacOsError"], |known| vec!["MacOsError", known]);
    let debug = ruby.str_new(&debug).as_value();
    error::exception(ruby, &path, &[failure.to_string()], &[("@debug", debug)])
}

/// Whether the process has a bundle identifier: `check_bundle`
/// (`src/macos/mod.rs:41`; mac-usernotifications `src/lib.rs:236-244`).
///
/// # Errors
///
/// `Ferro::NotifyRust::MacOsError::NoBundleIdentifier` where it has none, and
/// `Ferro::NotifyRust::Error` for a panic.
pub fn check_bundle(ruby: &Ruby) -> Result<(), Error> {
    settle(ruby, capture(notify_rust::check_bundle))?
        .map_err(|failure| mac_os_error(ruby, &failure))
}

/// Runs `work`, refused first as [`refusal`] says, with the GVL released,
/// and raises the error it returned.
fn blocking<T>(ruby: &Ruby, work: impl FnOnce() -> Result<T, MacOsError>) -> Result<T, Error> {
    let outcome = gvl::without_gvl(ruby, || refusal().and_then(|()| work()))?;
    finish(ruby, outcome)?.map_err(|failure| mac_os_error(ruby, &failure))
}

/// Polls `future`, refused first as [`refusal`] says, until it is ready,
/// with the GVL released and Ruby able to interrupt, and raises the error
/// it returned.
fn awaited<T>(
    ruby: &Ruby,
    future: impl Future<Output = Result<T, MacOsError>> + Send,
) -> Result<T, Error> {
    refusal().map_err(|failure| mac_os_error(ruby, &failure))?;
    let outcome = gvl::wait(ruby, pin!(future))?;
    finish(ruby, outcome)?.map_err(|failure| mac_os_error(ruby, &failure))
}

/// Asks the person whether the application may notify them
/// (`src/macos/mod.rs:35-39`; mac-usernotifications `src/auth.rs:58-69`),
/// blocking on the main run loop.
///
/// # Errors
///
/// The `Ferro::NotifyRust::MacOsError` for the crate's error,
/// `NoBundleIdentifier` outside an application bundle among them,
/// `Ferro::NotifyRust::Error` for a panic, and the exception an interrupt
/// raised.
pub fn request_auth_blocking(ruby: &Ruby) -> Result<bool, Error> {
    blocking(ruby, notify_rust::request_auth_blocking)
}

/// Asks the person as [`request_auth_blocking`] does (mac-usernotifications
/// `src/auth.rs:49-56`), polled, so an interrupt ends the wait.
///
/// # Errors
///
/// The `Ferro::NotifyRust::MacOsError` for the crate's error,
/// `NoBundleIdentifier` outside an application bundle among them,
/// `Ferro::NotifyRust::Error` for a panic, and the exception an interrupt
/// raised.
pub fn request_auth(ruby: &Ruby) -> Result<bool, Error> {
    awaited(ruby, notify_rust::request_auth())
}

/// What the person allows the application (mac-usernotifications
/// `src/auth.rs:108-115`), blocking on the main run loop.
///
/// # Errors
///
/// The `Ferro::NotifyRust::MacOsError` for the crate's error,
/// `NoBundleIdentifier` outside an application bundle among them,
/// `Ferro::NotifyRust::Error` for a panic, and the exception an interrupt
/// raised.
pub fn get_notification_settings_blocking(ruby: &Ruby) -> Result<NotificationSettings, Error> {
    blocking(ruby, notify_rust::get_notification_settings_blocking)
}

/// What the person allows the application (mac-usernotifications
/// `src/auth.rs:99-106`), polled, so an interrupt ends the wait.
///
/// # Errors
///
/// The `Ferro::NotifyRust::MacOsError` for the crate's error,
/// `NoBundleIdentifier` outside an application bundle among them,
/// `Ferro::NotifyRust::Error` for a panic, and the exception an interrupt
/// raised.
pub fn get_notification_settings(ruby: &Ruby) -> Result<NotificationSettings, Error> {
    awaited(ruby, notify_rust::get_notification_settings())
}

/// mac-notification-sys's `set_application` (`src/lib.rs:146-158`), which
/// notify-rust deprecates here.
///
/// Before the process's first call, it records whether `check_bundle` failed
/// (`bundle.rs`), since the call hides from `check_bundle` that the process has
/// no bundle.
///
/// # Errors
///
/// `Ferro::NotifyRust::Error::MacNotificationSys`, since notify-rust exports no
/// name for mac-notification-sys's error in this build, and
/// `Ferro::NotifyRust::Error` for a panic.
pub fn set_application(ruby: &Ruby, bundle_ident: &str) -> Result<(), Error> {
    let outcome = capture(|| {
        record_bundle();
        #[allow(deprecated)]
        notify_rust::set_application(bundle_ident)
    });
    settle(ruby, outcome)?.map_err(|failure| {
        // The class is notify-rust's variant's, with mac-notification-sys's
        // texts, since notify-rust answers that crate's error bare here.
        let message = [failure.to_string()];
        let debug = ruby.str_new(&format!("{failure:?}")).as_value();
        let failure = notify_rust::error::Error::from(failure);
        let kept = Kept::of(ruby, CrateError::Notify(Arc::new(failure)));
        let keep = [("@debug", debug), (KEPT, kept)];
        error::raising(error::exception(
            ruby,
            &["Error", "MacNotificationSys"],
            &message,
            &keep,
        ))
    })
}

/// The bundle identifier of the application `app_name`, or Finder's
/// (mac-notification-sys `src/lib.rs:119-123`), deprecated here. It runs
/// `AppleScript`, so the GVL is released.
///
/// # Errors
///
/// `Ferro::NotifyRust::Error` for a panic, and the exception an interrupt
/// raised.
pub fn get_bundle_identifier_or_default(ruby: &Ruby, app_name: &str) -> Result<String, Error> {
    let found = gvl::without_gvl(ruby, || {
        #[allow(deprecated)]
        notify_rust::get_bundle_identifier_or_default(app_name)
    })?;
    finish(ruby, found)
}
