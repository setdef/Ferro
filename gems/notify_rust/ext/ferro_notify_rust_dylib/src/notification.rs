// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `Ferro::NotifyRust::Notification`, notify-rust's builder
//! (`gems/notify_rust/docs/contributors/design.md`, "Notification is a native
//! object").
//!
//! The same calls serve every object that holds a notification: the
//! `Notification` itself, and on Linux and Windows a `NotificationHandle`,
//! which dereferences to the notification it showed
//! (notify-rust 4.19.0 `src/xdg/mod.rs:330-354`, `src/windows.rs:146-158`).
//! [`Holds`] is what they share.

use std::sync::{Mutex, PoisonError};

use ferro_notify_rust_core::capture;
use ferro_notify_rust_core::notification::initialize_with;
use magnus::{typed_data::Obj, value::ReprValue, Error, Ruby, TypedData};

use crate::settle;

/// An object holding one of notify-rust's notifications.
///
/// An `operation` may run with the GVL released, when a Linux handle waits
/// for its turn (`lock.rs`), so it must not touch Ruby: callers convert
/// their arguments first and build Ruby values from what it returns.
pub trait Holds {
    /// Runs `operation` on the notification. Raises when there is none:
    /// `TypeError` for a notification only allocated, `IOError` for a handle a
    /// consuming call used up (`slot.rs`).
    ///
    /// # Errors
    ///
    /// Those, and the exception an interrupt raised as a handle waited for its
    /// turn.
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error>;

    /// Runs `operation` as `with` does, for one that does work (reads a
    /// file) which must run without the GVL. A Linux handle takes its turn
    /// with the GVL released even when it is free; the rest run it as
    /// `with` does.
    ///
    /// # Errors
    ///
    /// As [`Holds::with`].
    #[cfg(all(unix, not(target_os = "macos")))]
    fn with_released<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        self.with(ruby, operation)
    }

    /// Runs `operation` on the notification, read only, as Rust's `&self`
    /// methods borrow it.
    ///
    /// # Errors
    ///
    /// As [`Holds::with`].
    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error>;
}

/// The Ruby `Ferro::NotifyRust::Notification`.
///
/// notify-rust's `Notification` is `Send` and `Sync`; the `Mutex` lets a frozen
/// one be shared between Ractors (the `SAFETY` comment in `lib.rs`). Every setter
/// runs with the GVL held and takes the lock only for its own call, so the lock
/// is never held across a wait.
///
/// Ruby's allocator makes it empty. `Notification::new` runs `exe_name`, which
/// unwraps the executable's path, file name, and UTF-8 text (notify-rust 4.19.0
/// `src/notification.rs:24-33`), and a panic inside magnus's `extern "C"`
/// allocator would abort the process. So `initialize`, a method magnus guards,
/// builds the notification under `capture`, and a panic raises `Error`.
/// Undefining the allocator instead would take Ruby's `dup` and `clone`
/// away, which would then need native versions that keep Ruby's semantics:
/// singleton classes, instance variables, and `clone(freeze:)`.
///
/// The type is this library's, so that a process has one type record for it,
/// and every Ferro gem's extension takes the notifications another makes
/// (`docs/contributors/adr/010.md`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::Notification",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Notification(Mutex<Option<notify_rust::Notification>>);

/// The empty notification Ruby's allocator makes, for `new` and `dup`.
impl Default for Notification {
    fn default() -> Self {
        Self(Mutex::new(None))
    }
}

/// What a notification not yet initialized, one from
/// `Notification.allocate`, raises: Ruby's own `TypeError` in Ruby's words,
/// as `Time.allocate.year` raises "uninitialized Time"
/// (`docs/contributors/design/translation.md`: a breach of Ruby's rules
/// raises Ruby's class).
const UNINITIALIZED: &str = "uninitialized Ferro::NotifyRust::Notification";

/// The `TypeError` an uninitialized notification raises.
fn uninitialized(ruby: &Ruby) -> Error {
    Error::new(ruby.exception_type_error(), UNINITIALIZED)
}

impl Notification {
    /// Holds `notification`.
    #[must_use]
    pub const fn new(notification: notify_rust::Notification) -> Self {
        Self(Mutex::new(Some(notification)))
    }

    /// A copy of the notification, as notify-rust's `finalize` makes
    /// (`src/notification.rs:514-519`).
    ///
    /// # Errors
    ///
    /// `TypeError` for a notification only allocated.
    pub fn copy(&self, ruby: &Ruby) -> Result<notify_rust::Notification, Error> {
        self.with_ref(ruby, notify_rust::Notification::finalize)
    }

    /// `initialize`: `Notification::new` (`src/notification.rs:129-137`).
    /// Ruby code can call it again, through `send`, on a notification it
    /// already built; a frozen one, which Ractors may share, refuses.
    ///
    /// # Errors
    ///
    /// `FrozenError`, and `Ferro::NotifyRust::Error` for notify-rust's panic.
    pub fn initialize(ruby: &Ruby, rb_self: Obj<Self>) -> Result<(), Error> {
        rb_self.check_frozen()?;
        settle(
            ruby,
            initialize_with(&rb_self.0, notify_rust::Notification::new),
        )
    }

    /// `initialize_copy`: Ruby's `dup` and `clone` copy the notification,
    /// as notify-rust's `Clone` does.
    ///
    /// # Errors
    ///
    /// `FrozenError`, and `TypeError` for an `other` only allocated.
    pub fn initialize_copy(ruby: &Ruby, rb_self: Obj<Self>, other: &Self) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let copy = other.copy(ruby)?;
        *rb_self.0.lock().unwrap_or_else(PoisonError::into_inner) = Some(copy);
        Ok(())
    }
}

impl Holds for Notification {
    fn with<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&mut notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        // A panic in a setter runs under `capture` before the lock is
        // released, so the notification holds no broken invariant. The
        // error is built once the lock is released: nothing of Ruby's
        // happens under it.
        let outcome = self
            .0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .as_mut()
            .map(operation);
        outcome.ok_or_else(|| uninitialized(ruby))
    }

    fn with_ref<R>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&notify_rust::Notification) -> R,
    ) -> Result<R, Error> {
        let outcome = self
            .0
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .as_ref()
            .map(operation);
        outcome.ok_or_else(|| uninitialized(ruby))
    }
}

/// Runs `operation` on the notification `holder` holds, which changes it as
/// notify-rust's `&mut self` methods do, catching a panic.
///
/// # Errors
///
/// `FrozenError` for a frozen holder, `Ferro::NotifyRust::Error` for a panic,
/// and what [`Holds::with`] raises.
pub fn change<T: Holds + TypedData, R>(
    ruby: &Ruby,
    holder: Obj<T>,
    operation: impl FnOnce(&mut notify_rust::Notification) -> R,
) -> Result<R, Error> {
    holder.check_frozen()?;
    let outcome = holder.with(ruby, |notification| capture(|| operation(notification)))?;
    settle(ruby, outcome)
}

/// As [`change`], for an `operation` that reads a file, which a handle runs
/// without the GVL, and that may fail with one of notify-rust's errors.
///
/// # Errors
///
/// As [`change`], and the exception for notify-rust's error.
#[cfg(all(unix, not(target_os = "macos")))]
pub fn try_change<T: Holds + TypedData>(
    ruby: &Ruby,
    holder: Obj<T>,
    operation: impl FnOnce(&mut notify_rust::Notification) -> notify_rust::error::Result<()>,
) -> Result<(), Error> {
    holder.check_frozen()?;
    let outcome = holder.with_released(ruby, |notification| capture(|| operation(notification)))?;
    settle(ruby, outcome)?.map_err(|failure| crate::error::notify_error(ruby, &failure))
}
