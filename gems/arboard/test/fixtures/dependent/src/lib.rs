// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/dependent_extension.rb` builds. Ruby calls
//! `Init_dependent` when it loads it, which defines `FerroArboardDependent`
//! with magnus's code. Its functions take and make arboard's values as the
//! Ruby objects ferro-arboard gives its users, and use the clipboard, all
//! through ferro-arboard's library, so the extension imports arboard's code
//! from it by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;

use std::borrow::Cow;
use std::fmt::Debug;

use arboard::ImageData;
#[cfg(target_os = "linux")]
use arboard::LinuxClipboardKind;
use ferro_arboard_dylib::error::raised;
use ferro_arboard_dylib::ferro_arboard_core::failure::Failure;
use ferro_arboard_dylib::ferro_arboard_core::settings::{ClearSettings, GetSettings, SetSettings};
use ferro_arboard_dylib::{memory, parts, Builder, Clipboard, RubyValue};
use magnus::{function, prelude::*, typed_data::Obj, Error, RArray, RClass, RString, Ruby, Value};

/// `value` as arboard's `T`, and that as a Ruby object again.
fn through<T: RubyValue>(ruby: &Ruby, value: Value) -> Result<Value, Error> {
    T::from_ruby(value)?.into_ruby(ruby)
}

/// `value`, whose class in `Ferro::Arboard` is `name`, taken as arboard's
/// value and made again.
fn pass(ruby: &Ruby, name: String, value: Value) -> Result<Value, Error> {
    match name.as_str() {
        "ImageData" => through::<ImageData<'static>>(ruby, value),
        "Error" => through::<arboard::Error>(ruby, value),
        #[cfg(target_os = "linux")]
        "LinuxClipboardKind" => through::<LinuxClipboardKind>(ruby, value),
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// arboard's `Debug` text of the value `value` stands for.
fn text<T: RubyValue + Debug>(ruby: &Ruby, value: Value) -> Result<RString, Error> {
    memory::debug_str(ruby, &T::from_ruby(value)?)
}

/// What arboard's `Debug` writes for `value`, whose class in `Ferro::Arboard`
/// is `name`.
fn debug(ruby: &Ruby, name: String, value: Value) -> Result<RString, Error> {
    match name.as_str() {
        "ImageData" => text::<ImageData<'static>>(ruby, value),
        "Error" => text::<arboard::Error>(ruby, value),
        #[cfg(target_os = "linux")]
        "LinuxClipboardKind" => text::<LinuxClipboardKind>(ruby, value),
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// `builder`, of the class `name`, used up, and one with its clipboard and
/// its settings made again.
fn pass_builder(ruby: &Ruby, name: String, builder: Value) -> Result<Value, Error> {
    fn again<T: Builder>(ruby: &Ruby, builder: Value) -> Result<Value, Error> {
        let (clipboard, settings) = T::take(builder, "Test#pass")?;
        settings.into_ruby(ruby, clipboard)
    }
    match name.as_str() {
        "Get" => again::<GetSettings>(ruby, builder),
        "Set" => again::<SetSettings>(ruby, builder),
        "Clear" => again::<ClearSettings>(ruby, builder),
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// A clipboard this extension opened, as an instance of `class`.
fn open(ruby: &Ruby, class: RClass) -> Result<Obj<Clipboard>, Error> {
    Ok(ruby.obj_wrap_as(Clipboard::new(ruby)?, class))
}

/// What `get`, a Ruby `Get`, reads as text.
fn get_text(ruby: &Ruby, get: Value) -> Result<RString, Error> {
    let (clipboard, settings) = GetSettings::take(get, "Get#text")?;
    memory::utf8_str(ruby, &clipboard.get_text(ruby, settings)?)
}

/// What `get` reads as HTML.
fn get_html(ruby: &Ruby, get: Value) -> Result<RString, Error> {
    let (clipboard, settings) = GetSettings::take(get, "Get#html")?;
    memory::utf8_str(ruby, &clipboard.get_html(ruby, settings)?)
}

/// What `get` reads as an image.
fn get_image(ruby: &Ruby, get: Value) -> Result<Value, Error> {
    let (clipboard, settings) = GetSettings::take(get, "Get#image")?;
    clipboard.get_image(ruby, settings)?.into_ruby(ruby)
}

/// What `get` reads as a list of files.
fn get_file_list(ruby: &Ruby, get: Value) -> Result<RArray, Error> {
    let (clipboard, settings) = GetSettings::take(get, "Get#file_list")?;
    parts::paths_to_ruby(ruby, &clipboard.get_file_list(ruby, settings)?)
}

/// Writes `text` through `set`, a Ruby `Set`.
fn set_text(ruby: &Ruby, set: Value, text: Value) -> Result<(), Error> {
    SetSettings::check(set)?;
    let text = memory::owned_text(ruby, RString::try_convert(text)?)?;
    let (clipboard, settings) = SetSettings::take(set, "Set#text")?;
    clipboard.set_text(ruby, settings, text)
}

/// Writes `html` through `set`, with `alt_text`.
fn set_html(ruby: &Ruby, set: Value, html: Value, alt_text: Value) -> Result<(), Error> {
    SetSettings::check(set)?;
    let html = memory::owned_text(ruby, RString::try_convert(html)?)?;
    let alt_text = Option::<RString>::try_convert(alt_text)?
        .map(|text| memory::owned_text(ruby, text))
        .transpose()?;
    let (clipboard, settings) = SetSettings::take(set, "Set#html")?;
    clipboard.set_html(ruby, settings, html, alt_text)
}

/// Writes `image` through `set`.
fn set_image(ruby: &Ruby, set: Value, image: Value) -> Result<(), Error> {
    SetSettings::check(set)?;
    let image = ImageData::from_ruby(image)?;
    let (clipboard, settings) = SetSettings::take(set, "Set#image")?;
    clipboard.set_image(ruby, settings, image)
}

/// Writes the list of files `paths` through `set`.
fn set_file_list(ruby: &Ruby, set: Value, paths: Value) -> Result<(), Error> {
    SetSettings::check(set)?;
    let paths = parts::paths(ruby, RArray::try_convert(paths)?)?;
    let (clipboard, settings) = SetSettings::take(set, "Set#file_list")?;
    clipboard.set_file_list(ruby, settings, paths)
}

/// Clears the clipboard through `clear`, a Ruby `Clear`.
fn clear(ruby: &Ruby, clear: Value) -> Result<(), Error> {
    let (clipboard, settings) = ClearSettings::take(clear, "Clear#default")?;
    clipboard.clear(ruby, settings)
}

/// Clears `selection`, a Ruby `LinuxClipboardKind`, through `clear`.
#[cfg(target_os = "linux")]
fn clear_selection(ruby: &Ruby, clear: Value, selection: Value) -> Result<(), Error> {
    ClearSettings::check(clear)?;
    let selection = Some(LinuxClipboardKind::from_ruby(selection)?);
    let (clipboard, _) = ClearSettings::take(clear, "ClearExtLinux#clipboard")?;
    clipboard.clear(ruby, ClearSettings { selection })
}

/// An image this extension made: a red pixel and a green one.
fn made_image(ruby: &Ruby) -> Result<Value, Error> {
    ImageData {
        width: 2,
        height: 1,
        bytes: Cow::Owned(vec![255, 0, 0, 255, 0, 255, 0, 255]),
    }
    .into_ruby(ruby)
}

/// Fails with arboard's error `name`, as a call into arboard fails.
fn fail(ruby: &Ruby, name: String) -> Result<(), Error> {
    let error = match name.as_str() {
        "ContentNotAvailable" => arboard::Error::ContentNotAvailable,
        "ClipboardNotSupported" => arboard::Error::ClipboardNotSupported,
        "ClipboardOccupied" => arboard::Error::ClipboardOccupied,
        "ConversionFailure" => arboard::Error::ConversionFailure,
        _ => arboard::Error::Unknown { description: name },
    };
    Err(raised(ruby, &Failure::Arboard(error)))
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    // SAFETY: Ruby asks a Ractor-safe extension to share no unshareable object
    // between Ractors and to be thread-safe (doc/extension.rdoc:2207-2286 at
    // Ruby v4.0.1). This crate has no static, and each function touches only
    // its arguments, through ferro-arboard's library, which is Ractor-safe.
    unsafe {
        rb_sys::rb_ext_ractor_safe(true);
    }

    let module = ruby.define_module("FerroArboardDependent")?;
    module.define_singleton_method("pass", function!(pass, 2))?;
    module.define_singleton_method("debug", function!(debug, 2))?;
    module.define_singleton_method("pass_builder", function!(pass_builder, 2))?;
    module.define_singleton_method("open", function!(open, 1))?;
    module.define_singleton_method("get_text", function!(get_text, 1))?;
    module.define_singleton_method("get_html", function!(get_html, 1))?;
    module.define_singleton_method("get_image", function!(get_image, 1))?;
    module.define_singleton_method("get_file_list", function!(get_file_list, 1))?;
    module.define_singleton_method("set_text", function!(set_text, 2))?;
    module.define_singleton_method("set_html", function!(set_html, 3))?;
    module.define_singleton_method("set_image", function!(set_image, 2))?;
    module.define_singleton_method("set_file_list", function!(set_file_list, 2))?;
    module.define_singleton_method("clear", function!(clear, 1))?;
    #[cfg(target_os = "linux")]
    module.define_singleton_method("clear_selection", function!(clear_selection, 2))?;
    module.define_singleton_method("made_image", function!(made_image, 0))?;
    module.define_singleton_method("fail", function!(fail, 1))?;
    Ok(())
}
