// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The functions the Ruby builders call: each reads the settings a builder
//! kept (`gems/rfd/docs/contributors/design.md`, "Replay"), runs the library's
//! call with them, and answers Ruby's plain values (`parts.rs` in the library).

use ferro_rfd_core::capture;
use ferro_rfd_core::dialogs::FileOp;
use ferro_rfd_dylib::parts::{
    buttons, file_settings, level, message_settings, picked_to_ruby, result_from_ruby,
    result_to_ruby, FileArgs, MessageArgs,
};
use ferro_rfd_dylib::{debug_text, dialogs, display_text, memory, settle, Future};
use magnus::{Error, RArray, RString, Ruby, Symbol, Value};

/// `Native.check_string`: refuses text no Rust `String` can hold, as
/// `memory::owned_text` refuses it when the dialog replays the text into
/// rfd's `impl Into<String>` arguments, with the same `EncodingError`, so
/// a setter refuses it before a terminal method uses the dialog up. It
/// copies nothing.
pub fn check_string(ruby: &Ruby, text: RString) -> Result<(), Error> {
    memory::check_text(ruby, text)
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

/// `Native.message_level_debug`: rfd's derived `Debug` of the level
/// `name` names (rfd `src/message_dialog.rs:153`).
pub fn message_level_debug(ruby: &Ruby, name: Symbol) -> Result<RString, Error> {
    let level = level(ruby, name)?;
    debug_text(ruby, &level)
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
    debug_text(ruby, &buttons)
}

/// `Native.message_dialog_result_debug`: rfd's derived `Debug` of the
/// result a tagged Array names (rfd `src/message_dialog.rs:179`).
pub fn message_dialog_result_debug(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let result = result_from_ruby(ruby, tuple)?;
    debug_text(ruby, &result)
}

/// `Native.message_dialog_result_display`: rfd's `Display` of the result
/// a tagged Array names (rfd `src/message_dialog.rs:189-203`), which is
/// `MessageDialogResult#to_s`, formatted by rfd so it cannot drift from
/// it.
pub fn message_dialog_result_display(ruby: &Ruby, tuple: RArray) -> Result<RString, Error> {
    let result = result_from_ruby(ruby, tuple)?;
    display_text(ruby, &result)
}

/// `Native.file_dialog_debug`: rfd's `Debug` of the `FileDialog`.
pub fn file_dialog_debug(ruby: &Ruby, args: FileArgs) -> Result<RString, Error> {
    dialogs::file_dialog_debug(ruby, file_settings(ruby, args)?)
}

/// `Native.async_file_dialog_debug`: rfd's `Debug` of the
/// `AsyncFileDialog`.
pub fn async_file_dialog_debug(ruby: &Ruby, args: FileArgs) -> Result<RString, Error> {
    dialogs::async_file_dialog_debug(ruby, file_settings(ruby, args)?)
}

/// `Native.file_dialog`: a sync file dialog's terminal call, returning a
/// path String, an Array of them, or `nil` when the user cancels.
pub fn file_dialog(ruby: &Ruby, op: Symbol, args: FileArgs) -> Result<Value, Error> {
    let op = file_op(ruby, op)?;
    picked_to_ruby(
        ruby,
        dialogs::file_dialog(ruby, op, file_settings(ruby, args)?)?,
    )
}

/// `Native.async_file_dialog`: an async file dialog's terminal call,
/// returning a `Native::Future`.
pub fn async_file_dialog(ruby: &Ruby, op: Symbol, args: FileArgs) -> Result<Future, Error> {
    let op = file_op(ruby, op)?;
    dialogs::async_file_dialog(ruby, op, file_settings(ruby, args)?)
}

/// `Native.message_dialog_debug`: rfd's `Debug` of the `MessageDialog`.
pub fn message_dialog_debug(ruby: &Ruby, args: MessageArgs) -> Result<RString, Error> {
    dialogs::message_dialog_debug(ruby, message_settings(ruby, args)?)
}

/// `Native.async_message_dialog_debug`: rfd's `Debug` of the
/// `AsyncMessageDialog`.
pub fn async_message_dialog_debug(ruby: &Ruby, args: MessageArgs) -> Result<RString, Error> {
    dialogs::async_message_dialog_debug(ruby, message_settings(ruby, args)?)
}

/// `Native.message_dialog`: shows a sync message dialog and returns the
/// button pressed (rfd `src/message_dialog.rs:81-84`).
pub fn message_dialog(ruby: &Ruby, args: MessageArgs) -> Result<RArray, Error> {
    result_to_ruby(
        ruby,
        &dialogs::message_dialog(ruby, message_settings(ruby, args)?)?,
    )
}

/// `Native.async_message_dialog`: an async message dialog's `show`,
/// returning a `Native::Future`.
pub fn async_message_dialog(ruby: &Ruby, args: MessageArgs) -> Result<Future, Error> {
    dialogs::async_message_dialog(ruby, message_settings(ruby, args)?)
}
