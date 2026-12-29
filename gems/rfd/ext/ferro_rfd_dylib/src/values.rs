// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The conversions, both ways, between rfd's values and the plain Ruby objects
//! that stand for them, for another gem's Rust
//! (`gems/rfd/docs/contributors/design.md`, "Values in another gem").
//!
//! A `FileHandle`, a level, a set of buttons, an answer, and a dialog are
//! objects of classes ferro-rfd writes in Ruby, so magnus knows no type record
//! for them, and each crosses by its parts (`parts.rs`), as ferro-rfd's
//! extension takes and answers them.

use ferro_rfd_core::capture;
use ferro_rfd_core::dialogs::{FileSettings, MessageSettings};
use magnus::{
    prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, RObject, Ruby, TryConvert, Value,
};
use rfd::{FileHandle, MessageButtons, MessageDialogResult, MessageLevel};

use crate::parts::{self, FileArgs, MessageArgs};
use crate::{gem, path_from_ruby, path_to_ruby, settle, Future};

/// A type of rfd's that a Ruby object of ferro-rfd's stands for.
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

/// The settings of a dialog, which rfd takes by value to show it.
///
/// `RubyValue::from_ruby` copies the settings of a Ruby dialog, which stays
/// usable, and raises the `IOError` of ferro-rfd's methods for one already used
/// up. `RubyValue::into_ruby` answers a dialog nothing has used.
pub trait Dialog: RubyValue {
    /// The settings of the Ruby dialog `value`, which this uses up, as rfd's
    /// terminal methods take `self`: a later call on it raises `IOError`, as
    /// "... consumed by `by`". A frozen dialog is not used up.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, and `IOError` for a dialog
    /// already used up.
    fn take(value: Value, by: &str) -> Result<Self, Error>;
}

/// The settings of an `AsyncFileDialog`.
#[derive(Clone, Debug, Default)]
pub struct AsyncFileSettings(pub FileSettings);

/// The settings of an `AsyncMessageDialog`.
#[derive(Clone, Debug, Default)]
pub struct AsyncMessageSettings(pub MessageSettings);

/// The class `name` of `Ferro::Rfd`.
fn class(ruby: &Ruby, name: &str) -> Result<RClass, Error> {
    gem(ruby)?.const_get(name)
}

/// Raises `TypeError` unless `value` is an instance of `Ferro::Rfd`'s class
/// `name`.
fn check(ruby: &Ruby, value: Value, name: &str) -> Result<(), Error> {
    let expected = class(ruby, name)?;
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

/// `FileHandle`, by its path, byte for byte on Unix (rfd
/// `src/file_handle/native.rs:8-10`).
impl RubyValue for FileHandle {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, "FileHandle")?;
        let path = path_from_ruby(&ruby, value.funcall("path", ())?)?;
        settle(&ruby, capture(|| Self::from(path)))
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let path = path_to_ruby(ruby, self.path())?;
        class(ruby, "FileHandle")?.funcall("from", (path,))
    }
}

/// `MessageLevel`, by its variant's name.
impl RubyValue for MessageLevel {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let name = class(&ruby, "MessageLevel")?.funcall("variant", (value,))?;
        parts::level(&ruby, name)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let name = parts::level_to_ruby(ruby, self)?;
        class(ruby, "MessageLevel")?.funcall("from_native", (name,))
    }
}

/// `MessageButtons`, by its variant and the labels it holds.
impl RubyValue for MessageButtons {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let buttons: RModule = gem(&ruby)?.const_get("MessageButtons")?;
        parts::buttons(&ruby, buttons.funcall("variant", (value,))?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let tuple = parts::buttons_to_ruby(ruby, &self)?;
        gem(ruby)?
            .const_get::<_, RModule>("MessageButtons")?
            .funcall("from_native", (tuple,))
    }
}

/// `MessageDialogResult`, by its variant and the label it holds.
impl RubyValue for MessageDialogResult {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let results: RModule = gem(&ruby)?.const_get("MessageDialogResult")?;
        parts::result_from_ruby(&ruby, results.funcall("to_native", (value,))?)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let tuple = parts::result_to_ruby(ruby, &self)?;
        gem(ruby)?
            .const_get::<_, RModule>("MessageDialogResult")?
            .funcall("from_native", (tuple,))
    }
}

/// Settings that the plain values of a Ruby dialog's `settings` make, and that
/// make those values.
trait Settings: Sized {
    /// The settings `values` holds.
    fn read(ruby: &Ruby, values: RArray) -> Result<Self, Error>;

    /// The values that hold these settings, each frozen.
    fn write(&self, ruby: &Ruby) -> Result<RArray, Error>;
}

impl Settings for FileSettings {
    fn read(ruby: &Ruby, values: RArray) -> Result<Self, Error> {
        parts::file_settings(ruby, FileArgs::try_convert(values.as_value())?)
    }

    fn write(&self, ruby: &Ruby) -> Result<RArray, Error> {
        parts::file_settings_to_ruby(ruby, self)
    }
}

impl Settings for MessageSettings {
    fn read(ruby: &Ruby, values: RArray) -> Result<Self, Error> {
        parts::message_settings(ruby, MessageArgs::try_convert(values.as_value())?)
    }

    fn write(&self, ruby: &Ruby) -> Result<RArray, Error> {
        parts::message_settings_to_ruby(ruby, self)
    }
}

impl Settings for AsyncFileSettings {
    fn read(ruby: &Ruby, values: RArray) -> Result<Self, Error> {
        FileSettings::read(ruby, values).map(Self)
    }

    fn write(&self, ruby: &Ruby) -> Result<RArray, Error> {
        self.0.write(ruby)
    }
}

impl Settings for AsyncMessageSettings {
    fn read(ruby: &Ruby, values: RArray) -> Result<Self, Error> {
        MessageSettings::read(ruby, values).map(Self)
    }

    fn write(&self, ruby: &Ruby) -> Result<RArray, Error> {
        self.0.write(ruby)
    }
}

/// The conversions of each dialog, through the private methods of its Ruby
/// class that ferro-rfd's own methods read its settings with.
macro_rules! dialogs {
    ($($settings:ty => $class:literal),+ $(,)?) => {$(
        impl RubyValue for $settings {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                let ruby = Ruby::get_with(value);
                check(&ruby, value, $class)?;
                value.funcall::<_, _, Value>("live!", ())?;
                Self::read(&ruby, value.funcall("settings", ())?)
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                let dialog: Value = class(ruby, $class)?.funcall("new", ())?;
                dialog.funcall::<_, _, Value>("keep", (self.write(ruby)?,))?;
                Ok(dialog)
            }
        }

        impl Dialog for $settings {
            fn take(value: Value, by: &str) -> Result<Self, Error> {
                let ruby = Ruby::get_with(value);
                check(&ruby, value, $class)?;
                value.funcall::<_, _, Value>("consume", (by,))?;
                Self::read(&ruby, value.funcall("settings", ())?)
            }
        }
    )+};
}

dialogs! {
    FileSettings => "FileDialog",
    AsyncFileSettings => "AsyncFileDialog",
    MessageSettings => "MessageDialog",
    AsyncMessageSettings => "AsyncMessageDialog",
}

/// Where a `Ferro::Rfd::Future` keeps the native future it holds
/// (`lib/ferro/rfd/future.rb`).
const HELD: &str = "@native";

impl Future {
    /// A `Ferro::Rfd::Future` that holds this future.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object.
    pub fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        class(ruby, "Future")?.funcall("new", (ruby.obj_wrap(self),))
    }

    /// Waits for `future`, a Ruby `Ferro::Rfd::Future`, and answers what
    /// rfd's future finished with, as `Future#value` does: it uses the Ruby
    /// object up, unless it is frozen, once it has the answer.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, `IOError` for a `Future`
    /// already used up, and what [`Future::answer`] raises.
    pub fn value_of(future: Value) -> Result<crate::future::Answer, Error> {
        let ruby = Ruby::get_with(future);
        check(&ruby, future, "Future")?;
        future.funcall::<_, _, Value>("wait", ())?;
        let held: Obj<Self> = RObject::try_convert(future)?.ivar_get(HELD)?;
        held.answer(&ruby)
    }
}
