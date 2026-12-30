// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What notify-rust compiles for its XDG platforms, `all(unix, not(target_os =
//! "macos"))`, as Ruby reaches it: the D-Bus handle's methods, the image
//! type's, the hint, image, and urgency setters, and the module functions.

use std::hash::{Hash, Hasher};

use ferro_notify_rust_dylib::error;
use ferro_notify_rust_dylib::ferro_notify_rust_core::capture;
use ferro_notify_rust_dylib::ferro_notify_rust_core::failure::std_answers;
use ferro_notify_rust_dylib::notification::{change, try_change};
use ferro_notify_rust_dylib::notify_rust::{self, ImageError};
use ferro_notify_rust_dylib::platform::{self, Image};
use ferro_notify_rust_dylib::{parts, settle, Handle, Holds};
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RString, Ruby,
    Symbol, TryConvert, TypedData, Value,
};

/// `#==`: notify-rust's derived `PartialEq` (`src/image.rs:20`).
fn equal(rb_self: &Image, other: Value) -> bool {
    <&Image>::try_convert(other).is_ok_and(|other| rb_self.inner() == other.inner())
}

/// `#hash`: notify-rust's derived `Hash`, so equal images hash alike.
fn hash(rb_self: &Image) -> i64 {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    rb_self.inner().hash(&mut hasher);
    i64::from_ne_bytes(hasher.finish().to_ne_bytes())
}

/// `#native_clone`: notify-rust's derived `Clone` (`src/image.rs:20`),
/// in the receiver's class, as `Object#dup` makes a copy.
fn duplicate(ruby: &Ruby, rb_self: Obj<Image>) -> Obj<Image> {
    ruby.obj_wrap_as(Image::new(rb_self.inner().clone()), rb_self.class())
}

/// `#debug`: notify-rust's derived `Debug` (`src/image.rs:20`).
fn debug(rb_self: &Image) -> String {
    format!("{:?}", rb_self.inner())
}

/// `Image.from_rgb`, an instance of `class` as `Class#new` makes one
/// (`Ruby::obj_wrap_as`).
fn from_rgb(
    ruby: &Ruby,
    class: RClass,
    width: i32,
    height: i32,
    data: RString,
) -> Result<Obj<Image>, Error> {
    let image = Image::from_rgb(ruby, width, height, data.to_bytes().to_vec())?;
    Ok(ruby.obj_wrap_as(image, class))
}

/// `Image.from_rgba`, as `from_rgb` makes one.
fn from_rgba(
    ruby: &Ruby,
    class: RClass,
    width: i32,
    height: i32,
    data: RString,
) -> Result<Obj<Image>, Error> {
    let image = Image::from_rgba(ruby, width, height, data.to_bytes().to_vec())?;
    Ok(ruby.obj_wrap_as(image, class))
}

/// `Image.open`, as `from_rgb` makes one.
fn open(ruby: &Ruby, class: RClass, path: Value) -> Result<Obj<Image>, Error> {
    let image = Image::open(ruby, &parts::path_from_ruby(path)?)?;
    Ok(ruby.obj_wrap_as(image, class))
}

/// `Native.image_error_std`: what std's `Error` answers for notify-rust's
/// `ImageError`: `description`, and `nil` for `source`, which the variants
/// that hold nothing answer `None` for (`src/image.rs:139-146`).
/// `description` is the trait's default for every variant, `CantOpen`'s
/// included, which holds a value no Ruby value can rebuild, so the answer
/// is read from a variant that holds nothing.
fn image_error_std(ruby: &Ruby) -> Result<RArray, Error> {
    let (description, source, _) = settle(ruby, capture(|| std_answers(&ImageError::TooBig)))?;
    if let Some(held) = source {
        return Err(error::base(
            ruby,
            format!(
                "notify-rust's ImageError answered an error the gem has no Ruby value for: {held}"
            ),
        ));
    }
    Ok(ruby.ary_new_from_values(&[
        ruby.str_new(&description).as_value(),
        ruby.qnil().as_value(),
    ]))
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

/// `#native_show_async`.
#[cfg(feature = "z")]
pub fn show_async<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Handle, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::show_async(ruby, &copy)
}

/// `#native_show_async_at_bus`.
#[cfg(feature = "z")]
pub fn show_async_at_bus<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    sub_bus: RString,
) -> Result<Handle, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::show_async_at_bus(ruby, &copy, &sub_bus.to_string()?)
}

/// `#native_show_debug`, deprecated. notify-rust's takes `&mut self`, so a
/// frozen holder refuses it as a setter does.
pub fn show_debug<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Handle, Error> {
    rb_self.check_frozen()?;
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::show_debug(ruby, copy)
}

pub fn hint<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, tag: RArray) -> Result<(), Error> {
    let hint = parts::hint_from_ruby(ruby, tag)?;
    change(ruby, rb_self, |notification| {
        notification.hint(hint);
    })
}

pub fn urgency<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    tag: Value,
) -> Result<(), Error> {
    let urgency = parts::urgency_from_ruby(ruby, tag)?;
    change(ruby, rb_self, |notification| {
        notification.urgency(urgency);
    })
}

pub fn image_data<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    image: &Image,
) -> Result<(), Error> {
    let image = image.inner().clone();
    change(ruby, rb_self, |notification| {
        notification.image_data(image);
    })
}

pub fn image<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, path: Value) -> Result<(), Error> {
    let path = parts::path_from_ruby(path)?;
    try_change(ruby, rb_self, |notification| {
        notification.image(&path).map(|_| ())
    })
}

/// The Linux setters and other ways to show, on a holder's class.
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

/// `#native_wait_for_action_async`: the response, as its tag, or `nil`.
#[cfg(feature = "z")]
fn wait_for_action_async(ruby: &Ruby, rb_self: &Handle) -> Result<Option<RArray>, Error> {
    let response = rb_self.wait_for_action_async(ruby)?;
    Ok(response.map(|response| parts::response_to_ruby(ruby, &response)))
}

/// `#native_close`.
fn close(ruby: &Ruby, rb_self: &Handle) -> Result<(), Error> {
    rb_self.close(ruby)
}

/// `#native_close_async`.
#[cfg(feature = "z")]
fn close_async(ruby: &Ruby, rb_self: &Handle) -> Result<(), Error> {
    rb_self.close_async(ruby)
}

/// `#native_update`. notify-rust's takes `&mut self`, as the setters do, so a
/// frozen handle refuses it.
fn update(ruby: &Ruby, rb_self: Obj<Handle>) -> Result<(), Error> {
    rb_self.check_frozen()?;
    rb_self.update(ruby)
}

/// `#native_handle_id`.
fn id(ruby: &Ruby, rb_self: &Handle) -> Result<u32, Error> {
    rb_self.id(ruby)
}

/// Defines the Linux handle.
fn define_handle(ruby: &Ruby, notify_rust: RModule) -> Result<(), Error> {
    let handle = crate::handle::define(ruby, notify_rust)?;
    crate::notification::define_builder!(handle, Handle);
    // notify-rust's async API needs zbus (`src/notification.rs:547-565`).
    #[cfg(feature = "z")]
    {
        handle.define_private_method(
            "native_wait_for_action_async",
            method!(wait_for_action_async, 0),
        )?;
        handle.define_private_method("native_close_async", method!(close_async, 0))?;
    }
    handle.define_private_method("native_close", method!(close, 0))?;
    handle.define_private_method("native_update", method!(update, 0))?;
    handle.define_private_method("native_handle_id", method!(id, 0))?;
    Ok(())
}

/// `Native.get_capabilities`.
fn get_capabilities(ruby: &Ruby) -> Result<Vec<String>, Error> {
    platform::get_capabilities(ruby)
}

/// `Native.get_server_information`, as `[name, vendor, version, spec_version]`.
fn get_server_information(ruby: &Ruby) -> Result<(String, String, String, String), Error> {
    let information = platform::get_server_information(ruby)?;
    Ok((
        information.name,
        information.vendor,
        information.version,
        information.spec_version,
    ))
}

/// `Native.spec_version`, as `[major, minor]`.
fn spec_version(ruby: &Ruby) -> Result<(u64, u64), Error> {
    platform::spec_version(ruby)
}

/// `Native.handle_action`: the response, as an `ActionResponse` tag, or `nil`.
fn handle_action(ruby: &Ruby, id: u32) -> Result<Option<RArray>, Error> {
    let answer = platform::handle_action(ruby, id)?;
    Ok(answer.map(|answer| parts::action_response_to_ruby(ruby, &answer.as_response())))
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
/// (`src/miniver.rs:4`) with `major` and `minor`, formatted from the
/// `Version` that its `FromStr` makes of `"{major}.{minor}"`, which has
/// exactly those fields (`src/miniver.rs:17-29`). It reads no D-Bus, so it
/// keeps the GVL. A copy of `SPEC_VERSION` with the fields set would also
/// reach the type, but its first read asks the notification server.
fn version_debug(ruby: &Ruby, major: u64, minor: u64) -> Result<String, Error> {
    parse_then(
        ruby,
        || *notify_rust::SPEC_VERSION,
        &format!("{major}.{minor}"),
        |version| format!("{version:?}"),
    )
}

/// What `read` makes of the `T` that `T`'s `FromStr` answers for `text`, or
/// notify-rust's error. `miniver::Version`'s `FromStr`
/// (`src/miniver.rs:17-29`) sits in a private module, so no Rust code
/// outside notify-rust can name the type, but inference reaches the impl
/// through a closure that answers a value of the type. The caller passes
/// `|| *notify_rust::SPEC_VERSION` and this never calls it, so nothing reads
/// `SPEC_VERSION`, whose first read asks the notification server. It only
/// parses text and reads no D-Bus, so it keeps the GVL.
fn parse_then<T, R>(
    ruby: &Ruby,
    _type_of: impl FnOnce() -> T,
    text: &str,
    read: impl FnOnce(T) -> R,
) -> Result<R, Error>
where
    T: std::str::FromStr<Err = notify_rust::error::Error>,
{
    let parsed =
        capture(|| text.parse::<T>().map(read)).map_err(|panic| error::panicked(ruby, &panic))?;
    parsed.map_err(|failure| error::notify_error(ruby, &failure))
}

/// `Native.version_from_str`: `[major, minor]` from `miniver::Version`'s
/// `FromStr`, or notify-rust's `SpecVersion` or `Parse` error.
fn version_from_str(ruby: &Ruby, text: RString) -> Result<(u64, u64), Error> {
    let text = text.to_string()?;
    parse_then(
        ruby,
        || *notify_rust::SPEC_VERSION,
        &text,
        |version| (version.major, version.minor),
    )
}

/// Defines the Linux classes and functions.
pub fn define(ruby: &Ruby, notify_rust: RModule, native: RModule) -> Result<(), Error> {
    let image = notify_rust.define_class("Image", ruby.class_object())?;
    image.undef_default_alloc_func();
    let _ = <Image as TypedData>::class(ruby);
    image.define_singleton_method("native_from_rgb", method!(from_rgb, 3))?;
    image.define_singleton_method("native_from_rgba", method!(from_rgba, 3))?;
    image.define_singleton_method("native_open", method!(open, 1))?;
    image.define_private_method("native_equal", method!(equal, 1))?;
    image.define_private_method("native_hash", method!(hash, 0))?;
    image.define_private_method("native_clone", method!(duplicate, 0))?;
    image.define_private_method("native_debug", method!(debug, 0))?;

    define_handle(ruby, notify_rust)?;

    native.define_singleton_method("get_capabilities", function!(get_capabilities, 0))?;
    native.define_singleton_method(
        "get_server_information",
        function!(get_server_information, 0),
    )?;
    native.define_singleton_method("handle_action", function!(handle_action, 1))?;
    native.define_singleton_method("dbus_stack", function!(dbus_stack, 0))?;
    native.define_singleton_method("spec_version", function!(spec_version, 0))?;
    native.define_singleton_method("version_debug", function!(version_debug, 2))?;
    native.define_singleton_method("version_from_str", function!(version_from_str, 1))?;
    native.define_singleton_method("dbus_stack_debug", function!(dbus_stack_debug, 1))?;
    native.define_singleton_method("image_error_debug", function!(image_error_debug, 1))?;
    native.define_singleton_method("image_error_std", function!(image_error_std, 0))?;
    Ok(())
}
