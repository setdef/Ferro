// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The conversions, both ways, between arboard's values and the plain Ruby
//! objects that stand for them, for another gem's Rust
//! (`gems/arboard/docs/contributors/design.md`, "Values in another gem").
//!
//! An `ImageData`, a `LinuxClipboardKind`, an error, and a builder are objects
//! of classes ferro-arboard writes in Ruby, so magnus knows no type record for
//! them, and each crosses by its fields.

use std::borrow::Cow;

use ferro_arboard_core::failure::Failure;
use ferro_arboard_core::settings::{ClearSettings, GetSettings, SetSettings};
use magnus::{
    prelude::*, typed_data::Obj, value::ReprValue, Error, RClass, RObject, RString, Ruby, Symbol,
    TryConvert, Value,
};

use crate::error::{base_error, exception, gem};
use crate::parts::{self, SetArgs};
use crate::{memory, Clipboard};

/// A type of arboard's that a Ruby object of ferro-arboard's stands for.
pub trait RubyValue: Sized {
    /// The crate's value that `value` stands for, with every field `value`
    /// has. An instance of a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, worded as Ruby words a
    /// wrong argument's, and `NoMemoryError` where memory runs out.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`, with every field `self` has.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// The settings of a Ruby `Get`, `Set`, or `Clear`, which crosses as its
/// clipboard and these.
///
/// arboard's builders have no `Clone`, so taking one uses it up. A function
/// that takes a `Set` and what it writes calls [`Builder::check`], converts
/// what it writes, and then calls [`Builder::take`], so that a used `Set`
/// raises `IOError` whatever else the caller passed, and an argument it
/// refuses leaves the `Set` usable, as ferro-arboard's methods have it.
pub trait Builder: Sized {
    /// Refuses a value that is no such builder, or one already used up.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, and `IOError` for a builder
    /// already used up.
    fn check(value: Value) -> Result<(), Error>;

    /// The clipboard and the settings of the Ruby builder `value`, which this
    /// uses up, as arboard's terminal methods take `self`: a later call on it
    /// raises `IOError`, as "... consumed by `by`".
    ///
    /// # Errors
    ///
    /// As [`Builder::check`], and `FrozenError` for a frozen builder, which
    /// can't be marked used up.
    fn take(value: Value, by: &str) -> Result<(Obj<Clipboard>, Self), Error>;

    /// A new Ruby builder over `clipboard` with these settings.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object.
    fn into_ruby(self, ruby: &Ruby, clipboard: Obj<Clipboard>) -> Result<Value, Error>;
}

/// The class `name` of `Ferro::Arboard`.
fn class(ruby: &Ruby, name: &str) -> Result<RClass, Error> {
    gem(ruby)?.const_get(name)
}

/// Raises `TypeError` unless `value` is an instance of `Ferro::Arboard`'s
/// class `name`.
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

/// `ImageData`, by its size and a copy of its bytes (arboard
/// `src/common.rs:126-131`).
impl RubyValue for arboard::ImageData<'static> {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, "ImageData")?;
        let bytes: RString = value.funcall("bytes", ())?;
        Ok(Self {
            width: value.funcall("width", ())?,
            height: value.funcall("height", ())?,
            bytes: Cow::Owned(memory::owned_bytes(&ruby, bytes)?),
        })
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        let bytes = memory::binary_str(ruby, &self.bytes)?;
        // Ruby's class keeps a frozen binary String as it is, and copies any
        // other.
        bytes.freeze();
        class(ruby, "ImageData")?.funcall("new", (self.width, self.height, bytes))
    }
}

/// `LinuxClipboardKind`, by its variant's name.
#[cfg(all(
    unix,
    not(any(target_os = "macos", target_os = "android", target_os = "emscripten"))
))]
impl RubyValue for arboard::LinuxClipboardKind {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        let name = class(&ruby, "LinuxClipboardKind")?.funcall("variant", (value,))?;
        parts::kind(&ruby, name)
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        class(ruby, "LinuxClipboardKind")?.const_get(parts::kind_name(self))
    }
}

/// `Error`, by its variant's class, and an `Unknown`'s description (arboard
/// `src/common.rs:20-55`).
impl RubyValue for arboard::Error {
    fn from_ruby(value: Value) -> Result<Self, Error> {
        let ruby = Ruby::get_with(value);
        check(&ruby, value, "Error")?;
        let base = base_error(&ruby)?;
        let is = |variant: &str| -> Result<bool, Error> {
            Ok(value.is_kind_of(base.const_get::<_, RClass>(variant)?))
        };
        if is("ContentNotAvailable")? {
            Ok(Self::ContentNotAvailable)
        } else if is("ClipboardNotSupported")? {
            Ok(Self::ClipboardNotSupported)
        } else if is("ClipboardOccupied")? {
            Ok(Self::ClipboardOccupied)
        } else if is("ConversionFailure")? {
            Ok(Self::ConversionFailure)
        } else if is("Unknown")? {
            let description = memory::owned_text(&ruby, value.funcall("description", ())?)?;
            Ok(Self::Unknown { description })
        } else {
            Err(Error::new(
                ruby.exception_type_error(),
                format!("{} is no variant of arboard's Error", value.class()),
            ))
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        exception(ruby, &Failure::Arboard(self)).map(ReprValue::as_value)
    }
}

/// Where a Ruby builder keeps the clipboard it holds
/// (`lib/ferro/arboard/get.rb`, `set.rb`, and `clear.rb`).
const HELD: &str = "@clipboard";

/// Refuses `value` unless it is a builder of the class `name` that nothing has
/// used up.
fn check_builder(value: Value, name: &str) -> Result<(), Error> {
    check(&Ruby::get_with(value), value, name)?;
    value.funcall::<_, _, Value>("live!", ())?;
    Ok(())
}

/// Uses the builder `value` up, and answers its clipboard and its settings as
/// Ruby has them.
fn use_up<T: TryConvert>(value: Value, name: &str, by: &str) -> Result<(Obj<Clipboard>, T), Error> {
    check(&Ruby::get_with(value), value, name)?;
    value.funcall::<_, _, Value>("consume", (by,))?;
    let clipboard = RObject::try_convert(value)?.ivar_get(HELD)?;
    Ok((clipboard, value.funcall("settings", ())?))
}

impl Builder for GetSettings {
    fn check(value: Value) -> Result<(), Error> {
        check_builder(value, "Get")
    }

    fn take(value: Value, by: &str) -> Result<(Obj<Clipboard>, Self), Error> {
        let (clipboard, selection) = use_up::<Option<Symbol>>(value, "Get", by)?;
        let settings = parts::get_settings(&Ruby::get_with(value), selection)?;
        Ok((clipboard, settings))
    }

    fn into_ruby(self, ruby: &Ruby, clipboard: Obj<Clipboard>) -> Result<Value, Error> {
        let get: Value = class(ruby, "Get")?.funcall("new", (clipboard,))?;
        get.funcall::<_, _, Value>("keep", (parts::get_settings_to_ruby(ruby, self)?,))?;
        Ok(get)
    }
}

impl Builder for SetSettings {
    fn check(value: Value) -> Result<(), Error> {
        check_builder(value, "Set")
    }

    fn take(value: Value, by: &str) -> Result<(Obj<Clipboard>, Self), Error> {
        let (clipboard, args) = use_up::<SetArgs>(value, "Set", by)?;
        let settings = parts::set_settings(&Ruby::get_with(value), args)?;
        Ok((clipboard, settings))
    }

    fn into_ruby(self, ruby: &Ruby, clipboard: Obj<Clipboard>) -> Result<Value, Error> {
        let set: Value = class(ruby, "Set")?.funcall("new", (clipboard,))?;
        set.funcall::<_, _, Value>("keep", parts::set_settings_to_ruby(ruby, self)?)?;
        Ok(set)
    }
}

/// A Ruby `Clear` holds no settings: a selection is an argument of its
/// terminal method, as it is in arboard (`src/platform/linux/mod.rs:452-456`).
impl Builder for ClearSettings {
    fn check(value: Value) -> Result<(), Error> {
        check_builder(value, "Clear")
    }

    fn take(value: Value, by: &str) -> Result<(Obj<Clipboard>, Self), Error> {
        let (clipboard, _) = use_up::<Value>(value, "Clear", by)?;
        Ok((clipboard, Self::default()))
    }

    fn into_ruby(self, ruby: &Ruby, clipboard: Obj<Clipboard>) -> Result<Value, Error> {
        class(ruby, "Clear")?.funcall("new", (clipboard,))
    }
}
