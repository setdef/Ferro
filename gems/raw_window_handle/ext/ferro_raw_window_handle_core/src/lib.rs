// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib

//! The Rust of raw-window-handle's shared library that calls nothing in
//! Ruby: the numbers a Ruby handle holds (`numbers.rs`), and the lookup that
//! turns them into a handle a crate may follow (`held.rs`)
//! (`gems/raw_window_handle/docs/contributors/design.md`, "Numbers, and the
//! lookup").

#[cfg(target_os = "macos")]
mod appkit;
mod held;
mod numbers;

use std::any::Any;
use std::panic::{self, AssertUnwindSafe};

use raw_window_handle::HandleError;

#[cfg(target_os = "macos")]
pub use appkit::{app_running, is_main_thread};
pub use held::{display_handle_debug, window_handle_debug, HeldDisplay, HeldWindow};
pub use numbers::{DisplayNumbers, Number, Source, WindowNumbers, Written};

/// Why a handle can't cross between Ruby and Rust.
#[derive(Clone, Debug, PartialEq, Eq)]
pub enum Refusal {
    /// The handle stands for nothing a crate may use, for the reason given:
    /// `ArgumentError` in Ruby.
    Argument(String),
    /// Nothing reaches the main thread, which alone may look an `AppKit`
    /// window up: `ThreadError` in Ruby, with [`OFF_MAIN`].
    OffMain,
}

/// The message of [`Refusal::OffMain`].
pub const OFF_MAIN: &str = "an AppKitWindowHandle is looked up on the main thread, and no NSApplication runs to reach it from this one";

/// Why an `AppKit` window's number stands for nothing off macOS.
pub const NO_APPKIT: &str = "an AppKitWindowHandle names a view only on macOS";

/// A panic, with its message.
#[derive(Debug, PartialEq, Eq)]
pub struct Panic(pub String);

/// Runs `operation`, catching a panic.
///
/// # Errors
///
/// The panic.
pub fn capture<T>(operation: impl FnOnce() -> T) -> Result<T, Panic> {
    panic::catch_unwind(AssertUnwindSafe(operation)).map_err(|payload| panic_of(payload.as_ref()))
}

/// The panic a caught payload carries, worded as Rust's default panic hook
/// words a payload that is not a string.
#[must_use]
pub fn panic_of(payload: &(dyn Any + Send)) -> Panic {
    Panic(
        payload
            .downcast_ref::<&str>()
            .map(|message| (*message).to_owned())
            .or_else(|| payload.downcast_ref::<String>().cloned())
            .unwrap_or_else(|| "Box<dyn Any>".to_owned()),
    )
}

/// The name of `error`'s variant, which its derived `Debug` prints
/// (raw-window-handle 0.6.2 `src/lib.rs:347-376`).
#[must_use]
pub fn handle_error_name(error: &HandleError) -> String {
    format!("{error:?}")
}

/// The variant of `HandleError` named `name`.
#[must_use]
pub fn handle_error_named(name: &str) -> Option<HandleError> {
    [HandleError::NotSupported, HandleError::Unavailable]
        .into_iter()
        .find(|error| handle_error_name(error) == name)
}

/// What std's deprecated `Error::description` answers for `error`.
#[must_use]
#[allow(deprecated)]
pub fn handle_error_description(error: &HandleError) -> String {
    std::error::Error::description(error).to_owned()
}

/// Whether a job for `window` runs on the main thread: where its window is
/// looked up in `AppKit`.
#[must_use]
pub const fn needs_main_thread(window: Option<WindowNumbers>) -> bool {
    cfg!(target_os = "macos") && matches!(window, Some(WindowNumbers::AppKit { .. }))
}

/// Runs `work` where a job for `window` may run.
///
/// That is the main thread for an `AppKit` window, here if this is it, else
/// through a running app's main queue; and here for any other window. Release
/// Ruby's lock first where [`needs_main_thread`] is true, since the main
/// thread may be waiting for it.
///
/// # Errors
///
/// [`Refusal::OffMain`] where nothing reaches the main thread; `work` then
/// didn't run.
pub fn where_looked_up<R: Send>(
    window: Option<WindowNumbers>,
    work: impl FnOnce() -> R + Send,
) -> Result<R, Refusal> {
    #[cfg(target_os = "macos")]
    if needs_main_thread(window) {
        return appkit::on_main(work);
    }
    let _ = window;
    Ok(work())
}

/// Looks `window` and `display` up and runs `job` with them, where a job for
/// `window` may run ([`where_looked_up`]). What a lookup found stays until
/// `job` returns.
///
/// # Errors
///
/// The panic `job` raised, or, inside the `Ok`, why a handle was refused.
pub fn with_held<T: Send>(
    window: Option<WindowNumbers>,
    display: Option<DisplayNumbers>,
    job: impl FnOnce(Option<&HeldWindow>, Option<&HeldDisplay>) -> T + Send,
) -> Result<Result<T, Refusal>, Panic> {
    where_looked_up(window, || {
        capture(|| {
            let window = window.map(WindowNumbers::look_up).transpose()?;
            let display = display.map(DisplayNumbers::look_up).transpose()?;
            Ok(job(window.as_ref(), display.as_ref()))
        })
    })
    .unwrap_or_else(|refusal| Ok(Err(refusal)))
}

#[cfg(test)]
mod tests {
    use super::{
        capture, handle_error_description, handle_error_name, handle_error_named, with_held,
        HandleError, Panic, Refusal, WindowNumbers,
    };
    use raw_window_handle::HasWindowHandle;

    #[test]
    fn capture_answers_the_value_or_the_panics_message() {
        assert_eq!(capture(|| 7), Ok(7));
        assert_eq!(
            capture::<()>(|| panic!("boom")),
            Err(Panic("boom".to_owned()))
        );
        let built = capture::<()>(|| panic!("bad {}", std::hint::black_box(7)));
        assert_eq!(built, Err(Panic("bad 7".to_owned())));
        assert_eq!(
            capture::<()>(|| std::panic::panic_any(7_u8)),
            Err(Panic("Box<dyn Any>".to_owned()))
        );
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2019 Osspial
    // SPDX-License-Identifier: MIT OR Apache-2.0 OR Zlib
    // SPDX-SnippetComment: HandleError's Display text from raw-window-handle
    //   0.6.2 src/lib.rs:378-388, which Ruby copies
    #[test]
    fn the_handle_errors_have_the_texts_ruby_copies() {
        let texts = ["NotSupported", "Unavailable", "Gone"]
            .map(|name| handle_error_named(name).map(|error| error.to_string()));
        assert_eq!(
            texts,
            [
                Some(
                    "the underlying handle cannot be represented using the types in this crate"
                        .to_owned()
                ),
                Some("the underlying handle is not available".to_owned()),
                None
            ]
        );
    }
    // SPDX-SnippetEnd

    #[test]
    fn a_handle_error_has_stds_default_description_and_no_source() {
        let error = HandleError::Unavailable;
        assert_eq!(handle_error_name(&error), "Unavailable");
        assert_eq!(
            handle_error_description(&error),
            "description() is deprecated; use Display"
        );
        assert!(std::error::Error::source(&error).is_none());
    }

    #[test]
    fn a_job_gets_the_handles_and_its_panic_is_caught() {
        let window = Some(WindowNumbers::Drm { plane: 3 });
        let lent = with_held(window, None, |window, display| {
            assert!(display.is_none());
            window.map(|window| window.window_handle().is_ok())
        });
        assert_eq!(lent, Ok(Ok(Some(true))));
        assert_eq!(
            with_held::<()>(window, None, |_, _| panic!("boom")),
            Err(Panic("boom".to_owned()))
        );
    }

    /// The test harness runs tests off the main thread, with no app.
    #[test]
    fn an_appkit_window_is_looked_up_only_on_the_main_thread_of_macos() {
        let window = Some(WindowNumbers::AppKit { window_number: 7 });
        let refusal = with_held(window, None, |_, _| ()).map(Result::err);
        #[cfg(target_os = "macos")]
        let expected = if super::is_main_thread() {
            Refusal::Argument("no window of this app has window number 7".to_owned())
        } else {
            Refusal::OffMain
        };
        #[cfg(not(target_os = "macos"))]
        let expected = Refusal::Argument(super::NO_APPKIT.to_owned());
        assert_eq!(refusal, Ok(Some(expected)));
        assert_eq!(super::needs_main_thread(window), cfg!(target_os = "macos"));
    }
}
