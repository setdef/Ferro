// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! `GlobalHotKeyManager` (global-hotkey 0.10.0 `src/lib.rs:135-163`),
//! wrapped for the Ruby class of the same name
//! (`doc/contributors/design/gems/global_hotkey.md`, "The manager").

use global_hotkey::GlobalHotKeyManager;
use magnus::{Error, RArray, Ruby};

use crate::error::{classify, panicked, settle, Failure};
use crate::hotkey::{hotkey, Parts};
use crate::owned::{exhume, Binding, Owned};
use crate::{capture, carbon, gvl, panic_of};

/// Where this platform's manager drops: at the next native call on any
/// thread for Carbon, whose handler belongs to the process and whose drop
/// waits for Carbon's lock, which a sweep must not; on the thread that made
/// it for Windows, whose window ends with its thread. Linux's drop only
/// sends its X11 thread a message, which any thread may, at once
/// (`x11/mod.rs:95-99`).
const BINDING: Binding = if cfg!(target_os = "macos") {
    Binding::Deferred
} else if cfg!(windows) {
    Binding::Thread
} else {
    Binding::Free
};

/// global-hotkey's manager, `Send` for the graveyard of `owned.rs` and a magnus
/// object, in an `Option` so the `Drop` below can run its drop under a lock.
pub struct Platform(Option<GlobalHotKeyManager>);

// SAFETY: magnus requires every wrapped type to be `Send`, and Windows'
// manager holds an `HWND` (global-hotkey `windows/mod.rs:22-24`), a raw
// pointer, so it is not. What another thread can do with it is limited to
// two things. It can call `register`, `unregister`, and their `_all`
// forms, which pass the handle to Win32: Microsoft's `RegisterHotKey`
// documentation says it "cannot associate a hot key with a window created
// by another thread", so the call fails and global-hotkey returns
// `Error::OsError` (error 1408, "Invalid window; it belongs to other
// thread"); `UnregisterHotKey` from another thread fails too, as
// `Error::FailedToUnRegister`, and the hotkey stays registered
// (`test/desktop/test_windows_manager.rb` makes both calls on Windows).
// Neither touches the window. And it can drop it: `Owned` never
// runs the destructor, `DestroyWindow`, off the window's thread, since
// that call cannot destroy another thread's window (Microsoft's
// `DestroyWindow` documentation) and would leave the window and its
// hotkeys registered; it defers the drop to the owner, and the same test
// file shows a manager the collector freed on another thread keeping its
// hotkey until the owner's next native call. The window
// procedure runs only on the owner, from its message loop. Removing this
// impl fails to compile on Windows. Clippy's `non_send_fields_in_send_ty`
// names the same `HWND` field; the exception is in clippy_exceptions.rb.
#[cfg(windows)]
#[allow(unsafe_code)]
#[allow(clippy::non_send_fields_in_send_ty)]
unsafe impl Send for Platform {}

impl Platform {
    const fn new(manager: GlobalHotKeyManager) -> Self {
        Self(Some(manager))
    }

    const fn get(&self) -> Option<&GlobalHotKeyManager> {
        self.0.as_ref()
    }
}

/// Dropping a manager reaches Carbon on macOS, so it takes Carbon's lock
/// (`carbon.rs`).
#[cfg(target_os = "macos")]
impl Drop for Platform {
    fn drop(&mut self) {
        carbon::serialized(|| drop(self.0.take()));
    }
}

/// Whether a manager's calls run with the GVL released
/// (`doc/contributors/design/gems/global_hotkey.md`, "Manager calls on
/// Linux" and "Carbon's lock"). On Linux `register`, `unregister`, and
/// their `_all` forms send their work to global-hotkey's X11 thread and
/// wait for its answer (`x11/mod.rs:42-92`), which comes after the
/// thread's next look at its queue, every 50 ms (`:296`, `:326`), and the
/// X server's replies. On macOS each is a call to Carbon on the calling
/// thread, one at a time in the process under `carbon.rs`'s lock, and a
/// second Ractor may wait for it. On Windows each is a system call on the
/// calling thread that waits for nothing, and the GVL keeps two Ruby
/// threads from making one at once: Windows' manager, which holds an
/// `HWND`, is not `Sync`.
const RELEASES_GVL: bool = !cfg!(windows);

/// With the GVL released, a second Ruby thread can call the same manager
/// while the first waits, and a frozen manager is shared between Ractors
/// (below), so the manager is shared between threads, which Rust allows
/// only for a `Sync` type. Linux's is: global-hotkey's holds a crossbeam
/// `Sender` (`x11/mod.rs:26-28`). macOS's is too, by the crate's own
/// `unsafe impl Sync` (`macos/mod.rs:42`). Compiling fails if either stops
/// being so. Windows' holds an `HWND`, a raw pointer, and is not.
#[cfg(not(windows))]
const _: () = {
    const fn shared<T: Sync>() {}
    shared::<Manager>();
};

/// global-hotkey's manager, owned by a Ruby object.
///
/// Dropping it unregisters every macOS hotkey and removes the Carbon
/// handler, destroys the Windows window, or ends the Linux thread
/// (`macos/mod.rs:297-308`, `windows/mod.rs:26-30`, `x11/mod.rs:95-99`).
/// On macOS that runs at the next native call on any thread, never in the
/// garbage collector, and on Windows on the thread that made it, deferred
/// when the collector frees it elsewhere (`owned.rs`). Every drop runs
/// under `catch_unwind`, since a panic in a sweep would abort the process.
///
/// Where the crate's manager is `Send` and `Sync` (macOS and Linux), a
/// frozen one is shareable between Ractors, as the translation table's row
/// for a `Send` value without `Clone` has it. Where it is neither
/// (Windows), Ruby is not told it may be shared, so it crosses to no
/// Ractor (`doc/contributors/design/gems/global_hotkey.md`, "Ractors").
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
    /// with the GVL released where the call waits (`RELEASES_GVL`), and on
    /// macOS under Carbon's lock. Returns the exception an interrupt
    /// raised around a released call.
    fn with<T>(
        &self,
        ruby: &Ruby,
        operation: impl FnOnce(&GlobalHotKeyManager) -> Result<T, Failure>,
    ) -> Result<Result<T, Failure>, Error> {
        let work = || {
            // Before the lock: a manager it drops takes the lock itself.
            exhume();
            carbon::serialized(|| {
                let manager = self
                    .inner
                    .get()
                    .and_then(Platform::get)
                    .ok_or_else(|| Failure::new("Error", "the manager was dropped"))?;
                capture(|| operation(manager)).unwrap_or_else(|panic| Err(panicked(&panic)))
            })
        };
        if RELEASES_GVL {
            Ok(gvl::call(ruby, work)?.unwrap_or_else(|payload| Err(panicked(&panic_of(&payload)))))
        } else {
            Ok(work())
        }
    }
}

/// `GlobalHotKeyManager::new` (`src/lib.rs:140-144`). On macOS it installs
/// Carbon's event handler, so it takes Carbon's lock, with the GVL
/// released while it waits.
pub fn manager_new(ruby: &Ruby) -> Result<RArray, Error> {
    let install = || {
        exhume();
        carbon::serialized(|| {
            capture(|| {
                GlobalHotKeyManager::new()
                    .map(|manager| Manager {
                        inner: Owned::new(Platform::new(manager), BINDING),
                    })
                    .map_err(|error| classify(&error))
            })
            .unwrap_or_else(|panic| Err(panicked(&panic)))
        })
    };
    let made = if cfg!(target_os = "macos") {
        gvl::call(ruby, install)?.unwrap_or_else(|payload| Err(panicked(&panic_of(&payload))))
    } else {
        install()
    };
    Ok(settle(ruby, made))
}

/// `GlobalHotKeyManager::register` (`src/lib.rs:146-148`).
pub fn manager_register(ruby: &Ruby, manager: &Manager, parts: Parts) -> Result<RArray, Error> {
    let done = manager.with(ruby, move |inner| {
        inner.register(hotkey(parts)?).map_err(|e| classify(&e))
    })?;
    Ok(settle(ruby, done))
}

/// `GlobalHotKeyManager::unregister` (`src/lib.rs:150-152`).
pub fn manager_unregister(ruby: &Ruby, manager: &Manager, parts: Parts) -> Result<RArray, Error> {
    let done = manager.with(ruby, move |inner| {
        inner.unregister(hotkey(parts)?).map_err(|e| classify(&e))
    })?;
    Ok(settle(ruby, done))
}

/// The Rust slice `register_all` and `unregister_all` take.
fn hotkeys(list: Vec<Parts>) -> Result<Vec<global_hotkey::hotkey::HotKey>, Failure> {
    list.into_iter().map(hotkey).collect()
}

/// `GlobalHotKeyManager::register_all` (`src/lib.rs:154-157`).
pub fn manager_register_all(
    ruby: &Ruby,
    manager: &Manager,
    list: Vec<Parts>,
) -> Result<RArray, Error> {
    let done = manager.with(ruby, move |inner| {
        inner
            .register_all(&hotkeys(list)?)
            .map_err(|e| classify(&e))
    })?;
    Ok(settle(ruby, done))
}

/// `GlobalHotKeyManager::unregister_all` (`src/lib.rs:159-162`).
pub fn manager_unregister_all(
    ruby: &Ruby,
    manager: &Manager,
    list: Vec<Parts>,
) -> Result<RArray, Error> {
    let done = manager.with(ruby, move |inner| {
        inner
            .unregister_all(&hotkeys(list)?)
            .map_err(|e| classify(&e))
    })?;
    Ok(settle(ruby, done))
}
