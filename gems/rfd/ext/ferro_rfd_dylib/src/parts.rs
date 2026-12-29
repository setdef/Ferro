// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The parts of rfd's values as plain Ruby ones, which ferro-rfd's Ruby and
//! its native layer hand each other.
//!
//! They are a dialog's settings, a level's name, a set of buttons, and an
//! answer (`gems/rfd/docs/contributors/design.md`, "Ruby above, Rust below").
//!
//! A file dialog's settings are `[filters, directory, file_name, title,
//! parent, can_create_directories, show_hidden_files, format_label]`, and a
//! message dialog's `[level, title, description, buttons, parent]`, each `nil`
//! where the Ruby builder's setter never ran, so rfd's default stays.

use std::path::PathBuf;

use ferro_rfd_core::dialogs::{labels, FileSettings, MessageSettings, Picked};
use magnus::{value::ReprValue, Error, RArray, RString, Ruby, Symbol, Value};
use rfd::{MessageButtons, MessageDialogResult, MessageLevel};

use crate::{handles, memory, path_from_ruby, path_to_ruby};

/// A parent's window and display, as `Native.parent` answers them.
pub type ParentPair = (Option<Value>, Option<Value>);

/// A file dialog's settings as the Ruby builder passes them.
pub type FileArgs = (
    RArray,
    Option<Value>,
    Option<RString>,
    Option<RString>,
    Option<ParentPair>,
    Option<bool>,
    Option<bool>,
    Option<RString>,
);

/// A message dialog's settings as the Ruby builder passes them.
pub type MessageArgs = (
    Symbol,
    Option<RString>,
    Option<RString>,
    RArray,
    Option<ParentPair>,
);

/// The text of the optional String `text`, owned by Rust.
fn optional_text(ruby: &Ruby, text: Option<RString>) -> Result<Option<String>, Error> {
    text.map(|text| memory::owned_text(ruby, text)).transpose()
}

/// The text of the String at `index` of `tuple`, owned by Rust.
fn text_at(ruby: &Ruby, tuple: RArray, index: isize) -> Result<String, Error> {
    memory::owned_text(ruby, tuple.entry::<RString>(index)?)
}

/// `position` as the index type magnus's `entry` takes.
fn index(position: usize) -> isize {
    isize::try_from(position).unwrap_or(isize::MAX)
}

/// The filters a Ruby builder kept, each its name and extensions, owned by
/// Rust.
fn filters(ruby: &Ruby, list: RArray) -> Result<Vec<(String, Vec<String>)>, Error> {
    let mut filters = memory::list(ruby, list.len())?;
    for position in 0..list.len() {
        let filter = list.entry::<RArray>(index(position))?;
        let name = text_at(ruby, filter, 0)?;
        let extensions: RArray = filter.entry(1)?;
        let mut owned = memory::list(ruby, extensions.len())?;
        for at in 0..extensions.len() {
            owned.push(text_at(ruby, extensions, index(at))?);
        }
        filters.push((name, owned));
    }
    Ok(filters)
}

/// The settings of a file dialog.
///
/// # Errors
///
/// What Ruby's conversions raise for a value that is no setting.
pub fn file_settings(ruby: &Ruby, args: FileArgs) -> Result<FileSettings, Error> {
    let (
        filters_list,
        directory,
        file_name,
        title,
        parent,
        can_create_directories,
        show_hidden_files,
        format_label,
    ) = args;
    Ok(FileSettings {
        filters: filters(ruby, filters_list)?,
        directory: directory
            .map(|directory| path_from_ruby(ruby, directory))
            .transpose()?,
        file_name: optional_text(ruby, file_name)?,
        title: optional_text(ruby, title)?,
        parent: parent.map(handles::parent).transpose()?,
        can_create_directories,
        show_hidden_files,
        format_label: optional_text(ruby, format_label)?,
    })
}

/// `value` as Ruby holds it, or `nil`.
fn or_nil<T>(
    ruby: &Ruby,
    value: Option<T>,
    write: impl FnOnce(T) -> Result<Value, Error>,
) -> Result<Value, Error> {
    value.map_or_else(|| Ok(ruby.qnil().as_value()), write)
}

/// A frozen String of `text`.
fn text_to_ruby(ruby: &Ruby, text: &str) -> Result<Value, Error> {
    let text = memory::utf8_str(ruby, text)?;
    text.freeze();
    Ok(text.as_value())
}

/// A frozen Array of what `write` makes of each of `items`.
fn list_to_ruby<T>(
    ruby: &Ruby,
    items: &[T],
    write: impl Fn(&T) -> Result<Value, Error>,
) -> Result<Value, Error> {
    let list = memory::array(ruby, &[])?;
    for item in items {
        list.push(write(item)?)?;
    }
    list.freeze();
    Ok(list.as_value())
}

/// `true` or `false`, or `nil` where the setting is unset.
fn bool_to_ruby(ruby: &Ruby, value: Option<bool>) -> Value {
    match value {
        Some(true) => ruby.qtrue().as_value(),
        Some(false) => ruby.qfalse().as_value(),
        None => ruby.qnil().as_value(),
    }
}

/// The Array that [`file_settings`] reads these settings from.
///
/// # Errors
///
/// An exception raised as Ruby makes the values.
pub fn file_settings_to_ruby(ruby: &Ruby, settings: &FileSettings) -> Result<RArray, Error> {
    let text =
        |text: &Option<String>| or_nil(ruby, text.as_deref(), |text| text_to_ruby(ruby, text));
    let filters = list_to_ruby(ruby, &settings.filters, |(name, extensions)| {
        let extensions = list_to_ruby(ruby, extensions, |each| text_to_ruby(ruby, each))?;
        let filter = memory::array(ruby, &[text_to_ruby(ruby, name)?, extensions])?;
        filter.freeze();
        Ok(filter.as_value())
    })?;
    let values = [
        filters,
        or_nil(ruby, settings.directory.as_deref(), |path| {
            path_to_ruby(ruby, path).map(ReprValue::as_value)
        })?,
        text(&settings.file_name)?,
        text(&settings.title)?,
        or_nil(ruby, settings.parent, |parent| handles::pair(ruby, parent))?,
        bool_to_ruby(ruby, settings.can_create_directories),
        bool_to_ruby(ruby, settings.show_hidden_files),
        text(&settings.format_label)?,
    ];
    memory::array(ruby, &values)
}

/// The path, Array of paths, or `nil` a sync file dialog answers.
///
/// # Errors
///
/// An exception raised as Ruby makes the value.
pub fn picked_to_ruby(ruby: &Ruby, picked: Picked) -> Result<Value, Error> {
    Ok(match picked {
        Picked::One(None) | Picked::Many(None) => ruby.qnil().as_value(),
        Picked::One(Some(path)) => path_to_ruby(ruby, &path)?.as_value(),
        Picked::Many(Some(paths)) => {
            memory::path_array(ruby, paths.iter().map(PathBuf::as_path))?.as_value()
        }
    })
}

/// The level `name` names (rfd `src/message_dialog.rs:153-159`).
///
/// # Errors
///
/// `ArgumentError` for a name no level has.
pub fn level(ruby: &Ruby, name: Symbol) -> Result<MessageLevel, Error> {
    match name.name()?.as_ref() {
        "Info" => Ok(MessageLevel::Info),
        "Warning" => Ok(MessageLevel::Warning),
        "Error" => Ok(MessageLevel::Error),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("unknown MessageLevel {other}"),
        )),
    }
}

/// The buttons a tagged Array names: `[:Ok]`, or `[:OkCustom, ok_text]`
/// and the like (rfd `src/message_dialog.rs:161-177`).
///
/// # Errors
///
/// `ArgumentError` for a name no set has, and `TypeError` for a label that is no
/// String.
pub fn buttons(ruby: &Ruby, tuple: RArray) -> Result<MessageButtons, Error> {
    let tag: Symbol = tuple.entry(0)?;
    let text = |at| text_at(ruby, tuple, at);
    match tag.name()?.as_ref() {
        "Ok" => Ok(MessageButtons::Ok),
        "OkCancel" => Ok(MessageButtons::OkCancel),
        "YesNo" => Ok(MessageButtons::YesNo),
        "YesNoCancel" => Ok(MessageButtons::YesNoCancel),
        "OkCustom" => Ok(MessageButtons::OkCustom(text(1)?)),
        "OkCancelCustom" => Ok(MessageButtons::OkCancelCustom(text(1)?, text(2)?)),
        "YesNoCancelCustom" => Ok(MessageButtons::YesNoCancelCustom(
            text(1)?,
            text(2)?,
            text(3)?,
        )),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("unknown MessageButtons {other}"),
        )),
    }
}

/// The settings of a message dialog.
///
/// # Errors
///
/// As [`file_settings`].
pub fn message_settings(ruby: &Ruby, args: MessageArgs) -> Result<MessageSettings, Error> {
    let (level_name, title, description, buttons_tuple, parent) = args;
    let buttons = buttons(ruby, buttons_tuple)?;
    Ok(MessageSettings {
        level: level(ruby, level_name)?,
        title: optional_text(ruby, title)?,
        description: optional_text(ruby, description)?,
        buttons,
        parent: parent.map(handles::parent).transpose()?,
    })
}

/// The Array that [`message_settings`] reads these settings from.
///
/// # Errors
///
/// An exception raised as Ruby makes the values.
pub fn message_settings_to_ruby(ruby: &Ruby, settings: &MessageSettings) -> Result<RArray, Error> {
    let text =
        |text: &Option<String>| or_nil(ruby, text.as_deref(), |text| text_to_ruby(ruby, text));
    let values = [
        level_to_ruby(ruby, settings.level)?.as_value(),
        text(&settings.title)?,
        text(&settings.description)?,
        buttons_to_ruby(ruby, &settings.buttons)?.as_value(),
        or_nil(ruby, settings.parent, |parent| handles::pair(ruby, parent))?,
    ];
    memory::array(ruby, &values)
}

/// The name that [`level`] reads `level` from.
///
/// # Errors
///
/// An exception raised as Ruby makes the Symbol.
pub fn level_to_ruby(ruby: &Ruby, level: MessageLevel) -> Result<Symbol, Error> {
    let name = match level {
        MessageLevel::Info => "Info",
        MessageLevel::Warning => "Warning",
        MessageLevel::Error => "Error",
    };
    memory::symbol(ruby, name)
}

/// The tagged Array that [`buttons`] reads `buttons` from, with each label
/// frozen.
///
/// # Errors
///
/// An exception raised as Ruby makes the Array.
pub fn buttons_to_ruby(ruby: &Ruby, buttons: &MessageButtons) -> Result<RArray, Error> {
    let name = match buttons {
        MessageButtons::Ok => "Ok",
        MessageButtons::OkCancel => "OkCancel",
        MessageButtons::YesNo => "YesNo",
        MessageButtons::YesNoCancel => "YesNoCancel",
        MessageButtons::OkCustom(_) => "OkCustom",
        MessageButtons::OkCancelCustom(..) => "OkCancelCustom",
        MessageButtons::YesNoCancelCustom(..) => "YesNoCancelCustom",
    };
    let tuple = memory::array(ruby, &[memory::symbol(ruby, name)?.as_value()])?;
    for label in labels(buttons) {
        tuple.push(text_to_ruby(ruby, label)?)?;
    }
    Ok(tuple)
}

/// The result a tagged Array names: `[:Yes]`, or `[:Custom, text]`
/// (rfd `src/message_dialog.rs:179-187`).
///
/// # Errors
///
/// `ArgumentError` for a name no answer has, and `TypeError` for a label that is
/// no String.
pub fn result_from_ruby(ruby: &Ruby, tuple: RArray) -> Result<MessageDialogResult, Error> {
    let tag: Symbol = tuple.entry(0)?;
    match tag.name()?.as_ref() {
        "Yes" => Ok(MessageDialogResult::Yes),
        "No" => Ok(MessageDialogResult::No),
        "Ok" => Ok(MessageDialogResult::Ok),
        "Cancel" => Ok(MessageDialogResult::Cancel),
        "Custom" => Ok(MessageDialogResult::Custom(text_at(ruby, tuple, 1)?)),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("unknown MessageDialogResult {other}"),
        )),
    }
}

/// A result as Ruby rebuilds it: `[:Yes]`, or `[:Custom, text]` (rfd
/// `src/message_dialog.rs:179-187`).
///
/// # Errors
///
/// An exception raised as Ruby makes the Array.
pub fn result_to_ruby(ruby: &Ruby, result: &MessageDialogResult) -> Result<RArray, Error> {
    let (name, label) = match result {
        MessageDialogResult::Yes => ("Yes", None),
        MessageDialogResult::No => ("No", None),
        MessageDialogResult::Ok => ("Ok", None),
        MessageDialogResult::Cancel => ("Cancel", None),
        MessageDialogResult::Custom(text) => ("Custom", Some(text)),
    };
    let tag = memory::symbol(ruby, name)?.as_value();
    match label {
        None => memory::array(ruby, &[tag]),
        Some(text) => {
            let text = memory::utf8_str(ruby, text)?;
            memory::array(ruby, &[tag, text.as_value()])
        }
    }
}
