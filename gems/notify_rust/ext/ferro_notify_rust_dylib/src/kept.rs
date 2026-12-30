// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The crate's own error that a Ruby exception keeps, so that the error goes
//! back to an extension that takes the exception
//! (`gems/notify_rust/docs/contributors/design.md`, "Errors in another gem").
//!
//! Neither of notify-rust's errors has `Clone`, and most hold another crate's
//! error, which no text rebuilds, so the exception keeps the one notify-rust
//! returned.

use std::sync::Arc;

use magnus::{method, prelude::*, Error, RModule, RObject, Ruby, TryConvert, Value};

/// The instance variable an exception keeps it in.
pub(crate) const KEPT: &str = "@kept";

/// One of notify-rust's errors, which an exception and an extension share.
#[derive(Clone)]
pub(crate) enum CrateError {
    Notify(Arc<notify_rust::error::Error>),
    #[cfg(all(unix, not(target_os = "macos")))]
    Image(Arc<notify_rust::ImageError>),
}

/// Ruby holds the error on whichever thread has the exception, shares it with
/// other Ractors, and frees it on any thread. Compiling fails if a build of
/// notify-rust has an error that can't be.
const _: () = {
    const fn shared<T: Send + Sync>() {}
    shared::<notify_rust::error::Error>();
    #[cfg(all(unix, not(target_os = "macos")))]
    shared::<notify_rust::ImageError>();
};

/// The Ruby `Ferro::NotifyRust::Native::Kept`: the error, or nothing in an
/// object that Marshal loaded.
///
/// The one an exception is raised with is frozen, so the exception crosses to
/// another Ractor as it did without it, with the error, and a `dup` shares it.
#[magnus::wrap(
    class = "Ferro::NotifyRust::Native::Kept",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct Kept(Option<CrateError>);

impl Kept {
    /// A frozen object that keeps `error`.
    pub(crate) fn of(ruby: &Ruby, error: CrateError) -> Value {
        let kept = ruby.obj_wrap(Self(Some(error)));
        kept.freeze();
        kept.as_value()
    }

    /// The error that `exception` keeps, if it keeps one: not where Ruby code
    /// made it, or Marshal loaded it.
    pub(crate) fn by(exception: Value) -> Result<Option<CrateError>, Error> {
        let kept: Option<&Self> = RObject::try_convert(exception)?.ivar_get(KEPT)?;
        Ok(kept.and_then(|kept| kept.0.clone()))
    }
}

/// `_dump_data`, which `Marshal.dump` calls for an exception that keeps an
/// error: `nil`, since the error has no serialized form.
const fn dump(_kept: &Kept) {}

/// `_load_data`, which `Marshal.load` calls on the object it allocated, which
/// stays empty.
const fn load(_kept: &Kept, _dumped: Value) {}

/// Defines `Native::Kept`, with the two private hooks that let Marshal copy an
/// exception that has one.
///
/// # Errors
///
/// An exception raised as Ruby defines the class.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Kept", ruby.class_object())?;
    class.define_alloc_func::<Kept>();
    class.define_private_method("_dump_data", method!(dump, 0))?;
    class.define_private_method("_load_data", method!(load, 1))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (`docs/contributors/design/translation.md`,
    // "Ractors").
    let _ = <Kept as magnus::TypedData>::class(ruby);
    Ok(())
}
