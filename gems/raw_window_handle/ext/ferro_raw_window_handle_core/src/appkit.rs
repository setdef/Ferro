// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! `AppKit` windows by number, both ways: the window a `windowNumber` names,
//! with its content view, and the number of the window a view is the content
//! view of (`gems/raw_window_handle/docs/contributors/design.md`, "`AppKit`
//! windows by number").

use std::ptr::NonNull;
use std::sync::atomic::{AtomicPtr, Ordering};

use objc2::rc::{autoreleasepool, Retained};
use objc2::runtime::AnyObject;
use objc2::{msg_send, MainThreadMarker};
use raw_window_handle::{AppKitWindowHandle, RawWindowHandle, WindowHandle};

use crate::Refusal;

#[link(name = "AppKit", kind = "framework")]
extern "C" {
    /// `AppKit`'s global application object: null until
    /// `+[NSApplication sharedApplication]` first runs, which any thread may
    /// call at any time. It is `mut` because `AppKit` writes it after Rust
    /// code runs, and an immutable extern static mutated then is undefined
    /// behavior (the Rust Reference, `items.extern.static.read-only`).
    static mut NSApp: *mut AnyObject;
}

/// Whether this is the main thread.
#[must_use]
pub fn is_main_thread() -> bool {
    MainThreadMarker::new().is_some()
}

/// The application, if one exists, read without creating one, as
/// `sharedApplication` would.
fn application() -> Option<NonNull<AnyObject>> {
    // SAFETY: `&raw const` takes the static's address without reading or
    // referencing it (the Reference, `items.extern.static.safety` makes the
    // access unsafe because C owns the bit pattern). The global is a pointer,
    // the size and alignment of `AtomicPtr` (std documents `AtomicPtr<T>` as
    // having the same in-memory representation as `*mut T`), and the read is
    // an atomic acquire load. `AppKit`'s store is a plain aligned pointer
    // store, which no 64-bit Apple CPU tears, so a load racing the creation of
    // the application sees null or the application, never a mix.
    #[allow(unsafe_code)]
    let app =
        unsafe { (*(&raw const NSApp).cast::<AtomicPtr<AnyObject>>()).load(Ordering::Acquire) };
    NonNull::new(app)
}

/// Whether an `NSApplication` exists and runs its event loop, read without
/// creating one.
#[must_use]
pub fn app_running() -> bool {
    let Some(app) = application() else {
        return false;
    };
    // SAFETY: a non-null `NSApp` is the application, which lives for the rest
    // of the process. `isRunning` takes no arguments, returns a BOOL, and
    // reads a flag, which a program may ask from any thread, as rfd does (rfd
    // 0.18.0 `src/backend/macos/utils.rs:26`).
    #[allow(unsafe_code)]
    let running: bool = unsafe { msg_send![app.as_ref(), isRunning] };
    running
}

fn no_window(window_number: isize) -> Refusal {
    Refusal::Argument(format!(
        "no window of this app has window number {window_number}"
    ))
}

fn no_content_view(window_number: isize) -> Refusal {
    Refusal::Argument(format!("window number {window_number} has no content view"))
}

/// A window `AppKit` found by its number, and its content view, both
/// retained, so that the view lives for as long as this value.
#[derive(Debug)]
pub struct Found {
    _window: Retained<AnyObject>,
    view: Retained<AnyObject>,
}

impl Found {
    /// raw-window-handle's handle for the window: its content view, as tao
    /// makes it (tao 0.38.0
    /// `src/platform_impl/macos/window_delegate.rs:1375-1383`).
    pub fn raw(&self) -> RawWindowHandle {
        RawWindowHandle::AppKit(AppKitWindowHandle::new(NonNull::from(&*self.view).cast()))
    }
}

/// The content view of `window`, if it has one.
fn content_view(window: &AnyObject, _main: MainThreadMarker) -> Option<Retained<AnyObject>> {
    // SAFETY: each caller's `window` is an `NSWindow` that `AppKit` answered
    // and that it retains, and the marker says that this is the main thread,
    // which alone may use one (objc2-app-kit marks `NSWindow`
    // `MainThreadOnly`). `contentView` takes no arguments and returns an
    // `NSView` or `nil`, which `msg_send!` retains.
    #[allow(unsafe_code)]
    unsafe {
        msg_send![window, contentView]
    }
}

/// The window of this app numbered `window_number`, looked up by
/// `-[NSApplication windowWithWindowNumber:]`, which answers `nil` for a
/// number that names none of the app's windows. With no application, no
/// number names a window, and none is created.
pub fn look_up(window_number: isize) -> Result<Found, Refusal> {
    let main = MainThreadMarker::new().ok_or(Refusal::OffMain)?;
    let app = application().ok_or_else(|| no_window(window_number))?;
    autoreleasepool(|_| {
        // SAFETY: `app` is the application (`application`), and this is the
        // main thread, which alone may use it. `windowWithWindowNumber:`
        // takes an `NSInteger` (`isize`) and returns an `NSWindow` or `nil`,
        // which `msg_send!` retains.
        #[allow(unsafe_code)]
        let window: Option<Retained<AnyObject>> =
            unsafe { msg_send![app.as_ref(), windowWithWindowNumber: window_number] };
        let window = window.ok_or_else(|| no_window(window_number))?;
        let view = content_view(&window, main).ok_or_else(|| no_content_view(window_number))?;
        Ok(Found {
            _window: window,
            view,
        })
    })
}

/// The number of the window whose content view is `view`, the one `handle`
/// holds. A view that is no window's content view has no number that
/// [`look_up`] would answer it for, so it is refused.
pub fn window_number(handle: WindowHandle<'_>, view: AppKitWindowHandle) -> Result<isize, Refusal> {
    debug_assert_eq!(handle.as_raw(), RawWindowHandle::AppKit(view));
    let main = MainThreadMarker::new().ok_or(Refusal::OffMain)?;
    autoreleasepool(|_| {
        // SAFETY: `view` is the pointer of `handle`, and the pointer of a
        // `WindowHandle` is a live `NSView` for as long as it is borrowed
        // (raw-window-handle 0.6.2 `src/borrowed.rs:202-210`,
        // `src/appkit.rs:89-90`). This is the main thread. `window` takes no
        // arguments and returns an `NSWindow` or `nil`, which `msg_send!`
        // retains.
        #[allow(unsafe_code)]
        let window: Option<Retained<AnyObject>> =
            unsafe { msg_send![view.ns_view.cast::<AnyObject>().as_ref(), window] };
        let window = window
            .filter(|window| {
                content_view(window, main)
                    .is_some_and(|content| NonNull::from(&*content).cast() == view.ns_view)
            })
            .ok_or_else(|| {
                Refusal::Argument("the NSView is not the content view of a window".to_owned())
            })?;
        // SAFETY: `window` is a live `NSWindow`, retained, on the main
        // thread. `windowNumber` takes no arguments and returns an
        // `NSInteger`.
        #[allow(unsafe_code)]
        let number: isize = unsafe { msg_send![&*window, windowNumber] };
        Ok(number)
    })
}

/// Runs `work` on the main thread: here if this is it, else through a
/// running app's main queue, which waits for its run loop. With no running
/// app, nothing reaches the main thread, and `work` does not run.
///
/// The check and the hop race: an app that stops running between
/// `app_running` and the hop leaves this thread waiting for a main queue
/// nobody drains. `AppKit` offers no atomic "run on main if running".
pub fn on_main<R: Send>(work: impl FnOnce() -> R + Send) -> Result<R, Refusal> {
    if is_main_thread() {
        Ok(work())
    } else if app_running() {
        Ok(dispatch2::run_on_main(|_| work()))
    } else {
        Err(Refusal::OffMain)
    }
}
