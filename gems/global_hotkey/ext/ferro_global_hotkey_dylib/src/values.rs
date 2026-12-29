// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The conversions, both ways, between global-hotkey's values and the plain
//! Ruby objects that stand for them.
//!
//! A `HotKey`, a `GlobalHotKeyEvent`, a `HotKeyState`, a `Code`, and a
//! `Modifiers` are objects of classes ferro-global_hotkey writes in Ruby, so
//! magnus knows no type record for them, and each crosses field by field.
//! This gem's extension and every other gem's use these conversions and
//! write none, with the ones for its errors in `error.rs` (`gems/global_hotkey/docs/contributors/design.md`, "Plain Ruby
//! objects").
//!
//! They call only the public methods of those classes, so a value made here
//! passed the checks a value made in Ruby passes.

use std::fmt::Display;

use ferro_global_hotkey_core::guarded;
use ferro_global_hotkey_core::hotkey::code;
use ferro_magnus_dylib::magnus::{value::ReprValue, Error, Module, RClass, RModule, Ruby, Value};
use global_hotkey::hotkey::{Code, HotKey, Modifiers};
use global_hotkey::{GlobalHotKeyEvent, HotKeyState};

use crate::error::raised;

/// A type of global-hotkey's whose Ruby counterpart is a plain Ruby object.
pub trait RubyValue: Sized {
    /// The crate's value that `value` stands for, with every field `value`
    /// has. An instance of a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, worded as Ruby words a
    /// wrong argument's.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`, with every field `self` has.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// `Ferro::GlobalHotkey`, which `ferro/global_hotkey` defines before any
/// extension that uses this library loads.
pub(crate) fn gem(ruby: &Ruby) -> Result<RModule, Error> {
    ruby.class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("GlobalHotkey")
}

/// The class `name` of `Ferro::GlobalHotkey::Hotkey`.
fn hotkey_class(ruby: &Ruby, name: &str) -> Result<RClass, Error> {
    gem(ruby)?
        .const_get::<_, RModule>("Hotkey")?
        .const_get(name)
}

/// Raises `TypeError` unless `value` is an instance of `class`.
pub(crate) fn check(ruby: &Ruby, value: Value, class: impl Module + Display) -> Result<(), Error> {
    if value.is_kind_of(class) {
        return Ok(());
    }
    let given: Value = value.funcall("class", ())?;
    Err(Error::new(
        ruby.exception_type_error(),
        format!("wrong argument type {given} (expected {class})"),
    ))
}

/// `Hotkey::Modifiers`, by its bits, known or not.
impl RubyValue for Modifiers {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, hotkey_class(&ruby, "Modifiers")?)?;
        let bits = value.funcall("bits", ())?;
        guarded(|| Ok(Self::from_bits_retain(bits))).map_err(|failure| raised(&ruby, failure))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let bits = guarded(|| Ok(self.bits())).map_err(|failure| raised(ruby, failure))?;
        hotkey_class(ruby, "Modifiers")?.funcall("from_bits_retain", (bits,))
    }
}

/// `Hotkey::Code`, by its name, which keyboard-types writes and reads
/// (keyboard-types 0.8.3 `src/code.rs:491-954`).
impl RubyValue for Code {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, hotkey_class(&ruby, "Code")?)?;
        let name: String = value.funcall("to_s", ())?;
        guarded(|| code(&name)).map_err(|failure| raised(&ruby, failure))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let name = guarded(|| Ok(self.to_string())).map_err(|failure| raised(ruby, failure))?;
        hotkey_class(ruby, "Code")?.funcall("from_str", (name,))
    }
}

/// `Hotkey::HotKey`, by its four fields (`src/hotkey.rs:52-62`). The crate's
/// constructors work an id out from the modifiers and the key, and a
/// `HotKey` may have another, so neither conversion calls one.
impl RubyValue for HotKey {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, hotkey_class(&ruby, "HotKey")?)?;
        Ok(Self {
            mods: Modifiers::from_ruby(value.funcall("mods", ())?)?,
            key: Code::from_ruby(value.funcall("key", ())?)?,
            repeat: value.funcall("repeat", ())?,
            id: value.funcall("id", ())?,
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let fields = (
            self.mods.into_ruby(ruby)?,
            self.key.into_ruby(ruby)?,
            self.repeat,
            self.id,
        );
        hotkey_class(ruby, "HotKey")?.funcall("new", fields)
    }
}

/// `HotKeyState`, by the integer value of its variant (`src/lib.rs:63-71`),
/// which an instance of a subclass has too.
impl RubyValue for HotKeyState {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(
            &ruby,
            value,
            gem(&ruby)?.const_get::<_, RClass>("HotKeyState")?,
        )?;
        let index: u32 = value.funcall("to_i", ())?;
        [Self::Pressed, Self::Released]
            .into_iter()
            .find(|state| *state as u32 == index)
            .ok_or_else(|| {
                Error::new(
                    ruby.exception_type_error(),
                    format!("no HotKeyState has the integer value {index}"),
                )
            })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let name = match self {
            Self::Pressed => "Pressed",
            Self::Released => "Released",
        };
        gem(ruby)?
            .const_get::<_, RClass>("HotKeyState")?
            .const_get(name)
    }
}

/// `GlobalHotKeyEvent`, by its two fields (`src/lib.rs:74-81`).
impl RubyValue for GlobalHotKeyEvent {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(
            &ruby,
            value,
            gem(&ruby)?.const_get::<_, RClass>("GlobalHotKeyEvent")?,
        )?;
        Ok(Self {
            id: value.funcall("id", ())?,
            state: HotKeyState::from_ruby(value.funcall("state", ())?)?,
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let fields = (self.id, self.state.into_ruby(ruby)?);
        gem(ruby)?
            .const_get::<_, RClass>("GlobalHotKeyEvent")?
            .funcall("new", fields)
    }
}
