// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! `GlobalHotKeyManager` (global-hotkey 0.11.0 `src/lib.rs:135-163`),
//! wrapped for the Ruby class of the same name
//! (`gems/global_hotkey/docs/contributors/design.md`, "Dropping a manager").

use global_hotkey::GlobalHotKeyManager;
#[cfg(not(windows))]
use magnus::Error;
use magnus::{IntoValue, RArray, Ruby};

use ferro_global_hotkey_core::error::{classify, panicked, Failure};
use ferro_global_hotkey_core::manager::{Platform, BINDING};
#[cfg(not(target_os = "macos"))]
use ferro_global_hotkey_core::owned::exhume;
use ferro_global_hotkey_core::owned::Owned;

use crate::capture;
#[cfg(target_os = "macos")]
use crate::carbon;
use crate::error::settle;
use crate::hotkey::{hotkey, Parts};
#[cfg(not(windows))]
use crate::panic_of;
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
    shared::<Manager>();
};

/// global-hotkey's manager, owned by a Ruby object.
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
pub struct Manager {
    inner: Owned<Platform>,
}

impl Manager {
    /// Runs `operation` on global-hotkey's manager, under `catch_unwind`,
    /// on a thread of the gem's, with the GVL released while the calling
    /// thread waits for it, a wait Ruby's interrupts end (`wait_thread.rs`).
    /// The crate's call waits for its X11 thread's answer, which a forked
    /// child never gets and a stopped X server does not give
    /// (`x11/mod.rs:42-92`). Returns the exception an interrupt raised, and
    /// the thread goes on with the call.
    #[cfg(not(any(windows, target_os = "macos")))]
    fn with<T: Send + 'static>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, Failure> + Send + 'static,
    ) -> Result<Result<T, Failure>, Error> {
        exhume();
        let Some(manager) = self.inner.get().and_then(Platform::share) else {
            return Ok(Err(Failure::new("Error", "the manager was dropped")));
        };
        let done = wait_thread::run(ruby, move || {
            capture(|| operation(&manager)).unwrap_or_else(|panic| Err(panicked(&panic)))
        })?;
        Ok(done.unwrap_or_else(|payload| Err(panicked(&panic_of(&payload)))))
    }

    /// Runs `operation` on global-hotkey's manager, under `catch_unwind`,
    /// each call Carbon's on the calling thread, under Carbon's lock. The
    /// wait for the lock runs with the GVL released and Ruby's interrupts
    /// end it, and the call runs with it released too (`carbon.rs`).
    /// Returns the exception an interrupt raised around either.
    #[cfg(target_os = "macos")]
    fn with<T>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, Failure>,
    ) -> Result<Result<T, Failure>, Error> {
        let done = carbon::run(ruby, || {
            let manager = self
                .inner
                .get()
                .and_then(Platform::get)
                .ok_or_else(|| Failure::new("Error", "the manager was dropped"))?;
            capture(|| operation(manager)).unwrap_or_else(|panic| Err(panicked(&panic)))
        })?;
        Ok(done.unwrap_or_else(|payload| Err(panicked(&panic_of(&payload)))))
    }

    /// Runs `operation` on global-hotkey's manager, under `catch_unwind`.
    /// On Windows it is a system call that waits for nothing, with the GVL
    /// held, so no interrupt can raise around it.
    #[cfg(windows)]
    fn with<T>(
        &self,
        _ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, Failure>,
    ) -> Done<T> {
        exhume();
        let manager = self
            .inner
            .get()
            .and_then(Platform::get)
            .ok_or_else(|| Failure::new("Error", "the manager was dropped"))?;
        capture(|| operation(manager)).unwrap_or_else(|panic| Err(panicked(&panic)))
    }
}

/// What a manager call gives back: its result, or on Linux and macOS the
/// exception an interrupt raised around it. A Windows call keeps the GVL,
/// so nothing interrupts it and it has no exception to carry.
#[cfg(not(windows))]
type Done<T> = Result<Result<T, Failure>, Error>;
#[cfg(windows)]
type Done<T> = Result<T, Failure>;

/// What a manager function answers Ruby with: the same, as an `RArray`.
#[cfg(not(windows))]
type Answer = Result<RArray, Error>;
#[cfg(windows)]
type Answer = RArray;

/// The answer for a finished call: `[:ok, value]` or `[:error, ...]`.
#[cfg(not(windows))]
fn answer<T: IntoValue>(ruby: &Ruby, done: Done<T>) -> Answer {
    Ok(settle(ruby, done?))
}

/// The answer for a finished call: `[:ok, value]` or `[:error, ...]`.
#[cfg(windows)]
fn answer<T: IntoValue>(ruby: &Ruby, done: Done<T>) -> Answer {
    settle(ruby, done)
}

/// global-hotkey's manager, made under `catch_unwind`.
fn make() -> Result<Manager, Failure> {
    capture(|| {
        GlobalHotKeyManager::new()
            .map(|manager| Manager {
                inner: Owned::new(Platform::new(manager), BINDING),
            })
            .map_err(|error| classify(&error))
    })
    .unwrap_or_else(|panic| Err(panicked(&panic)))
}

/// `GlobalHotKeyManager::new` (`src/lib.rs:141-144`). On macOS it installs
/// Carbon's event handler, so it takes Carbon's lock, as `Manager::with`
/// does.
#[cfg(target_os = "macos")]
pub fn manager_new(ruby: &Ruby) -> Result<RArray, Error> {
    let made =
        carbon::run(ruby, make)?.unwrap_or_else(|payload| Err(panicked(&panic_of(&payload))));
    Ok(settle(ruby, made))
}

/// `GlobalHotKeyManager::new` (`src/lib.rs:141-144`). It starts a thread or
/// makes a window, and waits for nothing.
#[cfg(not(target_os = "macos"))]
pub fn manager_new(ruby: &Ruby) -> RArray {
    exhume();
    settle(ruby, make())
}

/// `GlobalHotKeyManager::register` (`src/lib.rs:146-148`).
pub fn manager_register(ruby: &Ruby, manager: &Manager, parts: Parts) -> Answer {
    answer(
        ruby,
        manager.with(ruby, move |inner| {
            inner.register(hotkey(parts)?).map_err(|e| classify(&e))
        }),
    )
}

/// `GlobalHotKeyManager::unregister` (`src/lib.rs:150-152`).
pub fn manager_unregister(ruby: &Ruby, manager: &Manager, parts: Parts) -> Answer {
    answer(
        ruby,
        manager.with(ruby, move |inner| {
            inner.unregister(hotkey(parts)?).map_err(|e| classify(&e))
        }),
    )
}

/// The Rust slice `register_all` and `unregister_all` take.
fn hotkeys(list: Vec<Parts>) -> Result<Vec<global_hotkey::hotkey::HotKey>, Failure> {
    list.into_iter().map(hotkey).collect()
}

/// `GlobalHotKeyManager::register_all` (`src/lib.rs:154-157`).
pub fn manager_register_all(ruby: &Ruby, manager: &Manager, list: Vec<Parts>) -> Answer {
    answer(
        ruby,
        manager.with(ruby, move |inner| {
            inner
                .register_all(&hotkeys(list)?)
                .map_err(|e| classify(&e))
        }),
    )
}

/// `GlobalHotKeyManager::unregister_all` (`src/lib.rs:159-162`).
pub fn manager_unregister_all(ruby: &Ruby, manager: &Manager, list: Vec<Parts>) -> Answer {
    answer(
        ruby,
        manager.with(ruby, move |inner| {
            inner
                .unregister_all(&hotkeys(list)?)
                .map_err(|e| classify(&e))
        }),
    )
}
