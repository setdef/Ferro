// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for its XDG platforms, `all(unix, not(target_os =
//! "macos"))`, with `z` (zbus), `d` (dbus-rs), or both.
//!
//! It is the D-Bus handle, the image type, and the module functions.
//!
//! Through zbus, showing and waiting poll notify-rust's own futures with
//! the GVL released and an unblocking function (`gvl::wait`), so an
//! interrupt ends the wait. The sync methods notify-rust offers do the same
//! work through `zbus::block_on` (notify-rust 4.19.0
//! `src/xdg/mod.rs:118-127`, `:139-142`, `:219`, `:280-286`, `:414-416`),
//! which nothing could interrupt.

use std::path::Path;

use ferro_notify_rust_core::capture;
use ferro_notify_rust_core::image_source::os_code;
use ferro_notify_rust_core::lock::Owner;
use magnus::rb_sys::{AsRawValue, FromRawValue};
use magnus::{prelude::*, Error, Ruby, TryConvert, Value};
use notify_rust::{ActionResponse, CloseReason, ImageError};

use crate::{descriptors, error, finish, gvl, panic_of, settle, wait_thread};

#[cfg(not(any(feature = "d", feature = "d_vendored")))]
#[path = "linux_handle.rs"]
mod handle;

// With dbus-rs built, notify-rust's handle is neither Send nor Sync, so it
// lives on a thread of its own (the core's linux_home.rs).
#[cfg(any(feature = "d", feature = "d_vendored"))]
#[path = "linux_home_handle.rs"]
mod handle;

pub use handle::Handle;

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "linux";

/// What a setter or `update` raises on the thread whose own wait or close
/// holds the handle.
pub(crate) const BORROWED: &str =
    "already borrowed: this thread's own wait or close is using this NotificationHandle";

/// The current Ruby thread, as the lock records who holds a turn.
pub(crate) fn owner(ruby: &Ruby) -> Result<Owner, Error> {
    let thread = ruby.thread_current();
    // SAFETY: `rb_obj_id` (`gc.c:2233-2240` at Ruby v4.0.9) takes any
    // object's `VALUE` and returns an Integer `VALUE`; `thread` is a live
    // Thread, and this runs with the GVL held. Unlike `funcall("__id__")`,
    // no Ruby method that code could redefine is dispatched.
    #[allow(unsafe_code)]
    let id = unsafe { Value::from_raw(rb_sys::rb_obj_id(thread.as_raw())) };
    Owner::try_convert(id)
}

/// The Ruby `Ferro::NotifyRust::Image`: notify-rust's `Image`
/// (`src/image.rs:19-29`).
///
/// It is frozen and shareable, since it is `Send`, `Sync`, and never changes. ferro-notify_rust freezes each one it hands to Ruby, and
/// so does a gem that makes one ([`Image::into_ruby`]).
///
/// The type is this library's, so that a process has one type record for it,
/// and every Ferro gem's extension takes the images another makes
/// (`docs/contributors/adr/010.md`).
#[magnus::wrap(
    class = "Ferro::NotifyRust::Image",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Image(notify_rust::Image);

impl Image {
    /// Holds `image`.
    #[must_use]
    pub const fn new(image: notify_rust::Image) -> Self {
        Self(image)
    }

    /// The image it holds.
    #[must_use]
    pub const fn inner(&self) -> &notify_rust::Image {
        &self.0
    }

    /// The image as Ruby has it, frozen.
    #[must_use]
    pub fn into_ruby(self, ruby: &Ruby) -> Value {
        let image = ruby.obj_wrap(self);
        image.freeze();
        image.as_value()
    }

    /// `Image::from_rgb` (`src/image.rs:60-65`).
    ///
    /// # Errors
    ///
    /// The `Ferro::NotifyRust::ImageError` for notify-rust's error, and
    /// `Ferro::NotifyRust::Error` for its panic.
    pub fn from_rgb(ruby: &Ruby, width: i32, height: i32, data: Vec<u8>) -> Result<Self, Error> {
        Self::made(
            ruby,
            capture(|| notify_rust::Image::from_rgb(width, height, data)),
        )
    }

    /// `Image::from_rgba` (`src/image.rs:67-72`).
    ///
    /// # Errors
    ///
    /// The `Ferro::NotifyRust::ImageError` for notify-rust's error, and
    /// `Ferro::NotifyRust::Error` for its panic.
    pub fn from_rgba(ruby: &Ruby, width: i32, height: i32, data: Vec<u8>) -> Result<Self, Error> {
        Self::made(
            ruby,
            capture(|| notify_rust::Image::from_rgba(width, height, data)),
        )
    }

    /// `Image::open` (`src/image.rs:74-78`). Decoding a file can take a while,
    /// so it runs with the GVL released.
    ///
    /// # Errors
    ///
    /// As [`Image::from_rgb`], and the exception an interrupt raised, which
    /// takes effect once the file is read.
    pub fn open(ruby: &Ruby, path: &Path) -> Result<Self, Error> {
        let made = gvl::without_gvl(ruby, || notify_rust::Image::open(path))?;
        Self::made(ruby, made.map_err(|payload| panic_of(&payload)))
    }

    /// The image notify-rust made, or the exception for its error or panic.
    fn made(
        ruby: &Ruby,
        made: Result<Result<notify_rust::Image, ImageError>, crate::Panic>,
    ) -> Result<Self, Error> {
        settle(ruby, made)?
            .map(Self)
            .map_err(|failure| image_error(ruby, &failure))
    }
}

/// The `ImageError` subclass for `failure`, with notify-rust's text
/// (`src/image.rs:126-165`), keeping its `Debug` text.
#[must_use]
pub fn image_error(ruby: &Ruby, failure: &ImageError) -> Error {
    let leaf = match failure {
        ImageError::TooBig => "TooBig",
        ImageError::WrongDataSize => "WrongDataSize",
        ImageError::CantOpen(_) => "CantOpen",
        ImageError::CantConvert => "CantConvert",
    };
    let source = held_source(ruby, failure);
    error::raise_keeping(
        ruby,
        &["ImageError", leaf],
        &[failure.to_string()],
        Some(format!("{failure:?}")),
        source.as_ref().map(|value| ("@source", *value)),
    )
}

/// The image crate's error that `ImageError::CantOpen` holds, which is its
/// `source` (`src/image.rs:139-146`), as the value the translation table's
/// row for an error type of another crate gives: an `io::Error` the image
/// crate wraps is `[:io, code, text]`, for Ruby's io rule, and any other
/// is `[:text, text]`, for `RuntimeError` with its `Display` text. `None`
/// for a variant that holds no error.
///
/// The image crate's `source` for its `IoError` skips the `io::Error`
/// (image 0.25.9 `src/error.rs:372-383`), and its type is another crate's,
/// so the variant is read from the `Debug` text, `IoError(..)`, as this
/// gem reads notify-rust's own variants (`failure.rs`), and the OS code from
/// the `(os error N)` that `io::Error`'s `Display` ends with.
fn held_source(ruby: &Ruby, failure: &ImageError) -> Option<Value> {
    use std::error::Error as _;
    let held = failure.source()?;
    let text = held.to_string();
    // The array is made last, from values that sit in an array on the
    // stack, never in a `Vec`: the string is made before the array, and
    // allocating the array can start a collection, which scans the machine
    // stack but not Rust's heap (magnus 0.9.4 `README.md:458-467`).
    let tag = if format!("{held:?}").starts_with("IoError(") {
        ruby.ary_new_from_values(&[
            ruby.to_symbol("io").as_value(),
            os_code(&text).map_or_else(|| ruby.qnil().as_value(), |code| ruby.into_value(code)),
            ruby.str_new(&text).as_value(),
        ])
    } else {
        ruby.ary_new_from_values(&[
            ruby.to_symbol("text").as_value(),
            ruby.str_new(&text).as_value(),
        ])
    };
    Some(tag.as_value())
}

/// Runs a call notify-rust cannot cancel with the GVL released. It waits
/// for the notification server, not for the person. A call that failed
/// because the process had no descriptor left to open its connection runs
/// once more after a garbage collection (`descriptors.rs`).
fn blocking<T>(
    ruby: &Ruby,
    mut work: impl FnMut() -> notify_rust::error::Result<T>,
) -> Result<T, Error> {
    let mut retried = false;
    loop {
        let outcome = finish(ruby, gvl::without_gvl(ruby, &mut work)?)?;
        match outcome {
            Err(failure) if descriptors::run_again(ruby, &failure, &mut retried) => {}
            outcome => return outcome.map_err(|failure| error::notify_error(ruby, &failure)),
        }
    }
}

/// What the notification server can do: `get_capabilities`
/// (`src/xdg/mod.rs:487-493`).
///
/// # Errors
///
/// The exception for notify-rust's error or panic, and the one an interrupt
/// raised, which takes effect once the server answers.
pub fn get_capabilities(ruby: &Ruby) -> Result<Vec<String>, Error> {
    blocking(ruby, notify_rust::get_capabilities)
}

/// The notification server's name, vendor, version, and specification
/// version: `get_server_information` (`src/xdg/mod.rs:515-523`).
///
/// # Errors
///
/// As [`get_capabilities`].
pub fn get_server_information(ruby: &Ruby) -> Result<notify_rust::ServerInformation, Error> {
    let information = blocking(ruby, notify_rust::get_server_information)?;
    // notify-rust answers its XDG module's copy of the struct, which it keeps
    // private (`src/xdg/mod.rs:549-562`), and exports one with the same
    // fields (`src/lib.rs:246-257`).
    Ok(notify_rust::ServerInformation {
        name: information.name,
        vendor: information.vendor,
        version: information.version,
        spec_version: information.spec_version,
    })
}

/// notify-rust's `SPEC_VERSION` (`src/lib.rs:237-244`), as its major and minor
/// numbers.
///
/// The first read asks the server through `get_server_information`,
/// which notify-rust blocks on, so it runs with the GVL released; notify-rust
/// falls back to 1.1 when that fails.
///
/// # Errors
///
/// `Ferro::NotifyRust::Error` for notify-rust's panic, and the exception an
/// interrupt raised.
pub fn spec_version(ruby: &Ruby) -> Result<(u64, u64), Error> {
    let read = gvl::without_gvl(ruby, || {
        let version = *notify_rust::SPEC_VERSION;
        (version.major, version.minor)
    })?;
    finish(ruby, read)
}

/// What [`handle_action`] saw, owned, since notify-rust's `ActionResponse`
/// borrows its key.
#[derive(Clone, Debug)]
pub enum ActionAnswer {
    /// The key of the action the person chose.
    Custom(String),
    /// Why the notification closed.
    Closed(CloseReason),
}

impl ActionAnswer {
    /// The answer as notify-rust's type.
    #[must_use]
    pub fn as_response(&self) -> ActionResponse<'_> {
        match self {
            Self::Custom(key) => ActionResponse::Custom(key),
            Self::Closed(reason) => ActionResponse::Closed(*reason),
        }
    }
}

impl From<&ActionResponse<'_>> for ActionAnswer {
    fn from(response: &ActionResponse<'_>) -> Self {
        match response {
            ActionResponse::Custom(key) => Self::Custom((*key).to_owned()),
            ActionResponse::Closed(reason) => Self::Closed(*reason),
        }
    }
}

/// Waits for the person to act on the notification `id`, and answers what
/// `handle_action` passes its closure (`src/xdg/mod.rs:574-586`), or `None`
/// when it calls none.
///
/// The call waits for the person, and notify-rust cannot end it, so it runs
/// on a thread of the library's, and this thread waits for its outcome in a
/// wait that an interrupt ends (`wait_thread.rs`).
///
/// # Errors
///
/// The exception for notify-rust's error or panic, and the one an interrupt
/// raised.
pub fn handle_action(ruby: &Ruby, id: u32) -> Result<Option<ActionAnswer>, Error> {
    let mut retried = false;
    loop {
        let outcome = wait_thread::run(ruby, move || {
            let mut seen = None;
            notify_rust::handle_action(id, |response| seen = Some(ActionAnswer::from(response)))?;
            Ok(seen)
        })?;
        match outcome {
            Ok(Ok(seen)) => return Ok(seen),
            Ok(Err(failure)) => {
                if !descriptors::run_again(ruby, &failure, &mut retried) {
                    return Err(error::notify_error(ruby, &failure));
                }
            }
            Err(payload) => {
                let panic = panic_of(&payload);
                if !descriptors::run_again_after_panic(ruby, &panic, &mut retried) {
                    return Err(error::panicked(ruby, &panic));
                }
            }
        }
    }
}
