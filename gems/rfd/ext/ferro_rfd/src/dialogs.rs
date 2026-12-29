// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! rfd's four builders, replayed from the settings a Ruby builder kept
//! (`gems/rfd/docs/contributors/design.md`, "Replay"), and their terminal calls.
//!
//! A file dialog's settings arrive as `[filters, directory, file_name,
//! title, parent, can_create_directories, show_hidden_files,
//! format_label]`, and a message dialog's as
//! `[level, title, description, buttons, parent]`, each `nil` where the
//! Ruby builder's setter never ran, so rfd's default stays.

use std::path::PathBuf;

use ferro_raw_window_handle_dylib::ferro_raw_window_handle_core::Refusal;
use ferro_raw_window_handle_dylib::refused;
use ferro_rfd_core::dialogs::{
    async_file_dialog_of, async_message_dialog_of, async_message_launch, file_dialog_of,
    filter_panic, labels, message_dialog_of, path_panic, start, text_panic, FileOp, FileSettings,
    MessageSettings, Picked,
};
use ferro_rfd_core::future::{Output, Pending};
use ferro_rfd_core::handles::{with_parent, Parent, ParentSpec};
use ferro_rfd_core::{capture, panic_of, platform, Panic};
use magnus::{prelude::*, Error, RArray, RString, Ruby, Symbol, Value};
use rfd::{MessageButtons, MessageDialogResult, MessageLevel};

use crate::future::Future;
use crate::{gvl, handles, memory, path_from_ruby, path_to_ruby, settle};

type ParentPair = (Option<Value>, Option<Value>);

/// A file dialog's settings as the Ruby builder passes them.
type FileArgs = (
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
type MessageArgs = (
    Symbol,
    Option<RString>,
    Option<RString>,
    RArray,
    Option<ParentPair>,
);

/// The `ArgumentError` for a filter rfd would panic on here, if any. Only
/// the portal backend panics; elsewhere rfd passes the NUL byte on, and so
/// does the gem (the error rule in `docs/contributors/design/translation.md` refuses
/// only what the crate panics on).
fn refuse_filter(ruby: &Ruby, filter: &(String, Vec<String>)) -> Result<(), Error> {
    if !platform::PORTAL {
        return Ok(());
    }
    filter_panic(&filter.0, &filter.1).map_or(Ok(()), |message| {
        Err(Error::new(ruby.exception_arg_error(), message))
    })
}

/// The `ArgumentError` for a text rfd would panic on here, if any. Only the
/// GTK3 backend panics; the portal passes text to zenity as arguments, and
/// GTK4's glib checks for a NUL byte only with debug assertions on (glib
/// 0.22.11 `src/gstring.rs:1950-1955`), which a release build lacks.
fn refuse_text(ruby: &Ruby, text: &[u8]) -> Result<(), Error> {
    if !platform::GTK3 {
        return Ok(());
    }
    text_panic(text).map_or(Ok(()), |message| {
        Err(Error::new(ruby.exception_arg_error(), message))
    })
}

/// The `ArgumentError` for a directory and file name rfd's GTK4 backend
/// would panic on in `op`, if any. `save_file` asks `Path::exists` of the
/// joined path first, which is false for one with a NUL byte, and passes
/// the name alone (`gtk4.rs:171-184`), so only the pick dialogs panic. An
/// empty directory is no directory, as rfd's `set_directory` clears it
/// (`src/file_dialog.rs:64-76`).
fn refuse_path(ruby: &Ruby, op: FileOp, settings: &FileSettings) -> Result<(), Error> {
    if !platform::GTK4 || op == FileOp::SaveFile {
        return Ok(());
    }
    let directory = settings
        .directory
        .as_deref()
        .filter(|directory| !directory.as_os_str().is_empty());
    match (directory, settings.file_name.as_deref()) {
        (Some(directory), Some(file_name)) => path_panic(directory, file_name)
            .map_or(Ok(()), |message| {
                Err(Error::new(ruby.exception_arg_error(), message))
            }),
        _ => Ok(()),
    }
}

/// `Native.check_string`: refuses text no Rust `String` can hold, as
/// `memory::owned_text` refuses it when the dialog replays the text into
/// rfd's `impl Into<String>` arguments, with the same `EncodingError`, so
/// a setter refuses it before a terminal method uses the dialog up. It
/// copies nothing.
pub fn check_string(ruby: &Ruby, text: RString) -> Result<(), Error> {
    memory::check_text(ruby, text)
}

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

fn file_settings(ruby: &Ruby, args: FileArgs) -> Result<FileSettings, Error> {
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

/// Refuses settings rfd would panic on in a file dialog's terminal call,
/// `op`: a filter the portal cannot convert, a title GTK3 cannot, a
/// directory and file name GTK4 cannot (`refuse_path`), and a parent
/// (`handles::refuse_parent`). rfd's setters take them, and its `Debug`
/// shows them, so the refusal waits for the terminal call, as rfd's panic
/// does (`gems/rfd/docs/contributors/design.md`, "Inputs rfd is known to
/// panic on").
fn refuse_file(ruby: &Ruby, op: FileOp, settings: &FileSettings) -> Result<(), Error> {
    for filter in &settings.filters {
        refuse_filter(ruby, filter)?;
    }
    if let Some(title) = &settings.title {
        refuse_text(ruby, title.as_bytes())?;
    }
    refuse_path(ruby, op, settings)?;
    settings
        .parent
        .as_ref()
        .map_or(Ok(()), |parent| handles::refuse_parent(ruby, parent, true))
}

/// The value of a job `handles::with_parent` ran, or the exception for
/// its refusal or panic, made now that the job is done.
fn finish<T>(ruby: &Ruby, outcome: Result<Result<T, Refusal>, Panic>) -> Result<T, Error> {
    settle(ruby, outcome)?.map_err(|refusal| refused(ruby, refusal))
}

/// Runs `job` with `parent`, for a `debug` text: with the GVL released
/// only when the parent looks a window up, which may wait for the main
/// thread (`gems/rfd/docs/contributors/design.md`, "`AppKit` windows by number").
fn describe<T: Send>(
    ruby: &Ruby,
    parent: Option<ParentSpec>,
    job: impl FnOnce(Option<&Parent>) -> T + Send,
) -> Result<T, Error> {
    let outcome = if parent.is_some_and(|parent| parent.needs_main_thread()) {
        gvl::without_gvl(ruby, || with_parent(parent, job))?
            .unwrap_or_else(|payload| Err(panic_of(&payload)))
    } else {
        with_parent(parent, job)
    };
    finish(ruby, outcome)
}

/// `Native.file_dialog_debug`: rfd's `Debug` of the `FileDialog`
/// (`docs/contributors/design/translation.md`, the `Debug` row).
pub fn file_dialog_debug(ruby: &Ruby, args: FileArgs) -> Result<RString, Error> {
    let settings = file_settings(ruby, args)?;
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| file_dialog_of(settings, parent))?;
    crate::debug_text(ruby, &dialog)
}

/// `Native.async_file_dialog_debug`: rfd's `Debug` of the
/// `AsyncFileDialog`.
pub fn async_file_dialog_debug(ruby: &Ruby, args: FileArgs) -> Result<RString, Error> {
    let settings = file_settings(ruby, args)?;
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| {
        async_file_dialog_of(settings, parent)
    })?;
    crate::debug_text(ruby, &dialog)
}

/// The call `name` names, or the `ArgumentError` for one this
/// platform's rfd lacks (`pick_file_or_folder` and
/// `pick_files_or_folders` exist only on macOS, rfd
/// `src/file_dialog.rs:164-178`).
fn file_op(ruby: &Ruby, name: Symbol) -> Result<FileOp, Error> {
    let name = name.name()?;
    match name.as_ref() {
        "pick_file" => Ok(FileOp::PickFile),
        "pick_files" => Ok(FileOp::PickFiles),
        "pick_folder" => Ok(FileOp::PickFolder),
        "pick_folders" => Ok(FileOp::PickFolders),
        "save_file" => Ok(FileOp::SaveFile),
        #[cfg(target_os = "macos")]
        "pick_file_or_folder" => Ok(FileOp::PickFileOrFolder),
        #[cfg(target_os = "macos")]
        "pick_files_or_folders" => Ok(FileOp::PickFilesOrFolders),
        #[cfg(not(target_os = "macos"))]
        "pick_file_or_folder" | "pick_files_or_folders" => Err(Error::new(
            ruby.exception_arg_error(),
            format!("{name} is not available on this platform"),
        )),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("unknown file dialog call {other}"),
        )),
    }
}

/// The path, Array of paths, or `nil` a sync file dialog answers.
fn picked_to_ruby(ruby: &Ruby, picked: Picked) -> Result<Value, Error> {
    Ok(match picked {
        Picked::One(None) | Picked::Many(None) => ruby.qnil().as_value(),
        Picked::One(Some(path)) => path_to_ruby(ruby, &path)?.as_value(),
        Picked::Many(Some(paths)) => {
            memory::path_array(ruby, paths.iter().map(PathBuf::as_path))?.as_value()
        }
    })
}

/// The `ThreadError` for a call rfd would panic on from this thread, if
/// any, with rfd's panic text, raised before rfd's side effects: a call
/// made from the wrong thread raises Ruby's class for it, as a caught
/// panic of rfd's for the same call does (`crate::panic_error`;
/// `platform.rs`; the error rule in
/// `docs/contributors/design/translation.md`).
fn refuse(ruby: &Ruby, refusal: Option<&'static str>) -> Result<(), Error> {
    refusal.map_or(Ok(()), |message| {
        Err(Error::new(ruby.exception_thread_error(), message))
    })
}

/// Runs a sync dialog with `parent`, with the GVL released
/// (`gems/rfd/docs/contributors/design.md`, "The GVL").
fn show<T: Send>(
    ruby: &Ruby,
    parent: Option<ParentSpec>,
    dialog: impl FnOnce(Option<&Parent>) -> T + Send,
) -> Result<T, Error> {
    refuse(ruby, platform::refuse_sync())?;
    let outcome = gvl::without_gvl(ruby, || with_parent(parent, dialog))?;
    finish(
        ruby,
        outcome.unwrap_or_else(|payload| Err(panic_of(&payload))),
    )
}

/// `Native.file_dialog`: a sync file dialog's terminal call, returning a
/// path String, an Array of them, or `nil` when the user cancels.
pub fn file_dialog(ruby: &Ruby, op: Symbol, args: FileArgs) -> Result<Value, Error> {
    let op = file_op(ruby, op)?;
    let settings = file_settings(ruby, args)?;
    refuse_file(ruby, op, &settings)?;
    let parent = settings.parent;
    let picked = show(ruby, parent, move |parent| {
        Picked::run(op, file_dialog_of(settings, parent))
    })?;
    picked_to_ruby(ruby, picked)
}

/// Makes a future with `parent`, with the GVL released where making it
/// can block. rfd is done with the parent once the future is made: on
/// macOS it retains the window for the sheet (rfd
/// `src/backend/macos/modal_future.rs:67-103`).
fn make(
    ruby: &Ruby,
    parent: Option<ParentSpec>,
    starter: impl FnOnce(Option<&Parent>) -> Pending + Send,
) -> Result<Pending, Error> {
    let pending = if platform::CREATION_BLOCKS {
        gvl::without_gvl(ruby, || with_parent(parent, starter))?
            .unwrap_or_else(|payload| Err(panic_of(&payload)))
    } else {
        with_parent(parent, starter)
    };
    finish(ruby, pending)
}

/// `Native.async_file_dialog`: an async file dialog's terminal call,
/// returning a `Ferro::Rfd::Future`.
pub fn async_file_dialog(ruby: &Ruby, op: Symbol, args: FileArgs) -> Result<Future, Error> {
    let op = file_op(ruby, op)?;
    let settings = file_settings(ruby, args)?;
    refuse_file(ruby, op, &settings)?;
    refuse(ruby, platform::refuse_async(true))?;
    let parent = settings.parent;
    let pending = make(ruby, parent, move |parent| {
        start(op, async_file_dialog_of(settings, parent))
    })?;
    Ok(Future::new(pending, platform::needs_main_loop(true)))
}

fn level(ruby: &Ruby, name: Symbol) -> Result<MessageLevel, Error> {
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
fn buttons(ruby: &Ruby, tuple: RArray) -> Result<MessageButtons, Error> {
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

fn message_settings(ruby: &Ruby, args: MessageArgs) -> Result<MessageSettings, Error> {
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

/// Refuses settings rfd would panic on in a message dialog's terminal
/// call: a title, description, or label GTK3 cannot convert, in the order
/// GTK3 converts them, so a refusal names the text its first panic would
/// (`backend/gtk3/message_dialog.rs:35-82`), and a parent
/// (`handles::refuse_parent`), but never the Wayland pair, which no
/// message dialog of rfd's reads. As for a file dialog, the refusal waits
/// for the terminal call, as rfd's panic does.
fn refuse_message(ruby: &Ruby, settings: &MessageSettings) -> Result<(), Error> {
    for text in labels(&settings.buttons).into_iter().chain(
        [settings.title.as_deref(), settings.description.as_deref()]
            .into_iter()
            .flatten(),
    ) {
        refuse_text(ruby, text.as_bytes())?;
    }
    settings
        .parent
        .as_ref()
        .map_or(Ok(()), |parent| handles::refuse_parent(ruby, parent, false))
}

/// `Native.message_dialog_debug`: rfd's `Debug` of the `MessageDialog`.
pub fn message_dialog_debug(ruby: &Ruby, args: MessageArgs) -> Result<RString, Error> {
    let settings = message_settings(ruby, args)?;
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| {
        message_dialog_of(settings, parent)
    })?;
    crate::debug_text(ruby, &dialog)
}

/// `Native.async_message_dialog_debug`: rfd's `Debug` of the
/// `AsyncMessageDialog`.
pub fn async_message_dialog_debug(ruby: &Ruby, args: MessageArgs) -> Result<RString, Error> {
    let settings = message_settings(ruby, args)?;
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| {
        async_message_dialog_of(settings, parent)
    })?;
    crate::debug_text(ruby, &dialog)
}

/// `Native.message_level_debug`: rfd's derived `Debug` of the level
/// `name` names (rfd `src/message_dialog.rs:153`).
pub fn message_level_debug(ruby: &Ruby, name: Symbol) -> Result<RString, Error> {
    let level = level(ruby, name)?;
    crate::debug_text(ruby, &level)
}

/// `Native.message_level_to_i`: `MessageLevel::Warning as i32`, the
/// integer Rust's `as` gives the fieldless level `name` names (rfd
/// `src/message_dialog.rs:153-159`, which gives no discriminants).
pub fn message_level_to_i(ruby: &Ruby, name: Symbol) -> Result<i32, Error> {
    let level = level(ruby, name)?;
    settle(ruby, capture(|| level as i32))
}

/// `Native.message_buttons_debug`: rfd's derived `Debug` of the buttons a
/// tagged Array names (rfd `src/message_dialog.rs:161`).
pub fn message_buttons_debug(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let buttons = buttons(ruby, tuple)?;
    crate::debug_text(ruby, &buttons)
}

/// The result a tagged Array names: `[:Yes]`, or `[:Custom, text]`
/// (rfd `src/message_dialog.rs:179-187`).
fn result_from_ruby(ruby: &Ruby, tuple: RArray) -> Result<MessageDialogResult, Error> {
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

/// `Native.message_dialog_result_debug`: rfd's derived `Debug` of the
/// result a tagged Array names (rfd `src/message_dialog.rs:179`).
pub fn message_dialog_result_debug(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let result = result_from_ruby(ruby, tuple)?;
    crate::debug_text(ruby, &result)
}

/// `Native.message_dialog_result_display`: rfd's `Display` of the result
/// a tagged Array names (rfd `src/message_dialog.rs:189-203`), which is
/// `MessageDialogResult#to_s`, formatted by rfd so it cannot drift from
/// it.
pub fn message_dialog_result_display(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let result = result_from_ruby(ruby, tuple)?;
    crate::display_text(ruby, &result)
}

/// A result as Ruby rebuilds it: `[:Yes]`, or `[:Custom, text]` (rfd
/// `src/message_dialog.rs:179-187`).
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

/// `Native.message_dialog`: shows a sync message dialog and returns the
/// button pressed (rfd `src/message_dialog.rs:81-84`).
pub fn message_dialog(ruby: &Ruby, args: MessageArgs) -> Result<RArray, Error> {
    let settings = message_settings(ruby, args)?;
    refuse_message(ruby, &settings)?;
    let parent = settings.parent;
    let result = show(ruby, parent, move |parent| {
        message_dialog_of(settings, parent).show()
    })?;
    result_to_ruby(ruby, &result)
}

/// `Native.async_message_dialog`: an async message dialog's `show`,
/// returning a `Ferro::Rfd::Future` (rfd `src/message_dialog.rs:147-150`).
/// On macOS a message without a parent window runs on a thread of its
/// own, from any thread (rfd `src/backend/macos/message_dialog.rs:172-183`).
pub fn async_message_dialog(ruby: &Ruby, args: MessageArgs) -> Result<Future, Error> {
    let settings = message_settings(ruby, args)?;
    refuse_message(ruby, &settings)?;
    let (refusal, needs_main_loop) = async_message_launch(settings.parent);
    refuse(ruby, refusal)?;
    let parent = settings.parent;
    let pending = make(ruby, parent, move |parent| {
        Output::result(async_message_dialog_of(settings, parent).show())
    })?;
    Ok(Future::new(pending, needs_main_loop))
}
