// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Panics inside tao, caught with their messages.

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

/// A panic, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic `operation` raised.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation))
        .map_err(|payload| Panic(panic_message(payload.as_ref())))
}

/// The message a panic carried, worded as Rust's default panic hook words
/// a payload that is not a string.
fn panic_message(payload: &(dyn Any + Send)) -> String {
    payload
        .downcast_ref::<&str>()
        .map(|message| (*message).to_owned())
        .or_else(|| payload.downcast_ref::<String>().cloned())
        .unwrap_or_else(|| "Box<dyn Any>".to_owned())
}

/// What tao panics with on Linux and Windows when `EventLoop::new` runs
/// off the main thread, as the first thing it does (tao 0.38.0
/// `src/platform_impl/linux/event_loop.rs:1250-1257`,
/// `src/platform_impl/windows/event_loop.rs:175-182`).
#[cfg(not(target_os = "macos"))]
const OFF_MAIN_THREAD: &str = "Initializing the event loop outside of the main thread is a \
     significant cross-platform compatibility hazard.";

/// Whether `panic` is tao's refusal of a thread other than the main one.
#[cfg(not(target_os = "macos"))]
#[must_use]
pub fn off_main_thread(panic: &Panic) -> bool {
    panic.0.starts_with(OFF_MAIN_THREAD)
}

/// Never, on macOS, where the gem makes tao's test of the thread itself,
/// before the call.
#[cfg(target_os = "macos")]
#[must_use]
pub const fn off_main_thread(_panic: &Panic) -> bool {
    false
}

#[cfg(test)]
mod tests {
    use super::{capture, Panic};

    #[test]
    fn capture_passes_values_through() {
        assert_eq!(capture(|| 3), Ok(3));
    }

    #[test]
    fn capture_catches_a_panic_with_its_message() {
        assert_eq!(
            capture(|| -> () { panic!("boom {}", 1) }),
            Err(Panic("boom 1".to_owned()))
        );
    }

    #[cfg(not(target_os = "macos"))]
    #[test]
    fn taos_refusal_of_another_thread_is_known_by_its_text() {
        let refusal = std::thread::spawn(|| capture(tao::event_loop::EventLoop::new).err())
            .join()
            .unwrap()
            .expect("tao refuses an event loop off the main thread");
        assert!(super::off_main_thread(&refusal), "{}", refusal.0);
    }
}
