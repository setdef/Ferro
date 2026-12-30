// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What only Windows' builder has: the `app_id` and `urgency` setters.

use ferro_notify_rust_dylib::notification::change;
use ferro_notify_rust_dylib::{parts, Handle, Holds};
use magnus::{prelude::*, typed_data::Obj, Error, RModule, Ruby, TypedData, Value};

pub fn app_id<T: Holds + TypedData>(
    ruby: &Ruby,
    rb_self: Obj<T>,
    app_id: String,
) -> Result<(), Error> {
    change(ruby, rb_self, move |notification| {
        notification.app_id(&app_id);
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

/// The Windows setters, on a holder's class.
macro_rules! define_builder {
    ($class:expr, $holder:ty) => {{
        let class: magnus::RClass = $class;
        class.define_private_method(
            "native_app_id",
            magnus::method!($crate::platform::app_id::<$holder>, 1),
        )?;
        class.define_private_method(
            "native_urgency",
            magnus::method!($crate::platform::urgency::<$holder>, 1),
        )?;
    }};
}
pub(crate) use define_builder;

/// Defines the Windows handle.
pub fn define(ruby: &Ruby, notify_rust: RModule, _native: RModule) -> Result<(), Error> {
    let handle = crate::handle::define(ruby, notify_rust)?;
    crate::notification::define_builder!(handle, Handle);
    Ok(())
}
