// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! `GlobalHotKeyManager` (global-hotkey 0.11.0 `src/lib.rs:135-163`),
//! wrapped for the Ruby class of the same name.
//!
//! Every gem's extension that makes or uses a manager does it through
//! [`NativeManager`], which makes each call into the crate where the system
//! allows it, releases the GVL around a call that waits, and drops the
//! manager where it may drop
//! (`gems/global_hotkey/docs/contributors/design.md`, "Dropping a manager").

use ferro_global_hotkey_core::error::Failure;
use ferro_global_hotkey_core::guarded;
use ferro_global_hotkey_core::manager::{Platform, BINDING};
#[cfg(not(target_os = "macos"))]
use ferro_global_hotkey_core::owned::exhume;
use ferro_global_hotkey_core::owned::Owned;
#[cfg(not(windows))]
use ferro_global_hotkey_core::{error::panicked, panic_of};
use ferro_magnus_dylib::magnus::{
    self, prelude::*, typed_data::Obj, Error, RClass, RObject, Ruby, TryConvert, Value,
};
use global_hotkey::{Error as CrateError, GlobalHotKeyManager};

#[cfg(target_os = "macos")]
use crate::carbon;
use crate::error::raised;
use crate::values::{check, gem};
#[cfg(not(any(windows, target_os = "macos")))]
use crate::wait_thread;

/// A manager call on Linux or macOS releases the GVL
/// (`wait_thread.rs` and `carbon.rs`), so a second Ruby thread can call the same
/// manager while the first waits, and a frozen manager is shared between
/// Ractors (below). So the manager is shared between threads, which Rust
/// allows only for a `Sync` type. Linux's is: global-hotkey's holds a
/// crossbeam `Sender` (`x11/mod.rs:26-28`), and a thread of the gem's
/// holds it in an `Arc`, which needs the same. macOS's is `Sync` too, by
/// the crate's own `unsafe impl Sync` (`macos/mod.rs:48`). Compiling fails
/// if either stops being so. Windows' holds an `HWND`, a raw pointer, and is
/// not, and its calls keep the GVL, since each waits for nothing.
#[cfg(not(windows))]
const _: () = {
    const fn shared<T: Sync>() {}
    shared::<NativeManager>();
};

/// The Ruby `Ferro::GlobalHotkey::Native::Manager`, which
/// `Ferro::GlobalHotkey::GlobalHotKeyManager` holds: global-hotkey's
/// manager, owned by a Ruby object.
///
/// Dropping it unregisters every macOS hotkey and removes the Carbon
/// handler, destroys the Windows window, or ends the Linux thread
/// (`macos/mod.rs:312-330`, `windows/mod.rs:29-33`, `x11/mod.rs:95-99`).
/// On macOS that runs at the next native call on any thread, never in the
/// garbage collector, and on Windows on the thread that made it, deferred
/// when the collector frees it elsewhere (`owned.rs`). Every drop runs
/// under `catch_unwind`, since a panic in a sweep would abort the process.
///
/// Where the crate's manager is `Send` and `Sync` (macOS and Linux), a
/// frozen one is shareable between Ractors, as the translation table's row
/// for a `Send` value without `Clone` has it. Where it is neither
/// (Windows), Ruby is not told it may be shared, so it crosses to no
/// Ractor (`docs/contributors/design/translation.md`, "Sending to another
/// Ractor").
#[cfg_attr(
    not(windows),
    magnus::wrap(
        class = "Ferro::GlobalHotkey::Native::Manager",
        free_immediately,
        size,
        frozen_shareable
    )
)]
#[cfg_attr(
    windows,
    magnus::wrap(class = "Ferro::GlobalHotkey::Native::Manager", free_immediately, size)
)]
pub struct NativeManager {
    inner: Owned<Platform>,
}

/// Where a `GlobalHotKeyManager` keeps the manager it holds
/// (`lib/ferro/global_hotkey/global_hot_key_manager.rb`).
const HELD: &str = "@manager";

/// The failure of a call on a manager that has dropped its crate's.
fn dropped() -> Failure {
    Failure::new("Error", "the manager was dropped")
}

/// `Ferro::GlobalHotkey::GlobalHotKeyManager`.
fn manager_class(ruby: &Ruby) -> Result<RClass, Error> {
    gem(ruby)?.const_get("GlobalHotKeyManager")
}

impl NativeManager {
    /// The manager that `manager`, a Ruby `GlobalHotKeyManager`, holds.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class.
    pub fn held_by(manager: Value) -> Result<Obj<Self>, Error> {
        let ruby = Ruby::get_with(manager);
        check(&ruby, manager, manager_class(&ruby)?)?;
        RObject::try_convert(manager)?.ivar_get(HELD)
    }

    /// A Ruby `GlobalHotKeyManager` that holds this manager.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object.
    pub fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let manager = RObject::try_convert(manager_class(ruby)?.obj_alloc()?)?;
        manager.ivar_set(HELD, ruby.obj_wrap(self))?;
        Ok(manager.as_value())
    }

    /// `GlobalHotKeyManager::new` (`src/lib.rs:141-144`), under
    /// `catch_unwind`. On Linux it starts a thread and on Windows it makes
    /// a window, and it waits for nothing.
    ///
    /// # Errors
    ///
    /// The crate's error, or the base `Error` for a panic.
    #[cfg(not(target_os = "macos"))]
    pub fn new(ruby: &Ruby) -> Result<Self, Error> {
        exhume();
        Self::make().map_err(|failure| raised(ruby, failure))
    }

    /// `GlobalHotKeyManager::new` (`src/lib.rs:141-144`), under
    /// `catch_unwind`. It installs Carbon's event handler, so it takes
    /// Carbon's lock, as [`NativeManager::with`] does.
    ///
    /// # Errors
    ///
    /// The crate's error, the base `Error` for a panic, or the exception an
    /// interrupt raised.
    #[cfg(target_os = "macos")]
    pub fn new(ruby: &Ruby) -> Result<Self, Error> {
        carbon::run(ruby, Self::make)?
            .unwrap_or_else(|payload| Err(panicked(&panic_of(&payload))))
            .map_err(|failure| raised(ruby, failure))
    }

    /// global-hotkey's manager, made under `catch_unwind`.
    fn make() -> Result<Self, Failure> {
        guarded(|| {
            GlobalHotKeyManager::new()
                .map(|manager| Self {
                    inner: Owned::new(Platform::new(manager), BINDING),
                })
                .map_err(Failure::from)
        })
    }

    /// Runs `operation` on global-hotkey's manager, under `catch_unwind`,
    /// on a thread of the gem's, with the GVL released while the calling
    /// thread waits for it, a wait Ruby's interrupts end (`wait_thread.rs`).
    /// The crate's call waits for its X11 thread's answer, which a forked
    /// child never gets and a stopped X server does not give
    /// (`x11/mod.rs:42-92`). `operation` must touch no Ruby object.
    ///
    /// # Errors
    ///
    /// `operation`'s error, the base `Error` for its panic, or the exception
    /// an interrupt raised, and then the thread goes on with the call.
    #[cfg(not(any(windows, target_os = "macos")))]
    pub fn with<T: Send + 'static>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, CrateError> + Send + 'static,
    ) -> Result<T, Error> {
        exhume();
        let Some(manager) = self.inner.get().and_then(Platform::share) else {
            return Err(raised(ruby, dropped()));
        };
        wait_thread::run(ruby, move || {
            guarded(|| operation(&manager).map_err(Failure::from))
        })?
        .unwrap_or_else(|payload| Err(panicked(&panic_of(&payload))))
        .map_err(|failure| raised(ruby, failure))
    }

    /// Runs `operation` on global-hotkey's manager, under `catch_unwind`,
    /// each call Carbon's on the calling thread, under Carbon's lock. The
    /// wait for the lock runs with the GVL released and Ruby's interrupts
    /// end it, and the call runs with it released too (`carbon.rs`), so
    /// `operation` must touch no Ruby object.
    ///
    /// # Errors
    ///
    /// `operation`'s error, the base `Error` for its panic, or the exception
    /// an interrupt raised around the wait or the call.
    #[cfg(target_os = "macos")]
    pub fn with<T: Send + 'static>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, CrateError> + Send + 'static,
    ) -> Result<T, Error> {
        carbon::run(ruby, || self.run(operation))?
            .unwrap_or_else(|payload| Err(panicked(&panic_of(&payload))))
            .map_err(|failure| raised(ruby, failure))
    }

    /// Runs `operation` on global-hotkey's manager, under `catch_unwind`.
    /// It is a system call that waits for nothing, with the GVL held, so no
    /// interrupt can raise around it. `operation` must touch no Ruby object,
    /// as on the other systems.
    ///
    /// # Errors
    ///
    /// `operation`'s error, or the base `Error` for its panic.
    #[cfg(windows)]
    pub fn with<T: Send + 'static>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, CrateError> + Send + 'static,
    ) -> Result<T, Error> {
        exhume();
        self.run(operation).map_err(|failure| raised(ruby, failure))
    }

    /// `operation`'s result on the calling thread, under `catch_unwind`.
    #[cfg(any(windows, target_os = "macos"))]
    fn run<T>(
        &self,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, CrateError>,
    ) -> Result<T, Failure> {
        let manager = self
            .inner
            .get()
            .and_then(Platform::get)
            .ok_or_else(dropped)?;
        guarded(|| operation(manager).map_err(Failure::from))
    }
}
