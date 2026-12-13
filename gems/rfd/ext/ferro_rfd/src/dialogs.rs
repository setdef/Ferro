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

use std::ffi::CString;
use std::path::{Path, PathBuf};

use magnus::{prelude::*, Error, RArray, RString, Ruby, Symbol, Value};
use rfd::{
    AsyncFileDialog, AsyncMessageDialog, FileDialog, MessageButtons, MessageDialog,
    MessageDialogResult, MessageLevel,
};

use crate::future::{Future, Output};
use crate::handles::{self, Parent, ParentSpec};
use crate::memory;
use crate::{capture, gvl, path_from_ruby, path_to_ruby, platform, settle, Panic};

type ParentPair = (Option<RArray>, Option<RArray>);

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

/// A file dialog's settings, converted to Rust values.
struct FileSettings {
    filters: Vec<(String, Vec<String>)>,
    directory: Option<PathBuf>,
    file_name: Option<String>,
    title: Option<String>,
    parent: Option<ParentSpec>,
    can_create_directories: Option<bool>,
    show_hidden_files: Option<bool>,
    format_label: Option<String>,
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
// SPDX-License-Identifier: MIT
// SPDX-SnippetComment: the CString conversions of rfd 0.18.0's
//   From<&Filter> for portal::FileFilter (src/backend/xdg_desktop_portal.rs:47-65)

/// The text rfd's portal backend panics with for a filter named `name`
/// with `extensions`, if it panics: it unwraps `CString::new` on the name,
/// then on `*.{extension}` for each extension but `*` and the empty one
/// (rfd `src/backend/xdg_desktop_portal.rs:47-65`), and `Result::unwrap`
/// panics with its own words and the `NulError`'s `Debug`.
fn filter_panic(name: &str, extensions: &[String]) -> Option<String> {
    let unwrap = |text: Vec<u8>| {
        CString::new(text)
            .err()
            .map(|error| format!("called `Result::unwrap()` on an `Err` value: {error:?}"))
    };
    unwrap(name.as_bytes().to_vec()).or_else(|| {
        extensions
            .iter()
            .filter(|extension| *extension != "*" && !extension.is_empty())
            .find_map(|extension| unwrap(format!("*.{extension}").into_bytes()))
    })
}

// SPDX-SnippetEnd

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

/// The text rfd's GTK3 backend panics with for `text`, if it panics: it
/// unwraps `CString::new` on a file dialog's title
/// (rfd `src/backend/gtk3/file_dialog/dialog_ffi.rs:26`) and on a message's
/// custom labels, title, and description (`message_dialog.rs:44-82`).
/// It does so on GTK's thread, inside a `GLib` callback, an `extern "C"`
/// frame, so the panic aborts the process rather than unwinding, and only
/// a refusal beforehand keeps Ruby alive (`gems/rfd/docs/contributors/design.md`,
/// "Inputs rfd is known to panic on").
fn text_panic(text: &[u8]) -> Option<String> {
    CString::new(text)
        .err()
        .map(|error| format!("called `Result::unwrap()` on an `Err` value: {error:?}"))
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

/// The text glib panics with when rfd's GTK4 backend opens a pick dialog
/// in `directory` with a `file_name` that holds a NUL byte, if it panics:
/// rfd joins the two and hands the path to `gio::File::for_path` (rfd
/// `src/backend/gtk4.rs:96-98`, `:160-169`), and glib's conversion of a
/// path to a C string expects no NUL byte (glib 0.22.11
/// `src/translate.rs:735-743`), with no debug assertion around it. The
/// panic happens in a task on GTK's thread, which glib catches; rfd then
/// panics on the calling thread with "GTK4 dialog task was dropped"
/// (`gtk4.rs:71`, `:93`).
fn path_panic(directory: &Path, file_name: &str) -> Option<String> {
    CString::new(directory.join(file_name).as_os_str().as_encoded_bytes())
        .err()
        .map(|error| format!("Invalid path with NUL bytes: {error:?}"))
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
        parent: parent.map(|pair| handles::parent(ruby, pair)).transpose()?,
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

/// rfd's `FileDialog` with these settings and `parent`, the one
/// `settings` describes, set through rfd's own setters
/// (rfd `src/file_dialog.rs:37-134`). The settings move into rfd's setters,
/// which take their text as `impl Into<String>`, so each text is copied
/// from Ruby once.
fn file_dialog_of(settings: FileSettings, parent: Option<&Parent>) -> FileDialog {
    let mut dialog = FileDialog::new();
    for (name, extensions) in settings.filters {
        dialog = dialog.add_filter(name, &extensions);
    }
    if let Some(directory) = &settings.directory {
        dialog = dialog.set_directory(directory);
    }
    if let Some(file_name) = settings.file_name {
        dialog = dialog.set_file_name(file_name);
    }
    if let Some(title) = settings.title {
        dialog = dialog.set_title(title);
    }
    if let Some(parent) = parent {
        dialog = dialog.set_parent(parent);
    }
    if let Some(can) = settings.can_create_directories {
        dialog = dialog.set_can_create_directories(can);
    }
    if let Some(show) = settings.show_hidden_files {
        dialog = dialog.set_show_hidden_files(show);
    }
    if let Some(label) = settings.format_label {
        dialog = dialog.set_format_label(label);
    }
    dialog
}

/// rfd's `AsyncFileDialog` with these settings and `parent` (rfd
/// `src/file_dialog.rs:214-303`), as `file_dialog_of` makes a `FileDialog`.
fn async_file_dialog_of(settings: FileSettings, parent: Option<&Parent>) -> AsyncFileDialog {
    let mut dialog = AsyncFileDialog::new();
    for (name, extensions) in settings.filters {
        dialog = dialog.add_filter(name, &extensions);
    }
    if let Some(directory) = &settings.directory {
        dialog = dialog.set_directory(directory);
    }
    if let Some(file_name) = settings.file_name {
        dialog = dialog.set_file_name(file_name);
    }
    if let Some(title) = settings.title {
        dialog = dialog.set_title(title);
    }
    if let Some(parent) = parent {
        dialog = dialog.set_parent(parent);
    }
    if let Some(can) = settings.can_create_directories {
        dialog = dialog.set_can_create_directories(can);
    }
    if let Some(show) = settings.show_hidden_files {
        dialog = dialog.set_show_hidden_files(show);
    }
    if let Some(label) = settings.format_label {
        dialog = dialog.set_format_label(label);
    }
    dialog
}

/// The value of a job `handles::with_parent` ran, or the exception for
/// its refusal or panic, made now that the job is done.
fn finish<T>(
    ruby: &Ruby,
    outcome: Result<Result<T, platform::Refusal>, Panic>,
) -> Result<T, Error> {
    settle(ruby, outcome)?.map_err(platform::refusal_error(ruby))
}

/// Runs `job` with `parent`, for a `debug` text: with the GVL released
/// only when the parent looks a window up, which may wait for the main
/// thread (`gems/rfd/docs/contributors/design.md`, "`AppKit` windows by number").
pub fn describe<T: Send>(
    ruby: &Ruby,
    parent: Option<ParentSpec>,
    job: impl FnOnce(Option<&Parent>) -> T + Send,
) -> Result<T, Error> {
    let outcome = if parent.is_some_and(|parent| parent.needs_main_thread()) {
        gvl::without_gvl(ruby, || handles::with_parent(parent, job))?
            .unwrap_or_else(|payload| Err(crate::panic_of(&payload)))
    } else {
        handles::with_parent(parent, job)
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

/// A terminal call of a file dialog.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum FileOp {
    PickFile,
    PickFiles,
    PickFolder,
    PickFolders,
    SaveFile,
    #[cfg(target_os = "macos")]
    PickFileOrFolder,
    #[cfg(target_os = "macos")]
    PickFilesOrFolders,
}

impl FileOp {
    /// The call `name` names, or the `ArgumentError` for one this
    /// platform's rfd lacks (`pick_file_or_folder` and
    /// `pick_files_or_folders` exist only on macOS, rfd
    /// `src/file_dialog.rs:164-178`).
    fn parse(ruby: &Ruby, name: Symbol) -> Result<Self, Error> {
        let name = name.name()?;
        match name.as_ref() {
            "pick_file" => Ok(Self::PickFile),
            "pick_files" => Ok(Self::PickFiles),
            "pick_folder" => Ok(Self::PickFolder),
            "pick_folders" => Ok(Self::PickFolders),
            "save_file" => Ok(Self::SaveFile),
            #[cfg(target_os = "macos")]
            "pick_file_or_folder" => Ok(Self::PickFileOrFolder),
            #[cfg(target_os = "macos")]
            "pick_files_or_folders" => Ok(Self::PickFilesOrFolders),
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
}

/// What a sync file dialog returned.
enum Picked {
    One(Option<PathBuf>),
    Many(Option<Vec<PathBuf>>),
}

impl Picked {
    /// Runs `op` on `dialog` (rfd `src/file_dialog.rs:143-202`).
    fn run(op: FileOp, dialog: FileDialog) -> Self {
        match op {
            FileOp::PickFile => Self::One(dialog.pick_file()),
            FileOp::PickFiles => Self::Many(dialog.pick_files()),
            FileOp::PickFolder => Self::One(dialog.pick_folder()),
            FileOp::PickFolders => Self::Many(dialog.pick_folders()),
            FileOp::SaveFile => Self::One(dialog.save_file()),
            #[cfg(target_os = "macos")]
            FileOp::PickFileOrFolder => Self::One(dialog.pick_file_or_folder()),
            #[cfg(target_os = "macos")]
            FileOp::PickFilesOrFolders => Self::Many(dialog.pick_files_or_folders()),
        }
    }

    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(match self {
            Self::One(None) | Self::Many(None) => ruby.qnil().as_value(),
            Self::One(Some(path)) => path_to_ruby(ruby, &path)?.as_value(),
            Self::Many(Some(paths)) => {
                memory::path_array(ruby, paths.iter().map(PathBuf::as_path))?.as_value()
            }
        })
    }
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
    let outcome = gvl::without_gvl(ruby, || handles::with_parent(parent, dialog))?;
    finish(
        ruby,
        outcome.unwrap_or_else(|payload| Err(crate::panic_of(&payload))),
    )
}

/// `Native.file_dialog`: a sync file dialog's terminal call, returning a
/// path String, an Array of them, or `nil` when the user cancels.
pub fn file_dialog(ruby: &Ruby, op: Symbol, args: FileArgs) -> Result<Value, Error> {
    let op = FileOp::parse(ruby, op)?;
    let settings = file_settings(ruby, args)?;
    refuse_file(ruby, op, &settings)?;
    let parent = settings.parent;
    let picked = show(ruby, parent, move |parent| {
        Picked::run(op, file_dialog_of(settings, parent))
    })?;
    picked.into_ruby(ruby)
}

/// Starts rfd's future for `op` (rfd `src/file_dialog.rs:314-383`). The
/// call to rfd happens here, not when the future is first polled, since
/// on macOS that call opens the dialog (`gems/rfd/docs/contributors/design.md`,
/// "Futures").
fn start(op: FileOp, dialog: AsyncFileDialog) -> crate::future::Pending {
    match op {
        FileOp::PickFile => Output::handle(dialog.pick_file()),
        FileOp::PickFiles => Output::handles(dialog.pick_files()),
        FileOp::PickFolder => Output::handle(dialog.pick_folder()),
        FileOp::PickFolders => Output::handles(dialog.pick_folders()),
        FileOp::SaveFile => Output::handle(dialog.save_file()),
        #[cfg(target_os = "macos")]
        FileOp::PickFileOrFolder => Output::handle(dialog.pick_file_or_folder()),
        #[cfg(target_os = "macos")]
        FileOp::PickFilesOrFolders => Output::handles(dialog.pick_files_or_folders()),
    }
}

/// Makes a future with `parent`, with the GVL released where making it
/// can block. rfd is done with the parent once the future is made: on
/// macOS it retains the window for the sheet (rfd
/// `src/backend/macos/modal_future.rs:67-103`).
fn make(
    ruby: &Ruby,
    parent: Option<ParentSpec>,
    starter: impl FnOnce(Option<&Parent>) -> crate::future::Pending + Send,
) -> Result<crate::future::Pending, Error> {
    let pending = if platform::CREATION_BLOCKS {
        gvl::without_gvl(ruby, || handles::with_parent(parent, starter))?
            .unwrap_or_else(|payload| Err(crate::panic_of(&payload)))
    } else {
        handles::with_parent(parent, starter)
    };
    finish(ruby, pending)
}

/// `Native.async_file_dialog`: an async file dialog's terminal call,
/// returning a `Ferro::Rfd::Future`.
pub fn async_file_dialog(ruby: &Ruby, op: Symbol, args: FileArgs) -> Result<Future, Error> {
    let op = FileOp::parse(ruby, op)?;
    let settings = file_settings(ruby, args)?;
    refuse_file(ruby, op, &settings)?;
    refuse(ruby, platform::refuse_async(true))?;
    let parent = settings.parent;
    let pending = make(ruby, parent, move |parent| {
        start(op, async_file_dialog_of(settings, parent))
    })?;
    Ok(Future::new(pending, platform::needs_main_loop(true)))
}

/// A message dialog's settings, converted to Rust values.
struct MessageSettings {
    level: MessageLevel,
    title: Option<String>,
    description: Option<String>,
    buttons: MessageButtons,
    parent: Option<ParentSpec>,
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

/// A custom set's labels, in the order rfd's GTK3 backend converts them
/// (`backend/gtk3/message_dialog.rs:44-75`); none for a standard set.
fn labels(buttons: &MessageButtons) -> Vec<&str> {
    match buttons {
        MessageButtons::OkCustom(ok) => vec![ok.as_str()],
        MessageButtons::OkCancelCustom(ok, cancel) => vec![ok.as_str(), cancel.as_str()],
        MessageButtons::YesNoCancelCustom(yes, no, cancel) => {
            vec![yes.as_str(), no.as_str(), cancel.as_str()]
        }
        _ => vec![],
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
        parent: parent.map(|pair| handles::parent(ruby, pair)).transpose()?,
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

/// rfd's `MessageDialog` with these settings and `parent` (rfd
/// `src/message_dialog.rs:28-80`). The settings move into rfd's setters, as
/// `file_dialog_of` moves a file dialog's.
fn message_dialog_of(settings: MessageSettings, parent: Option<&Parent>) -> MessageDialog {
    let mut dialog = MessageDialog::new()
        .set_level(settings.level)
        .set_buttons(settings.buttons);
    if let Some(title) = settings.title {
        dialog = dialog.set_title(title);
    }
    if let Some(description) = settings.description {
        dialog = dialog.set_description(description);
    }
    if let Some(parent) = parent {
        dialog = dialog.set_parent(parent);
    }
    dialog
}

/// rfd's `AsyncMessageDialog` with these settings and `parent` (rfd
/// `src/message_dialog.rs:95-145`).
fn async_message_dialog_of(
    settings: MessageSettings,
    parent: Option<&Parent>,
) -> AsyncMessageDialog {
    let mut dialog = AsyncMessageDialog::new()
        .set_level(settings.level)
        .set_buttons(settings.buttons);
    if let Some(title) = settings.title {
        dialog = dialog.set_title(title);
    }
    if let Some(description) = settings.description {
        dialog = dialog.set_description(description);
    }
    if let Some(parent) = parent {
        dialog = dialog.set_parent(parent);
    }
    dialog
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

/// Whether an async message dialog with `parent` attaches to a window,
/// as rfd's macOS backend decides: by the window handle alone, so a parent
/// that answered only a display runs rfd's free alert
/// (`src/backend/macos/message_dialog.rs:172-183`).
fn attaches(parent: Option<ParentSpec>) -> bool {
    parent.is_some_and(|parent| parent.has_window())
}

/// What `async_message_dialog` decides from its parent before it starts:
/// the refusal rfd's fallback would make, and whether the future finishes
/// on the main thread's run loop. The call site takes both from here, so
/// a test of this function tests the call site's decision.
fn async_message_launch(parent: Option<ParentSpec>) -> (Option<&'static str>, bool) {
    let attaches = attaches(parent);
    (
        platform::refuse_async(attaches),
        platform::needs_main_loop(attaches),
    )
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

#[cfg(test)]
mod tests {
    use super::{async_message_launch, attaches, filter_panic, labels, path_panic, text_panic};
    use crate::handles::{ParentSpec, WindowSpec};
    use std::ffi::CString;

    /// rfd's macOS backend shows a message as a sheet only when its parent
    /// has a window (`src/backend/macos/message_dialog.rs:172-183`); a
    /// parent with a display alone runs rfd's free alert.
    #[test]
    fn a_message_attaches_only_to_a_parent_with_a_window() {
        let window = WindowSpec::AppKit { window_number: 7 };
        assert!(attaches(Some(ParentSpec::of_window(window))));
        assert!(!attaches(Some(ParentSpec::display_only())));
        assert!(!attaches(None));
    }

    /// The call site's decision: only a parent with a window finishes on
    /// the main loop, and none refuses (the test runs off the main
    /// thread with no application, where a window parent would refuse on
    /// macOS).
    #[test]
    fn an_async_message_launch_follows_the_window_of_its_parent() {
        let window = ParentSpec::of_window(WindowSpec::AppKit { window_number: 7 });
        assert_eq!(
            async_message_launch(Some(window)).1,
            cfg!(target_os = "macos")
        );
        assert!(!async_message_launch(Some(ParentSpec::display_only())).1);
        assert_eq!(
            async_message_launch(Some(ParentSpec::display_only())).0,
            None
        );
        assert!(!async_message_launch(None).1);
    }

    /// What `filter_panic` predicts is what `Result::unwrap` panics with
    /// for the same conversions, on every platform.
    #[test]
    fn a_filter_panic_is_unwraps_own_text() {
        let unwrapped = |text: &str| {
            let text = text.to_owned();
            crate::capture(move || CString::new(text).unwrap()).err()
        };
        let strings = |list: &[&str]| list.iter().map(|&e| e.to_owned()).collect::<Vec<_>>();

        assert_eq!(filter_panic("Text", &strings(&["txt", "md"])), None);
        assert_eq!(
            filter_panic("Te\0xt", &strings(&["txt"])),
            unwrapped("Te\0xt").map(|panic| panic.0)
        );
        assert_eq!(
            filter_panic("Text", &strings(&["txt", "m\0d"])),
            unwrapped("*.m\0d").map(|panic| panic.0)
        );
        assert_eq!(
            filter_panic("Te\0xt", &[]),
            Some(
                "called `Result::unwrap()` on an `Err` value: NulError(2, [84, 101, 0, 120, 116])"
                    .to_owned()
            )
        );
        assert_eq!(filter_panic("Text", &strings(&["*", ""])), None);
    }

    /// What `text_panic` predicts is what GTK3's `CString::new(...).unwrap()`
    /// panics with. rfd's own panic there aborts the process, inside a `GLib`
    /// callback, so no test can drive it; this drives the same unwrap.
    #[test]
    fn a_text_panic_is_unwraps_own_text() {
        let unwrapped = |text: &'static str| {
            crate::capture(move || CString::new(text.as_bytes()).unwrap())
                .err()
                .map(|panic| panic.0)
        };

        assert_eq!(text_panic(b"Open"), None);
        assert_eq!(text_panic(b"Op\0en"), unwrapped("Op\0en"));
        assert_eq!(
            text_panic(b"a\0"),
            Some("called `Result::unwrap()` on an `Err` value: NulError(1, [97, 0])".to_owned())
        );
    }

    /// What `path_panic` predicts is what glib's path conversion panics
    /// with (glib 0.22.11 `src/translate.rs:742`), driven here by the same
    /// `CString::new(...).expect(...)`: glib's own panic happens on GTK's
    /// thread under GTK4, inside a task it catches, so no test reaches it
    /// with its text.
    #[test]
    fn a_path_panic_is_glibs_own_text() {
        let directory = std::path::Path::new("/home/ana");
        let expected = crate::capture(move || {
            CString::new(directory.join("a\0b").as_os_str().as_encoded_bytes())
                .expect("Invalid path with NUL bytes")
        })
        .err()
        .map(|panic| panic.0);

        assert_eq!(path_panic(directory, "a\0b"), expected);
        assert_eq!(path_panic(directory, "notes.md"), None);
    }

    /// The text the GTK4 build gives, where Rust joins a path with `/`, as
    /// a run of that build printed it. Windows joins with `\`, and has no
    /// GTK4 build.
    #[cfg(unix)]
    #[test]
    fn a_path_panic_reads_as_glib_printed_it() {
        assert_eq!(
            path_panic(std::path::Path::new("/home/ana"), "a\0b"),
            Some(
                "Invalid path with NUL bytes: NulError(11, [47, 104, 111, 109, 101, 47, 97, 110, 97, 47, 97, 0, 98])"
                    .to_owned()
            )
        );
    }

    /// A custom set's labels come in the order GTK3 converts them, and a
    /// standard set has none.
    #[test]
    fn labels_follow_gtk3s_order() {
        use rfd::MessageButtons;
        let yes_no_cancel = MessageButtons::YesNoCancelCustom("y".into(), "n".into(), "c".into());
        assert_eq!(labels(&yes_no_cancel), ["y", "n", "c"]);
        assert_eq!(
            labels(&MessageButtons::OkCancelCustom("o".into(), "c".into())),
            ["o", "c"]
        );
        assert_eq!(labels(&MessageButtons::OkCustom("o".into())), ["o"]);
        assert_eq!(labels(&MessageButtons::YesNoCancel), [] as [&str; 0]);
    }

    /// rfd's portal backend panics with exactly the predicted text, before
    /// it asks the portal for anything (rfd
    /// `src/backend/xdg_desktop_portal.rs:47-65`, `:80-92`).
    #[cfg(all(
        not(any(target_os = "macos", windows)),
        not(feature = "gtk3"),
        not(feature = "gtk4")
    ))]
    #[test]
    fn rfds_portal_backend_panics_on_a_nul_byte_as_predicted() {
        for (name, extension) in [("Te\0xt", "txt"), ("Text", "m\0d")] {
            let panicked = crate::capture(move || {
                rfd::FileDialog::new()
                    .add_filter(name, &[extension])
                    .pick_file()
            });
            assert_eq!(
                panicked.err().map(|panic| panic.0),
                filter_panic(name, &[extension.to_owned()])
            );
        }
    }

    /// The `Debug` texts rfd derives for its enums.
    #[test]
    fn the_enums_debug_as_rfd_derives() {
        use rfd::{MessageButtons, MessageDialogResult, MessageLevel};
        assert_eq!(format!("{:?}", MessageLevel::Warning), "Warning");
        assert_eq!(format!("{:?}", MessageButtons::YesNo), "YesNo");
        assert_eq!(
            format!(
                "{:?}",
                MessageButtons::OkCancelCustom("a\"b".into(), "c".into())
            ),
            r#"OkCancelCustom("a\"b", "c")"#
        );
        assert_eq!(format!("{:?}", MessageDialogResult::Cancel), "Cancel");
        assert_eq!(
            format!("{:?}", MessageDialogResult::Custom("Save".into())),
            r#"Custom("Save")"#
        );
    }

    /// `MessageLevel#to_i` answers Rust's `as` value. rfd gives the
    /// variants no discriminants (`src/message_dialog.rs:153-159`), so they
    /// count from 0 in order, as the gem documents them; a later rfd that
    /// reorders or numbers them fails here.
    #[test]
    fn message_levels_cast_to_their_order() {
        use rfd::MessageLevel;
        assert_eq!(MessageLevel::Info as i32, 0);
        assert_eq!(MessageLevel::Warning as i32, 1);
        assert_eq!(MessageLevel::Error as i32, 2);
    }
}
