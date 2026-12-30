// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The values that only tao builds, kept whole beside the Ruby objects that
//! show them.
//!
//! tao marks some variants `#[non_exhaustive]`: `StartCause`'s with times,
//! `DeviceEvent`'s with named fields, `Event::DeviceEvent`, and
//! `Event::Reopen` (tao 0.38.0 `src/event.rs`). No code outside tao can build
//! one from its fields, so the Ruby object that stands for one holds tao's
//! value too, and another gem's Rust has it back from there
//! (`gems/tao/docs/contributors/design.md`, "Values in another gem").

use magnus::{typed_data::Obj, value::ReprValue, Error, Ruby, TryConvert, Value};
use tao::event::{DeviceEvent, Event, StartCause};

use crate::event_loop::UserEvent;

/// Fails to compile if one of tao's types stops being `Send` and `Sync`,
/// which `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}

const _: () = assert_send_and_sync::<Built>();

/// A value of tao's that no code outside tao builds.
#[derive(Clone)]
pub enum Built {
    /// A `StartCause` with times.
    StartCause(StartCause),
    /// A `DeviceEvent` with named fields.
    DeviceEvent(DeviceEvent),
    /// An `Event::DeviceEvent` or an `Event::Reopen`.
    Event(Event<'static, UserEvent>),
}

/// The Ruby object that holds one, frozen, so that Ractors share the value
/// that holds it. It is empty only in the copy that Marshal makes.
#[magnus::wrap(
    class = "Ferro::Tao::Native::Kept",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct Kept(Option<Built>);

impl Built {
    /// The Ruby object that holds this value.
    pub(crate) fn keep(self, ruby: &Ruby) -> Value {
        let kept = ruby.obj_wrap(Kept(Some(self)));
        kept.freeze();
        kept.as_value()
    }

    /// The value that `kept` holds, which `owner`, a Ruby value of the gem's,
    /// answered for itself.
    ///
    /// # Errors
    ///
    /// `TypeError` where it holds none, as in a copy that Marshal made.
    pub(crate) fn held_by(ruby: &Ruby, owner: Value, kept: Value) -> Result<Self, Error> {
        Option::<Obj<Kept>>::try_convert(kept)?
            .and_then(|kept| kept.0.clone())
            .ok_or_else(|| {
                Error::new(
                    ruby.exception_type_error(),
                    format!(
                        "this {} has no value of tao's: only tao makes one, and a copy that Marshal made leaves it out",
                        owner.class()
                    ),
                )
            })
    }
}
