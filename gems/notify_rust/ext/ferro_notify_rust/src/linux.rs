// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for its XDG platforms, `all(unix, not(target_os =
//! "macos"))`, with the `images` feature and `z` (zbus), `d` (dbus-rs), or
//! both: the D-Bus handle, the image type, the hint and urgency setters, and
//! the module functions (`gems/notify_rust/docs/contributors/design.md`,
//! "Showing and handles").
//!
//! Through zbus, showing and waiting poll notify-rust's own futures with
//! the GVL released and an unblocking function (`gvl::wait`), so an
//! interrupt ends the wait. The sync methods notify-rust offers do the same
//! work through `zbus::block_on` (notify-rust 4.19.0
//! `src/xdg/mod.rs:118-127`, `:139-142`, `:219`, `:280-286`, `:414-416`),
//! which nothing could interrupt.

use std::hash::{Hash, Hasher};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RString, Ruby,
    Symbol, TypedData, Value,
};
use notify_rust::{CloseReason, ImageError};

use crate::notification::{plain_set, try_set, Holds};
use crate::{
    capture, descriptors, error, gvl, panic_of, path_from_ruby, settle, values, wait_thread,
};

#[cfg(not(any(feature = "d", feature = "d_vendored")))]
#[path = "linux_handle.rs"]
mod handle;

// With dbus-rs built, notify-rust's handle is neither Send nor Sync, so it
// lives on a thread of its own (gems/notify_rust/docs/contributors/design.md,
// "The Linux handle with dbus-rs").
#[cfg(any(feature = "d", feature = "d_vendored"))]
#[path = "linux_home.rs"]
mod home;

#[cfg(any(feature = "d", feature = "d_vendored"))]
#[path = "linux_home_handle.rs"]
mod handle;

pub use handle::{show, show_debug};
// notify-rust's async API needs zbus (`src/notification.rs:547-565`).
#[cfg(feature = "z")]
pub use handle::{show_async, show_async_at_bus};

/// The platform's name, as `Ferro::NotifyRust::PLATFORM` reports it.
pub const NAME: &str = "linux";

/// The Ruby `Ferro::NotifyRust::Image`: notify-rust's `Image`
/// (`src/image.rs:19-29`), frozen and shareable, since it is `Send`, `Sync`,
/// and never changes.
#[magnus::wrap(
    class = "Ferro::NotifyRust::Image",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Image(notify_rust::Image);

impl Image {
    pub const fn new(image: notify_rust::Image) -> Self {
        Self(image)
    }

    pub const fn inner(&self) -> &notify_rust::Image {
        &self.0
    }

    /// `#==`: notify-rust's derived `PartialEq` (`src/image.rs:20`).
    fn equal(&self, other: Value) -> bool {
        <&Self>::try_convert(other).is_ok_and(|other| self.0 == other.0)
    }

    /// `#hash`: notify-rust's derived `Hash`, so equal images hash alike.
    fn hash(&self) -> i64 {
        let mut hasher = std::collections::hash_map::DefaultHasher::new();
        self.0.hash(&mut hasher);
        i64::from_ne_bytes(hasher.finish().to_ne_bytes())
    }

    /// `#native_clone`: notify-rust's derived `Clone` (`src/image.rs:20`),
    /// in the receiver's class, as `Object#dup` makes a copy.
    fn duplicate(ruby: &Ruby, rb_self: Obj<Self>) -> Obj<Self> {
        ruby.obj_wrap_as(Self(rb_self.0.clone()), rb_self.class())
    }

    /// `#debug`: notify-rust's derived `Debug` (`src/image.rs:20`).
    fn debug(&self) -> String {
        format!("{:?}", self.0)
    }
}

/// The `ImageError` subclass for `failure`, with notify-rust's text
/// (`src/image.rs:126-165`), keeping its `Debug` text.
fn image_error(ruby: &Ruby, failure: &ImageError) -> Error {
    let leaf = match failure {
        ImageError::TooBig => "TooBig",
        ImageError::WrongDataSize => "WrongDataSize",
        ImageError::CantOpen(_) => "CantOpen",
        ImageError::CantConvert => "CantConvert",
    };
    error::raise(
        ruby,
        &["ImageError", leaf],
        &[failure.to_string()],
        Some(format!("{failure:?}")),
    )
}

/// `Native.image_error_debug`: notify-rust's derived `Debug` text
/// (`src/image.rs:127`) for the variant `name` of an `ImageError` Ruby
/// code made. Only the variants that hold nothing can be built; `CantOpen`
/// holds the image crate's error, a value no Ruby value is.
fn image_error_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let failure = match name.name()?.as_ref() {
        "TooBig" => ImageError::TooBig,
        "WrongDataSize" => ImageError::WrongDataSize,
        "CantConvert" => ImageError::CantConvert,
        other => {
            return Err(Error::new(
                ruby.exception_type_error(),
                format!("{other} is not an ImageError that holds nothing"),
            ))
        }
    };
    Ok(format!("{failure:?}"))
}

/// An `Image` for Ruby, an instance of `class` as `Class#new` makes one
/// (`Ruby::obj_wrap_as`), or `ImageError`.
fn image_result(
    ruby: &Ruby,
    class: RClass,
    made: Result<Result<notify_rust::Image, ImageError>, crate::Panic>,
) -> Result<Obj<Image>, Error> {
    match settle(ruby, made)? {
        Ok(image) => Ok(ruby.obj_wrap_as(Image::new(image), class)),
        Err(failure) => Err(image_error(ruby, &failure)),
    }
}

/// `Image.from_rgb` (`src/image.rs:60-65`).
fn from_rgb(
    ruby: &Ruby,
    class: RClass,
    width: i32,
    height: i32,
    data: RString,
) -> Result<Obj<Image>, Error> {
    let bytes = data.to_bytes().to_vec();
    image_result(
        ruby,
        class,
        capture(|| notify_rust::Image::from_rgb(width, height, bytes)),
    )
}

/// `Image.from_rgba` (`src/image.rs:67-72`).
fn from_rgba(
    ruby: &Ruby,
    class: RClass,
    width: i32,
    height: i32,
    data: RString,
) -> Result<Obj<Image>, Error> {
    let bytes = data.to_bytes().to_vec();
    image_result(
        ruby,
        class,
        capture(|| notify_rust::Image::from_rgba(width, height, bytes)),
    )
}

/// `Image.open` (`src/image.rs:74-78`). Decoding a file can take a while,
/// so it runs with the GVL released.
fn open(ruby: &Ruby, class: RClass, path: Value) -> Result<Obj<Image>, Error> {
    let path = path_from_ruby(path)?;
    let made = gvl::without_gvl(ruby, || notify_rust::Image::open(&path))?;
    image_result(ruby, class, made.map_err(|payload| panic_of(&payload)))
}

pub fn hint<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, tag: RArray) -> Result<(), Error> {
    let hint = values::hint_from_ruby(ruby, tag)?;
    plain_set(ruby, rb_self, |notification| {
        notification.hint(hint);
    })
}

pub fn urgency<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    tag: Value,
) -> Result<(), Error> {
    let urgency = values::urgency_from_ruby(ruby, tag)?;
    plain_set(ruby, rb_self, |notification| {
        notification.urgency(urgency);
    })
}

pub fn image_data<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    image: &Image,
) -> Result<(), Error> {
    let image = image.0.clone();
    plain_set(ruby, rb_self, |notification| {
        notification.image_data(image);
    })
}

pub fn image<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, path: Value) -> Result<(), Error> {
    let path = path_from_ruby(path)?;
    try_set(ruby, rb_self, |notification| {
        notification.image(&path).map(|_| ())
    })
}

/// The Linux setters and `show`, on a holder's class.
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {{
        let class: magnus::RClass = $class;
        class.define_private_method(
            "native_hint",
            magnus::method!($crate::platform::hint::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_urgency",
            magnus::method!($crate::platform::urgency::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_image_data",
            magnus::method!($crate::platform::image_data::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_image",
            magnus::method!($crate::platform::image::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_show",
            magnus::method!($crate::platform::show::<$holder>, 0),
        )?;
        class.define_private_method(
            "native_show_debug",
            magnus::method!($crate::platform::show_debug::<$holder>, 0),
        )?;
        #[cfg(feature = "z")]
        {
            class.define_private_method(
                "native_show_async",
                magnus::method!($crate::platform::show_async::<$holder>, 0),
            )?;
            class.define_private_method(
                "native_show_async_at_bus",
                magnus::method!($crate::platform::show_async_at_bus::<$holder>, 1),
            )?;
        }
    }};
}
pub(crate) use define_builder;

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
        let outcome = gvl::without_gvl(ruby, &mut work)?
            .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))?;
        match outcome {
            Err(failure) if descriptors::run_again(ruby, &failure, &mut retried) => {}
            outcome => return outcome.map_err(|failure| error::notify_error(ruby, &failure)),
        }
    }
}

/// `Native.get_capabilities` (`src/xdg/mod.rs:487-493`).
fn get_capabilities(ruby: &Ruby) -> Result<Vec<String>, Error> {
    blocking(ruby, notify_rust::get_capabilities)
}

/// `Native.get_server_information` (`src/xdg/mod.rs:515-523`), as
/// `[name, vendor, version, spec_version]`.
fn get_server_information(ruby: &Ruby) -> Result<(String, String, String, String), Error> {
    let information = blocking(ruby, notify_rust::get_server_information)?;
    Ok((
        information.name,
        information.vendor,
        information.version,
        information.spec_version,
    ))
}

/// `Native.spec_version`: notify-rust's `SPEC_VERSION`
/// (`src/lib.rs:237-244`), as `[major, minor]`. The first read asks the
/// server through `get_server_information`, which notify-rust blocks on,
/// so it runs with the GVL released; notify-rust falls back to 1.1 when
/// that fails.
fn spec_version(ruby: &Ruby) -> Result<(u64, u64), Error> {
    gvl::without_gvl(ruby, || {
        let version = *notify_rust::SPEC_VERSION;
        (version.major, version.minor)
    })?
    .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}

/// What `handle_action`'s closure saw, owned, since `ActionResponse`
/// borrows its key.
enum Seen {
    Custom(String),
    Closed(CloseReason),
}

/// `Native.handle_action` (`src/xdg/mod.rs:574-586`): the response its
/// closure saw, as an `ActionResponse` tag, or `nil`.
///
/// The call waits for the person, and notify-rust cannot end it, so it runs
/// on a thread of the gem's, and this thread waits for its outcome in a wait
/// that an interrupt ends (`wait_thread.rs`).
fn handle_action(ruby: &Ruby, id: u32) -> Result<Option<RArray>, Error> {
    let mut retried = false;
    let seen = loop {
        let outcome = wait_thread::run(ruby, move || {
            let mut seen = None;
            notify_rust::handle_action(id, |response| {
                seen = Some(match response {
                    notify_rust::ActionResponse::Custom(key) => Seen::Custom((*key).to_owned()),
                    notify_rust::ActionResponse::Closed(reason) => Seen::Closed(*reason),
                });
            })?;
            Ok(seen)
        })?;
        match outcome {
            Ok(Ok(seen)) => break seen,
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
    };
    Ok(seen.map(|seen| {
        let response = match &seen {
            Seen::Custom(key) => notify_rust::ActionResponse::Custom(key),
            Seen::Closed(reason) => notify_rust::ActionResponse::Closed(*reason),
        };
        values::action_response_to_ruby(ruby, &response)
    }))
}

/// `Native.dbus_stack` (`src/xdg/mod.rs:451-457`): the stack's name.
fn dbus_stack(ruby: &Ruby) -> Option<Value> {
    notify_rust::dbus_stack().map(|stack| ruby.to_symbol(format!("{stack:?}")).as_value())
}

/// `Native.dbus_stack_debug`: notify-rust's derived `Debug` for the
/// variant `name` (`src/xdg/mod.rs:402-408`), whose `Dbus` variant exists
/// without the `d` feature.
fn dbus_stack_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let stack = match name.name()?.as_ref() {
        "Dbus" => notify_rust::DbusStack::Dbus,
        "Zbus" => notify_rust::DbusStack::Zbus,
        other => {
            return Err(Error::new(
                ruby.exception_type_error(),
                format!("{other} is not a DbusStack"),
            ))
        }
    };
    Ok(format!("{stack:?}"))
}

/// `Native.version_debug`: the derived `Debug` of `miniver::Version`
/// (`src/miniver.rs:4`) with `major` and `minor`. The type sits in a
/// private module, so the only way to one is a copy of `SPEC_VERSION`
/// (`src/lib.rs:237-244`), whose public fields the copy then takes. A
/// `Version` exists in Ruby only once `SPEC_VERSION` is read, but reading
/// it the first time asks the server, so it runs with the GVL released.
fn version_debug(ruby: &Ruby, major: u64, minor: u64) -> Result<String, Error> {
    gvl::without_gvl(ruby, move || {
        let mut version = *notify_rust::SPEC_VERSION;
        version.major = major;
        version.minor = minor;
        format!("{version:?}")
    })?
    .map_err(|payload| error::panicked(ruby, &panic_of(&payload)))
}

/// Defines the Linux classes and functions.
pub fn define(ruby: &Ruby, notify_rust: RModule, native: RModule) -> Result<(), Error> {
    let image = notify_rust.define_class("Image", ruby.class_object())?;
    image.undef_default_alloc_func();
    let _ = <Image as TypedData>::class(ruby);
    image.define_singleton_method("native_from_rgb", method!(from_rgb, 3))?;
    image.define_singleton_method("native_from_rgba", method!(from_rgba, 3))?;
    image.define_singleton_method("native_open", method!(open, 1))?;
    image.define_private_method("native_equal", method!(Image::equal, 1))?;
    image.define_private_method("native_hash", method!(Image::hash, 0))?;
    image.define_private_method("native_clone", method!(Image::duplicate, 0))?;
    image.define_private_method("native_debug", method!(Image::debug, 0))?;

    handle::define(ruby, notify_rust)?;

    native.define_singleton_method("get_capabilities", function!(get_capabilities, 0))?;
    native.define_singleton_method(
        "get_server_information",
        function!(get_server_information, 0),
    )?;
    native.define_singleton_method("handle_action", function!(handle_action, 1))?;
    native.define_singleton_method("dbus_stack", function!(dbus_stack, 0))?;
    native.define_singleton_method("spec_version", function!(spec_version, 0))?;
    native.define_singleton_method("version_debug", function!(version_debug, 2))?;
    native.define_singleton_method("dbus_stack_debug", function!(dbus_stack_debug, 1))?;
    native.define_singleton_method("image_error_debug", function!(image_error_debug, 1))?;
    Ok(())
}
