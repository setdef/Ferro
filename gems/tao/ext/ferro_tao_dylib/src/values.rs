// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The conversions, both ways, between tao's values and the plain Ruby objects
//! that stand for them.
//!
//! The loop's run uses them, and another gem's Rust
//! (`gems/tao/docs/contributors/design.md`, "Values in another gem").
//!
//! An event, a control flow, and the values they hold are objects of classes
//! ferro-tao writes in Ruby, so magnus knows no type record for them. Ruby
//! makes each from the parts `raw.rs` gives it, with its private `from_native`,
//! and takes one apart with its private `to_native`, which answers the
//! variant's name and its fields, `[:ExitWithCode, 3]`, or, for a value that
//! only tao builds, `[:Kept, kept]` (`kept.rs`).

use std::time::Instant;

use ferro_tao_core::keyboard::unit;
use magnus::{
    prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RObject, Ruby, TryConvert, Value,
};
use tao::dpi::PhysicalPosition;
use tao::event::{
    DeviceEvent, DeviceId, ElementState, Event, MouseButton, MouseScrollDelta, RawKeyEvent,
    StartCause, TouchPhase,
};
use tao::event_loop::ControlFlow;
use tao::keyboard::{KeyCode, ModifiersState, NativeKeyCode};

use crate::event_loop::UserEvent;
use crate::kept::Built;
use crate::raw::untag;
use crate::{gem, keyboard, raw, NativeDeviceId};

/// A type of tao's that a Ruby object of ferro-tao's stands for.
pub trait RubyValue: Sized {
    /// tao's value that `value` stands for, with every field `value` has. An
    /// instance of a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, worded as Ruby words a
    /// wrong argument's, and for a copy that Marshal made of a value that only
    /// tao builds.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`, with every field `self` has.
    ///
    /// # Errors
    ///
    /// `NotImplementedError` for a variant ferro-tao doesn't bind yet, and an
    /// exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// The Ruby value of the enum `name` that `raw` holds the parts of.
fn made(ruby: &Ruby, name: &str, raw: Value) -> Result<Value, Error> {
    gem(ruby)?
        .const_get::<_, RModule>(name)?
        .funcall("from_native", (raw,))
}

/// The variant's name and the parts of `value`, of the enum `name`, or
/// `TypeError` for an object that is none.
fn parts(ruby: &Ruby, name: &str, value: Value) -> Result<(String, RArray), Error> {
    untag(
        gem(ruby)?
            .const_get::<_, RModule>(name)?
            .funcall("to_native", (value,))?,
    )
}

/// The refusal of a variant name that ferro-tao's Ruby doesn't give.
fn unknown(ruby: &Ruby, name: &str, variant: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("no {name} variant {variant}"),
    )
}

/// Raises `TypeError` unless `value` is an instance of `Ferro::Tao`'s class
/// `name`.
fn check(ruby: &Ruby, value: Value, name: &str) -> Result<(), Error> {
    let expected: RClass = gem(ruby)?.const_get(name)?;
    if value.is_kind_of(expected) {
        return Ok(());
    }
    Err(Error::new(
        ruby.exception_type_error(),
        format!(
            "wrong argument type {} (expected {expected})",
            value.class()
        ),
    ))
}

/// `ControlFlow`, by its variant and field. A `WaitUntil`'s time crosses as its
/// distance from now, which each side reads for itself (`raw.rs`).
impl RubyValue for ControlFlow {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let flow: Value = gem(&ruby)?
            .const_get::<_, RModule>("ControlFlow")?
            .funcall("to_native", (value,))?;
        raw::control_flow_from(&ruby, flow, Instant::now())
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = raw::control_flow(ruby, self, Instant::now());
        made(ruby, "ControlFlow", raw)
    }
}

impl RubyValue for StartCause {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "StartCause", value)?;
        match variant.as_str() {
            "Poll" => Ok(Self::Poll),
            "Init" => Ok(Self::Init),
            _ => match Built::held_by(&ruby, value, parts.entry(1)?)? {
                Built::StartCause(cause) => Ok(cause),
                _ => Err(unknown(&ruby, "StartCause", &variant)),
            },
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        made(
            ruby,
            "StartCause",
            raw::start_cause(ruby, self, Instant::now()),
        )
    }
}

impl RubyValue for ElementState {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, _) = parts(&ruby, "ElementState", value)?;
        match variant.as_str() {
            "Pressed" => Ok(Self::Pressed),
            "Released" => Ok(Self::Released),
            other => Err(unknown(&ruby, "ElementState", other)),
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        made(ruby, "ElementState", raw::element_state(ruby, self))
    }
}

impl RubyValue for TouchPhase {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, _) = parts(&ruby, "TouchPhase", value)?;
        match variant.as_str() {
            "Started" => Ok(Self::Started),
            "Moved" => Ok(Self::Moved),
            "Ended" => Ok(Self::Ended),
            "Cancelled" => Ok(Self::Cancelled),
            other => Err(unknown(&ruby, "TouchPhase", other)),
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let name = ruby.to_symbol(format!("{self:?}"));
        made(ruby, "TouchPhase", name.as_value())
    }
}

impl RubyValue for MouseButton {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "MouseButton", value)?;
        match variant.as_str() {
            "Left" => Ok(Self::Left),
            "Right" => Ok(Self::Right),
            "Middle" => Ok(Self::Middle),
            "Other" => Ok(Self::Other(parts.entry(1)?)),
            other => Err(unknown(&ruby, "MouseButton", other)),
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = match self {
            Self::Other(button) => raw::tagged(ruby, "Other", &[ruby.into_value(button)]),
            unit => ruby.to_symbol(format!("{unit:?}")).as_value(),
        };
        made(ruby, "MouseButton", raw)
    }
}

/// `MouseScrollDelta`, by its variant and its two amounts, a `PixelDelta`'s
/// those of its position.
impl RubyValue for MouseScrollDelta {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "MouseScrollDelta", value)?;
        match variant.as_str() {
            "LineDelta" => Ok(Self::LineDelta(parts.entry(1)?, parts.entry(2)?)),
            "PixelDelta" => Ok(Self::PixelDelta(PhysicalPosition::new(
                parts.entry(1)?,
                parts.entry(2)?,
            ))),
            other => Err(unknown(&ruby, "MouseScrollDelta", other)),
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = raw::mouse_scroll_delta(ruby, self)?;
        made(ruby, "MouseScrollDelta", raw)
    }
}

impl RubyValue for NativeKeyCode {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "NativeKeyCode", value)?;
        if variant == "Unidentified" {
            return Ok(Self::Unidentified);
        }
        keyboard::native_key_code_from(&ruby, &variant, parts.entry(1)?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = keyboard::native_key_code(ruby, self)?;
        made(ruby, "NativeKeyCode", raw)
    }
}

/// `KeyCode`, by its variant's name, which `FromStr` doesn't read, so
/// `ferro_tao_core` has a table of the variants.
impl RubyValue for KeyCode {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "KeyCode", value)?;
        if variant == "Unidentified" {
            return Ok(Self::Unidentified(NativeKeyCode::from_ruby(
                parts.entry(1)?,
            )?));
        }
        unit(&variant).ok_or_else(|| unknown(&ruby, "KeyCode", &variant))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = keyboard::key_code(ruby, self)?;
        made(ruby, "KeyCode", raw)
    }
}

impl RubyValue for RawKeyEvent {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, "RawKeyEvent")?;
        Ok(Self {
            physical_key: KeyCode::from_ruby(value.funcall("physical_key", ())?)?,
            state: ElementState::from_ruby(value.funcall("state", ())?)?,
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let fields = (
            self.physical_key.into_ruby(ruby)?,
            self.state.into_ruby(ruby)?,
        );
        gem(ruby)?
            .const_get::<_, RClass>("RawKeyEvent")?
            .funcall("new", fields)
    }
}

/// `ModifiersState`, by its bits, known or not.
impl RubyValue for ModifiersState {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, "ModifiersState")?;
        Ok(Self::from_bits_retain(value.funcall("bits", ())?))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        gem(ruby)?
            .const_get::<_, RClass>("ModifiersState")?
            .funcall("from_bits_retain", (self.bits(),))
    }
}

/// `DeviceId`, by the wrapped value a Ruby `DeviceId` holds
/// (`lib/ferro/tao/device_id.rb`).
impl RubyValue for DeviceId {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, "DeviceId")?;
        let native: Obj<NativeDeviceId> = RObject::try_convert(value)?.ivar_get("@native")?;
        Ok(native.0)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        gem(ruby)?
            .const_get::<_, RClass>("DeviceId")?
            .funcall("new", (ruby.obj_wrap(NativeDeviceId(self)),))
    }
}

impl RubyValue for DeviceEvent {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "DeviceEvent", value)?;
        match variant.as_str() {
            "Added" => Ok(Self::Added),
            "Removed" => Ok(Self::Removed),
            "Key" => Ok(Self::Key(RawKeyEvent::from_ruby(parts.entry(1)?)?)),
            _ => match Built::held_by(&ruby, value, parts.entry(1)?)? {
                Built::DeviceEvent(event) => Ok(event),
                _ => Err(unknown(&ruby, "DeviceEvent", &variant)),
            },
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = raw::device_event(ruby, &self)?;
        made(ruby, "DeviceEvent", raw)
    }
}

impl RubyValue for Event<'_, UserEvent> {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let (variant, parts) = parts(&ruby, "Event", value)?;
        match variant.as_str() {
            "NewEvents" => Ok(Self::NewEvents(StartCause::from_ruby(parts.entry(1)?)?)),
            "UserEvent" => Ok(Self::UserEvent(())),
            "MainEventsCleared" => Ok(Self::MainEventsCleared),
            "RedrawEventsCleared" => Ok(Self::RedrawEventsCleared),
            "LoopDestroyed" => Ok(Self::LoopDestroyed),
            _ => match Built::held_by(&ruby, value, parts.entry(1)?)? {
                Built::Event(event) => Ok(event),
                _ => Err(unknown(&ruby, "Event", &variant)),
            },
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let raw = raw::event(ruby, self, Instant::now())?;
        made(ruby, "Event", raw)
    }
}
