// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The extension `test/dependent_extension.rb` builds. Ruby calls
//! `Init_dependent` when it loads it, which defines `FerroRfdDependent` with
//! magnus's code. Its functions take and make rfd's values as the Ruby objects
//! ferro-rfd gives its users, and show rfd's dialogs, all through
//! ferro-rfd's library, so the extension imports rfd's code from it by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;

use std::fmt::Debug;
use std::path::PathBuf;

use ferro_rfd_dylib::ferro_rfd_core::dialogs::{FileOp, FileSettings, MessageSettings};
use ferro_rfd_dylib::parts::picked_to_ruby;
use ferro_rfd_dylib::{dialogs, file_handle, handles};
use ferro_rfd_dylib::{AsyncFileSettings, AsyncMessageSettings, Dialog, Future, RubyValue};
use magnus::{function, prelude::*, Error, RString, Ruby, Value};
use rfd::{FileHandle, MessageButtons, MessageDialogResult, MessageLevel};

/// `value` as rfd's `T`, and that as a Ruby object again.
fn through<T: RubyValue>(ruby: &Ruby, value: Value) -> Result<Value, Error> {
    T::from_ruby(value)?.into_ruby(ruby)
}

/// `value`, whose class in `Ferro::Rfd` is `name`, taken as rfd's value and
/// made again.
fn pass(ruby: &Ruby, name: String, value: Value) -> Result<Value, Error> {
    match name.as_str() {
        "FileHandle" => through::<FileHandle>(ruby, value),
        "MessageLevel" => through::<MessageLevel>(ruby, value),
        "MessageButtons" => through::<MessageButtons>(ruby, value),
        "MessageDialogResult" => through::<MessageDialogResult>(ruby, value),
        "FileDialog" => through::<FileSettings>(ruby, value),
        "AsyncFileDialog" => through::<AsyncFileSettings>(ruby, value),
        "MessageDialog" => through::<MessageSettings>(ruby, value),
        "AsyncMessageDialog" => through::<AsyncMessageSettings>(ruby, value),
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// rfd's `Debug` text of the value `value` stands for.
fn text<T: RubyValue + Debug>(ruby: &Ruby, value: Value) -> Result<RString, Error> {
    Ok(ruby.str_new(&format!("{:?}", T::from_ruby(value)?)))
}

/// What rfd's `Debug` writes for `value`, whose class in `Ferro::Rfd` is
/// `name`.
fn debug(ruby: &Ruby, name: String, value: Value) -> Result<RString, Error> {
    match name.as_str() {
        "FileHandle" => text::<FileHandle>(ruby, value),
        "MessageLevel" => text::<MessageLevel>(ruby, value),
        "MessageButtons" => text::<MessageButtons>(ruby, value),
        "MessageDialogResult" => text::<MessageDialogResult>(ruby, value),
        "FileDialog" => dialogs::file_dialog_debug(ruby, RubyValue::from_ruby(value)?),
        "AsyncFileDialog" => {
            dialogs::async_file_dialog_debug(ruby, AsyncFileSettings::from_ruby(value)?.0)
        }
        "MessageDialog" => dialogs::message_dialog_debug(ruby, RubyValue::from_ruby(value)?),
        "AsyncMessageDialog" => {
            dialogs::async_message_dialog_debug(ruby, AsyncMessageSettings::from_ruby(value)?.0)
        }
        _ => Err(Error::new(ruby.exception_arg_error(), name)),
    }
}

/// The terminal call of a file dialog that `name` names.
fn op(ruby: &Ruby, name: &str) -> Result<FileOp, Error> {
    Ok(match name {
        "pick_file" => FileOp::PickFile,
        "pick_files" => FileOp::PickFiles,
        "pick_folder" => FileOp::PickFolder,
        "pick_folders" => FileOp::PickFolders,
        "save_file" => FileOp::SaveFile,
        #[cfg(target_os = "macos")]
        "pick_file_or_folder" => FileOp::PickFileOrFolder,
        #[cfg(target_os = "macos")]
        "pick_files_or_folders" => FileOp::PickFilesOrFolders,
        _ => return Err(Error::new(ruby.exception_arg_error(), name.to_owned())),
    })
}

/// Shows `dialog`, a Ruby `FileDialog`, and uses it up.
fn file_dialog(ruby: &Ruby, name: String, dialog: Value) -> Result<Value, Error> {
    let settings = FileSettings::take(dialog, &format!("FileDialog#{name}"))?;
    picked_to_ruby(
        ruby,
        dialogs::file_dialog(ruby, op(ruby, &name)?, settings)?,
    )
}

/// Starts `dialog`, a Ruby `AsyncFileDialog`, and uses it up.
fn async_file_dialog(ruby: &Ruby, name: String, dialog: Value) -> Result<Value, Error> {
    let settings = AsyncFileSettings::take(dialog, &format!("AsyncFileDialog#{name}"))?.0;
    dialogs::async_file_dialog(ruby, op(ruby, &name)?, settings)?.into_ruby(ruby)
}

/// Shows `dialog`, a Ruby `MessageDialog`, and uses it up.
fn message_dialog(ruby: &Ruby, dialog: Value) -> Result<Value, Error> {
    let settings = MessageSettings::take(dialog, "MessageDialog#show")?;
    dialogs::message_dialog(ruby, settings)?.into_ruby(ruby)
}

/// Starts `dialog`, a Ruby `AsyncMessageDialog`, and uses it up.
fn async_message_dialog(ruby: &Ruby, dialog: Value) -> Result<Value, Error> {
    let settings = AsyncMessageSettings::take(dialog, "AsyncMessageDialog#show")?.0;
    dialogs::async_message_dialog(ruby, settings)?.into_ruby(ruby)
}

/// What `future`, a Ruby `Future`, finishes with.
fn value(ruby: &Ruby, future: Value) -> Result<Value, Error> {
    Future::value_of(future)?.into_ruby(ruby)
}

/// A `Future` of the bytes of `handle`'s file.
fn read(ruby: &Ruby, handle: Value) -> Result<Value, Error> {
    file_handle::read(FileHandle::from_ruby(handle)?).into_ruby(ruby)
}

/// A `Future` of the write of `bytes` to `handle`'s file.
fn write(ruby: &Ruby, handle: Value, bytes: RString) -> Result<Value, Error> {
    let bytes = ferro_rfd_dylib::memory::owned_bytes(ruby, bytes)?;
    file_handle::write(FileHandle::from_ruby(handle)?, bytes).into_ruby(ruby)
}

/// A `FileDialog` whose every setting this extension made, over `parent`.
fn made_file_dialog(ruby: &Ruby, parent: Value) -> Result<Value, Error> {
    FileSettings {
        filters: vec![("Notes".to_owned(), vec!["md".to_owned(), "txt".to_owned()])],
        directory: Some(PathBuf::from("notes")),
        file_name: Some("groceries.md".to_owned()),
        title: Some("Open a note".to_owned()),
        parent: Some(handles::parent_of(ruby, parent)?),
        can_create_directories: Some(false),
        show_hidden_files: Some(true),
        format_label: Some("Kind:".to_owned()),
    }
    .into_ruby(ruby)
}

/// A `MessageDialog` whose every setting this extension made, over `parent`.
fn made_message_dialog(ruby: &Ruby, parent: Value) -> Result<Value, Error> {
    MessageSettings {
        level: MessageLevel::Warning,
        title: Some("Unsaved changes".to_owned()),
        description: Some("Save groceries.md?".to_owned()),
        buttons: MessageButtons::OkCancelCustom("Save".to_owned(), "Discard".to_owned()),
        parent: Some(handles::parent_of(ruby, parent)?),
    }
    .into_ruby(ruby)
}

/// A `FileDialog` in a directory whose name Ruby can't hold as a path.
fn nul_directory(ruby: &Ruby) -> Result<Value, Error> {
    FileSettings {
        directory: Some(PathBuf::from("a\0b")),
        ..FileSettings::default()
    }
    .into_ruby(ruby)
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroRfdDependent")?;
    module.define_singleton_method("pass", function!(pass, 2))?;
    module.define_singleton_method("debug", function!(debug, 2))?;
    module.define_singleton_method("file_dialog", function!(file_dialog, 2))?;
    module.define_singleton_method("async_file_dialog", function!(async_file_dialog, 2))?;
    module.define_singleton_method("message_dialog", function!(message_dialog, 1))?;
    module.define_singleton_method("async_message_dialog", function!(async_message_dialog, 1))?;
    module.define_singleton_method("value", function!(value, 1))?;
    module.define_singleton_method("read", function!(read, 1))?;
    module.define_singleton_method("write", function!(write, 2))?;
    module.define_singleton_method("made_file_dialog", function!(made_file_dialog, 1))?;
    module.define_singleton_method("made_message_dialog", function!(made_message_dialog, 1))?;
    module.define_singleton_method("nul_directory", function!(nul_directory, 0))?;
    Ok(())
}
