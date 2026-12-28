// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! global-hotkey's manager as the gem holds it (global-hotkey 0.11.0
//! `src/lib.rs:135-163`), and where it may drop
//! (`gems/global_hotkey/docs/contributors/design.md`, "Dropping a
//! manager").

#[cfg(not(any(windows, target_os = "macos")))]
use std::sync::Arc;

use global_hotkey::GlobalHotKeyManager;

#[cfg(target_os = "macos")]
use crate::carbon::serialized;
use crate::owned::Binding;

/// Where this platform's manager drops:
///
/// at the next native call on any thread for Carbon, whose handler belongs
/// to the process and whose drop waits for Carbon's lock, which a sweep
/// must not; on the thread that made it for Windows, whose window ends with
/// its thread. Linux's drop only sends its X11 thread a message, which any
/// thread may, at once (`x11/mod.rs:95-99`).
pub const BINDING: Binding = if cfg!(target_os = "macos") {
    Binding::Deferred
} else if cfg!(windows) {
    Binding::Thread
} else {
    Binding::Free
};

/// What `Platform` holds: global-hotkey's manager, shared on Linux with the
/// thread of the gem's that makes a call, which can outlive the Ruby call
/// that started it (`wait_thread.rs`).
#[cfg(not(any(windows, target_os = "macos")))]
pub type Held = Arc<GlobalHotKeyManager>;
#[cfg(any(windows, target_os = "macos"))]
pub type Held = GlobalHotKeyManager;

/// global-hotkey's manager, `Send` for the graveyard of `owned.rs` and a magnus
/// object, in an `Option` so the `Drop` below can run its drop under a lock.
pub struct Platform(Option<Held>);

// SAFETY: magnus requires every wrapped type to be `Send`, and Windows'
// manager holds an `HWND` (global-hotkey `windows/mod.rs:25-27`), a raw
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
    #[cfg(not(any(windows, target_os = "macos")))]
    #[must_use]
    pub fn new(manager: GlobalHotKeyManager) -> Self {
        Self(Some(Arc::new(manager)))
    }

    #[cfg(any(windows, target_os = "macos"))]
    #[must_use]
    pub const fn new(manager: GlobalHotKeyManager) -> Self {
        Self(Some(manager))
    }

    #[cfg(any(windows, target_os = "macos"))]
    #[must_use]
    pub const fn get(&self) -> Option<&GlobalHotKeyManager> {
        self.0.as_ref()
    }

    /// Another handle to the manager, for a thread that outlives the call.
    #[cfg(not(any(windows, target_os = "macos")))]
    #[must_use]
    pub fn share(&self) -> Option<Held> {
        self.0.clone()
    }
}

/// Dropping a manager reaches Carbon on macOS, so it takes Carbon's lock
/// (`carbon.rs`).
#[cfg(target_os = "macos")]
impl Drop for Platform {
    fn drop(&mut self) {
        serialized(|| drop(self.0.take()));
    }
}
