// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The private methods that run the setters of notify-rust's `Notification`,
//! and read its fields, for `Ferro::NotifyRust::Notification`, and for a
//! `NotificationHandle` that dereferences to its notification
//! (`gems/notify_rust/docs/contributors/design.md`, "Notification is a native
//! object").

use ferro_notify_rust_dylib::notification::change;
use ferro_notify_rust_dylib::{notify_rust, parts, Holds, Notification};
use magnus::{
    method, prelude::*, typed_data::Obj, value::ReprValue, Error, IntoValue, RClass, Ruby, Symbol,
    TryConvert, TypedData, Value,
};

/// `#debug`: notify-rust's `Debug` text (`src/notification.rs:49`).
fn debug(ruby: &Ruby, rb_self: &Notification) -> Result<String, Error> {
    rb_self.with_ref(ruby, |notification| format!("{notification:?}"))
}

pub fn appname<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    appname: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.appname(&appname);
    })
}

pub fn summary<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    summary: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.summary(&summary);
    })
}

pub fn subtitle<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    subtitle: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.subtitle(&subtitle);
    })
}

pub fn body<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, body: String) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.body(&body);
    })
}

pub fn icon<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, icon: String) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.icon(&icon);
    })
}

pub fn auto_icon<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<(), Error> {
    change(ruby, rb_self, |notification| {
        notification.auto_icon();
    })
}

pub fn image_path<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    path: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.image_path(&path);
    })
}

pub fn sound_name<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    name: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.sound_name(&name);
    })
}

pub fn timeout<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    tag: Value,
) -> Result<(), Error> {
    let timeout = parts::timeout_from_ruby(ruby, tag)?;
    change(ruby, rb_self, |notification| {
        notification.timeout(timeout);
    })
}

pub fn action<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    identifier: String,
    label: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.action(&identifier, &label);
    })
}

/// `actions`, the deprecated setter that replaces every action
/// (`src/notification.rs:461-475`).
pub fn actions<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    actions: Vec<String>,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        #[allow(deprecated)]
        notification.actions(actions);
    })
}

/// `id(u32)` (`src/notification.rs:489-500`), which `preview-macos-un`
/// replaces.
#[cfg(not(all(target_os = "macos", feature = "preview-macos-un")))]
pub fn id<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>, id: u32) -> Result<(), Error> {
    change(ruby, rb_self, |notification| {
        notification.id(id);
    })
}

/// `finalize`: a new `Notification` holding a copy
/// (`src/notification.rs:514-519`), an instance of `class` as `Class#new`
/// makes one (`Ruby::obj_wrap_as`). Ruby passes the receiver's class where
/// the receiver is a `Notification`, so a copy of a subclass's instance is
/// another of it, as `dup` makes; a handle passes `Notification`, since the
/// copy is of the notification the handle holds
/// (`gems/notify_rust/docs/contributors/design.md`, "Notification is a
/// native object").
pub fn finalize<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    class: RClass,
) -> Result<Obj<Notification>, Error> {
    crate::require_class::<Notification>(ruby, class)?;
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Ok(ruby.obj_wrap_as(Notification::new(copy), class))
}

/// The public field `name` (`src/notification.rs:52-113`).
pub fn field<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    name: Symbol,
) -> Result<Value, Error> {
    let name = name.name()?.into_owned();
    // Copy the field out under the lock and make Ruby values after it:
    // an allocation can start a garbage collection, which waits for every
    // Ractor, and another Ractor may be waiting for this lock.
    let copy = rb_self.with_ref(ruby, |notification| {
        Some(match name.as_str() {
            "appname" => Field::Text(notification.appname.clone()),
            "summary" => Field::Text(notification.summary.clone()),
            "subtitle" => Field::Subtitle(notification.subtitle.clone()),
            "body" => Field::Text(notification.body.clone()),
            "icon" => Field::Text(notification.icon.clone()),
            "actions" => Field::Actions(notification.actions.clone()),
            "timeout" => Field::Timeout(notification.timeout),
            #[cfg(all(unix, not(target_os = "macos")))]
            "hints" => Field::Hints(notification.hints.iter().cloned().collect()),
            _ => return None,
        })
    })?;
    Ok(match copy {
        Some(Field::Text(text)) => ruby.str_new(&text).as_value(),
        Some(Field::Subtitle(subtitle)) => subtitle.into_value_with(ruby),
        Some(Field::Actions(actions)) => actions.into_value_with(ruby),
        Some(Field::Timeout(timeout)) => parts::timeout_to_ruby(ruby, timeout),
        #[cfg(all(unix, not(target_os = "macos")))]
        Some(Field::Hints(hints)) => ruby
            .ary_from_iter(hints.iter().map(|hint| parts::hint_to_ruby(ruby, hint)))
            .as_value(),
        None => {
            return Err(Error::new(
                ruby.exception_name_error(),
                format!("Notification has no field {name}"),
            ))
        }
    })
}

/// A public field's value, copied out of the notification.
enum Field {
    Text(String),
    Subtitle(Option<String>),
    Actions(Vec<String>),
    Timeout(notify_rust::Timeout),
    #[cfg(all(unix, not(target_os = "macos")))]
    Hints(Vec<notify_rust::Hint>),
}

/// Assigns the public field `name`, as Rust code may.
pub fn set_field<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    name: Symbol,
    value: Value,
) -> Result<(), Error> {
    let name = name.name()?.into_owned();
    let text = || <Option<String>>::try_convert(value);
    rb_self.check_frozen()?;
    match name.as_str() {
        "appname" | "summary" | "body" | "icon" => {
            let text = String::try_convert(value)?;
            change(ruby, rb_self, |notification| match name.as_str() {
                "appname" => notification.appname = text,
                "summary" => notification.summary = text,
                "body" => notification.body = text,
                _ => notification.icon = text,
            })
        }
        "subtitle" => {
            let subtitle = text()?;
            change(ruby, rb_self, |notification| {
                notification.subtitle = subtitle;
            })
        }
        "actions" => {
            let actions = Vec::<String>::try_convert(value)?;
            change(ruby, rb_self, |notification| notification.actions = actions)
        }
        "timeout" => {
            let timeout = parts::timeout_from_ruby(ruby, value)?;
            change(ruby, rb_self, |notification| notification.timeout = timeout)
        }
        #[cfg(all(unix, not(target_os = "macos")))]
        "hints" => {
            let hints = magnus::RArray::try_convert(value)?
                .into_iter()
                .map(|tag| parts::hint_from_ruby(ruby, magnus::RArray::try_convert(tag)?))
                .collect::<Result<std::collections::HashSet<_>, Error>>()?;
            change(ruby, rb_self, |notification| notification.hints = hints)
        }
        other => Err(Error::new(
            ruby.exception_name_error(),
            format!("Notification has no field {other}"),
        )),
    }
}

/// Defines the private methods of a holder's class: one per setter of
/// notify-rust's `Notification` that every platform has, the field
/// accessors, `finalize`, and the platform's own (`platform::define_builder!`).
/// A macro, since magnus's `method!` cannot take a generic parameter.
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {{
        let class: magnus::RClass = $class;
        class.define_private_method(
            "native_appname",
            magnus::method!($crate::notification::appname::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_summary",
            magnus::method!($crate::notification::summary::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_subtitle",
            magnus::method!($crate::notification::subtitle::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_body",
            magnus::method!($crate::notification::body::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_icon",
            magnus::method!($crate::notification::icon::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_auto_icon",
            magnus::method!($crate::notification::auto_icon::<$holder>, 0),
        )?;
        class.define_private_method(
            "native_image_path",
            magnus::method!($crate::notification::image_path::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_sound_name",
            magnus::method!($crate::notification::sound_name::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_timeout",
            magnus::method!($crate::notification::timeout::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_action",
            magnus::method!($crate::notification::action::<$holder>, 2),
        )?;
        class.define_private_method(
            "native_actions",
            magnus::method!($crate::notification::actions::<$holder>, 1),
        )?;
        // With preview-macos-un, the platform's builder defines `id`,
        // which takes a NotificationId (src/notification.rs:489-512).
        #[cfg(not(all(target_os = "macos", feature = "preview-macos-un")))]
        class.define_private_method(
            "native_id",
            magnus::method!($crate::notification::id::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_finalize",
            magnus::method!($crate::notification::finalize::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_field",
            magnus::method!($crate::notification::field::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_set_field",
            magnus::method!($crate::notification::set_field::<$holder>, 2),
        )?;
        class.define_private_method(
            "native_show",
            magnus::method!($crate::handle::show::<$holder>, 0),
        )?;
        $crate::platform::define_builder!(class, $holder);
    }};
}
#[cfg(any(not(target_os = "macos"), feature = "preview-macos-un"))]
pub(crate) use define_builder;

/// Defines `Ferro::NotifyRust::Notification`.
pub fn define(ruby: &Ruby, notify_rust: magnus::RModule) -> Result<(), Error> {
    let class = notify_rust.define_class("Notification", ruby.class_object())?;
    class.define_alloc_func::<Notification>();
    // Resolve magnus's lazy class lookup now, on the main Ractor, as the
    // other gems do: two Ractors wrapping their first notification at once
    // would otherwise race to fill it.
    let _ = <Notification as TypedData>::class(ruby);
    class.define_private_method("initialize", method!(Notification::initialize, 0))?;
    class.define_private_method("initialize_copy", method!(Notification::initialize_copy, 1))?;
    class.define_private_method("native_debug", method!(debug, 0))?;
    define_builder!(class, Notification);
    // Only macOS's Notification has methods of its own beside the builder,
    // without preview-macos-un, whose handle dereferences to them too.
    #[cfg(all(target_os = "macos", not(feature = "preview-macos-un")))]
    crate::platform::define_notification(ruby, class)?;
    Ok(())
}
