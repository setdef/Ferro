// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The private methods that every platform's `NotificationHandle` has
//! (`gems/notify_rust/docs/contributors/design.md`, "The crates").

use ferro_notify_rust_dylib::{notify_rust, parts, Handle, Holds};
use magnus::{
    method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby, Symbol, TypedData,
    Value,
};

use crate::error::scope_of;

/// `#native_show`: shows a copy of the notification, or on macOS without
/// `preview-macos-un` holds it, unsent, in the handle.
pub fn show<T: Holds + TypedData>(ruby: &Ruby, rb_self: Obj<T>) -> Result<Handle, Error> {
    let copy = rb_self.with_ref(ruby, notify_rust::Notification::finalize)?;
    Handle::show(ruby, &copy)
}

/// `#native_wait_for_action`.
fn wait_for_action(ruby: &Ruby, rb_self: &Handle) -> Result<Option<String>, Error> {
    rb_self.wait_for_action(ruby)
}

/// `#native_wait_for_response`: the response, as its tag, or `nil`.
fn wait_for_response(ruby: &Ruby, rb_self: &Handle) -> Result<Option<RArray>, Error> {
    let response = rb_self.wait_for_response(ruby)?;
    Ok(response.map(|response| parts::response_to_ruby(ruby, &response)))
}

/// `#native_on_close`: the reason, as its tag, or `nil`.
fn on_close(ruby: &Ruby, rb_self: &Handle) -> Result<Option<Value>, Error> {
    let reason = rb_self.on_close(ruby)?;
    Ok(reason.map(|reason| parts::close_reason_to_ruby(ruby, reason)))
}

/// `#native_release`: ends the scope `by` names.
fn release(ruby: &Ruby, rb_self: &Handle, by: Symbol) -> Result<(), Error> {
    rb_self.release(ruby, scope_of(ruby, by)?)
}

/// `#native_debug`.
fn debug(ruby: &Ruby, rb_self: &Handle) -> Result<String, Error> {
    rb_self.debug(ruby)
}

/// Defines `Ferro::NotifyRust::NotificationHandle` with the methods every
/// platform's handle has, and answers the class.
pub fn define(ruby: &Ruby, notify_rust: RModule) -> Result<RClass, Error> {
    let class = notify_rust.define_class("NotificationHandle", ruby.class_object())?;
    class.undef_default_alloc_func();
    let _ = <Handle as TypedData>::class(ruby);
    class.define_private_method("native_wait_for_action", method!(wait_for_action, 0))?;
    class.define_private_method("native_wait_for_response", method!(wait_for_response, 0))?;
    class.define_private_method("native_on_close", method!(on_close, 0))?;
    class.define_private_method("native_release", method!(release, 1))?;
    class.define_private_method("native_debug", method!(debug, 0))?;
    Ok(class)
}
