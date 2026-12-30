// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The process's main thread and its run loop, for a wait for the person on
//! NS (`wait_thread.rs`).
//!
//! mac-notification-sys hears the person's answer through its delegate on
//! the main thread, and learns that a notification is gone through a timer
//! and blocks on that thread's run loop (mac-notification-sys 0.6.16
//! `objc/notify.m:71-161`, `:346-354`). A wait that the gem moves off the
//! main thread finishes only while that loop runs, and a caller on the main
//! thread is the one thread that can run it, so that caller runs it, a slice
//! at a time, as the crate's own wait on the main thread does
//! (`objc/notify.m:273-277`). Ruby's unblocking function does not stop the
//! loop with `CFRunLoopStop`, which stops whichever run is innermost, so it
//! could end a run the crate makes from inside a slice
//! (`resolveAutoDismiss`, `objc/notify.m:57-67`) instead of the gem's; the
//! caller looks at Ruby's flag between slices instead.
//!
//! `CoreFoundation` and `libSystem` are linked into every macOS process
//! that uses `AppKit`, which mac-notification-sys links; the gem declares
//! the three items it calls instead of taking a crate for them.

use std::ffi::{c_int, c_void};

/// The longest the main thread runs its run loop between looks at
/// Ruby's flag and the gem's thread: the crate's own slice
/// (`objc/notify.m:275`).
const SLICE_SECONDS: f64 = 0.1;

/// `kCFRunLoopRunFinished`, what `CFRunLoopRunInMode` answers when the mode
/// has nothing to run (`CoreFoundation`'s `CFRunLoop.h`).
const RUN_FINISHED: i32 = 1;

#[link(name = "CoreFoundation", kind = "framework")]
extern "C" {
    /// `kCFRunLoopDefaultMode`, a `CFStringRef`, the mode
    /// `-[NSRunLoop runUntilDate:]` runs, as `NSDefaultRunLoopMode` is.
    #[link_name = "kCFRunLoopDefaultMode"]
    static DEFAULT_MODE: *const c_void;

    /// `SInt32 CFRunLoopRunInMode(CFStringRef, CFTimeInterval, Boolean)`.
    #[link_name = "CFRunLoopRunInMode"]
    fn run_in_mode(mode: *const c_void, seconds: f64, return_after_source_handled: u8) -> i32;
}

extern "C" {
    /// `int pthread_main_np(void)`, from `<pthread.h>`.
    #[link_name = "pthread_main_np"]
    fn main_np() -> c_int;
}

/// Whether the calling native thread is the process's main thread, the
/// one whose run loop is the main run loop.
///
/// The test is `CoreFoundation`'s own: `pthread_main_np` answers 1 on the
/// process's initial thread (its manual page), `CFRunLoopGetMain` is the
/// loop of `pthread_main_thread_np()`, and `CFRunLoopGetCurrent` that of
/// `pthread_self()` (Apple's CF-1153.18 `CFRunLoop.c:1482-1494`), so on
/// that thread the current run loop is the main one. Ruby's main thread
/// runs on that native thread in the `ruby` executable, but a Ruby thread
/// can move between native threads between two releases of the GVL, under
/// the M:N scheduler, so the caller asks inside each release.
#[must_use]
pub fn is_main_thread() -> bool {
    // SAFETY: `pthread_main_np` takes nothing and only reads the calling
    // thread's identity; it is declared in macOS's `<pthread.h>` with this
    // signature, and libSystem, which defines it, is linked into every
    // process. It answers -1 only before the thread library is initialized
    // (its manual page), which is over before any Ruby extension loads.
    // `the_main_thread_is_not_any_other` in this module's tests fails if
    // the call answers wrongly.
    #[allow(unsafe_code)]
    let answer = unsafe { main_np() };
    answer == 1
}

/// Runs the calling thread's run loop, in its default mode, for one slice
/// at most.
///
/// Answers `false` when the mode had nothing to run, so it
/// returned at once and the caller should wait some other way before
/// asking again.
///
/// The caller is on the main thread ([`is_main_thread`]), where the
/// default mode is never empty, since it carries the main dispatch queue
/// (CF-1153.18 `CFRunLoop.c:831-838`), unless a run loop is already running
/// on the thread in a way that keeps that queue off it.
#[must_use]
pub fn run_slice() -> bool {
    // SAFETY: `DEFAULT_MODE` is CoreFoundation's exported constant string,
    // which is set before any code in the process runs and never changes,
    // and `CFRunLoopRunInMode` takes it, a time in seconds, and a Boolean,
    // with this signature (CoreFoundation's `CFRunLoop.h`). It runs the
    // calling thread's own run loop (CF-1153.18 `CFRunLoop.c:2684-2687`),
    // which only that thread may run, and returns once the slice is over or
    // the loop stops. It runs with the GVL released, as the crate's own
    // wait runs the same loop on the main thread under the gem's
    // `without_gvl` (`objc/notify.m:273-277`); what the loop calls out to is
    // the crate's delegate, timer, and blocks and whatever else the process put on
    // the main run loop, none of which the gem gives a Ruby object. A
    // nested run, from a callout that runs the loop again, is allowed, as
    // `resolveAutoDismiss` does from the crate's blocks (`objc/notify.m:57-67`).
    // `test/desktop/test_macos.rb`'s waits on the main thread hang, and fail,
    // if this call does not run the loop.
    #[allow(unsafe_code)]
    let result = unsafe { run_in_mode(DEFAULT_MODE, SLICE_SECONDS, 0) };
    result != RUN_FINISHED
}

#[cfg(test)]
mod tests {
    use super::is_main_thread;

    /// A thread the test starts is never the process's main thread. Which
    /// thread the test harness runs a test on is its own business, so only
    /// this side is tested here; `test/desktop/test_macos.rb` shows the
    /// main thread's side, as a wait there that did not run the loop would
    /// never end.
    #[test]
    fn the_main_thread_is_not_any_other() {
        let elsewhere = std::thread::spawn(is_main_thread)
            .join()
            .expect("the thread ran");
        assert!(!elsewhere);
    }
}
