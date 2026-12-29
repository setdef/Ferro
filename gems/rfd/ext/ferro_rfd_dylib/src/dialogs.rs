// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The terminal calls of rfd's four builders, each given its settings
//! (`gems/rfd/docs/contributors/design.md`, "Replay" and "Dialogs in another
//! gem").
//!
//! Each call refuses what rfd would panic on, looks the parent up, runs rfd
//! with the GVL released where it can wait, and raises a panic as a Ruby
//! exception. ferro-rfd's extension shows its dialogs through these functions,
//! so the gem's tests are tests of them.

use ferro_raw_window_handle_dylib::ferro_raw_window_handle_core::Refusal;
use ferro_raw_window_handle_dylib::refused;
use ferro_rfd_core::dialogs::{
    async_file_dialog_of, async_message_dialog_of, async_message_launch, file_dialog_of,
    filter_panic, labels, message_dialog_of, path_panic, start, text_panic, FileOp, FileSettings,
    MessageSettings, Picked,
};
use ferro_rfd_core::future::{Output, Pending};
use ferro_rfd_core::handles::{with_parent, Parent, ParentSpec};
use ferro_rfd_core::{panic_of, platform, Panic};
use magnus::{Error, RString, Ruby};
use rfd::MessageDialogResult;

use crate::future::Future;
use crate::{gvl, handles, settle};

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

/// rfd's `Debug` of the `FileDialog` with these settings
/// (`docs/contributors/design/translation.md`, the `Debug` row).
///
/// # Errors
///
/// What looking the parent up raises, or the exception an interrupt raised.
pub fn file_dialog_debug(ruby: &Ruby, settings: FileSettings) -> Result<RString, Error> {
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| file_dialog_of(settings, parent))?;
    crate::debug_text(ruby, &dialog)
}

/// rfd's `Debug` of the `AsyncFileDialog` with these settings.
///
/// # Errors
///
/// As [`file_dialog_debug`].
pub fn async_file_dialog_debug(ruby: &Ruby, settings: FileSettings) -> Result<RString, Error> {
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| {
        async_file_dialog_of(settings, parent)
    })?;
    crate::debug_text(ruby, &dialog)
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

/// Shows a sync file dialog, and answers what the person picked once it closes
/// (rfd `src/file_dialog.rs:143-202`). Other Ruby threads run meanwhile.
///
/// # Errors
///
/// `ArgumentError` for settings rfd would panic on and for a parent it can't
/// use; `ThreadError` for a call from a thread the system can't show a dialog
/// from; `Ferro::Rfd::Error` for any other panic of rfd's; and the exception
/// an interrupt raised, which takes effect once the dialog closes.
pub fn file_dialog(ruby: &Ruby, op: FileOp, settings: FileSettings) -> Result<Picked, Error> {
    refuse_file(ruby, op, &settings)?;
    let parent = settings.parent;
    show(ruby, parent, move |parent| {
        Picked::run(op, file_dialog_of(settings, parent))
    })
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

/// Starts an async file dialog, and answers its future (rfd
/// `src/file_dialog.rs:314-383`), which [`Future::wait`] waits for.
///
/// # Errors
///
/// As [`file_dialog`], but the interrupt's exception takes effect once the
/// dialog has started.
pub fn async_file_dialog(ruby: &Ruby, op: FileOp, settings: FileSettings) -> Result<Future, Error> {
    refuse_file(ruby, op, &settings)?;
    refuse(ruby, platform::refuse_async(true))?;
    let parent = settings.parent;
    let pending = make(ruby, parent, move |parent| {
        start(op, async_file_dialog_of(settings, parent))
    })?;
    Ok(Future::new(pending, platform::needs_main_loop(true)))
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

/// rfd's `Debug` of the `MessageDialog` with these settings.
///
/// # Errors
///
/// As [`file_dialog_debug`].
pub fn message_dialog_debug(ruby: &Ruby, settings: MessageSettings) -> Result<RString, Error> {
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| {
        message_dialog_of(settings, parent)
    })?;
    crate::debug_text(ruby, &dialog)
}

/// rfd's `Debug` of the `AsyncMessageDialog` with these settings.
///
/// # Errors
///
/// As [`file_dialog_debug`].
pub fn async_message_dialog_debug(
    ruby: &Ruby,
    settings: MessageSettings,
) -> Result<RString, Error> {
    let parent = settings.parent;
    let dialog = describe(ruby, parent, move |parent| {
        async_message_dialog_of(settings, parent)
    })?;
    crate::debug_text(ruby, &dialog)
}

/// Shows a sync message dialog, and answers the button pressed (rfd
/// `src/message_dialog.rs:81-84`). Other Ruby threads run meanwhile.
///
/// # Errors
///
/// As [`file_dialog`].
pub fn message_dialog(
    ruby: &Ruby,
    settings: MessageSettings,
) -> Result<MessageDialogResult, Error> {
    refuse_message(ruby, &settings)?;
    let parent = settings.parent;
    show(ruby, parent, move |parent| {
        message_dialog_of(settings, parent).show()
    })
}

/// Starts an async message dialog, and answers its future (rfd
/// `src/message_dialog.rs:147-150`), which [`Future::wait`] waits for.
///
/// On macOS a message without a parent window runs on a thread of its
/// own, from any thread (rfd `src/backend/macos/message_dialog.rs:172-183`).
///
/// # Errors
///
/// As [`async_file_dialog`].
pub fn async_message_dialog(ruby: &Ruby, settings: MessageSettings) -> Result<Future, Error> {
    refuse_message(ruby, &settings)?;
    let (refusal, needs_main_loop) = async_message_launch(settings.parent);
    refuse(ruby, refusal)?;
    let parent = settings.parent;
    let pending = make(ruby, parent, move |parent| {
        Output::result(async_message_dialog_of(settings, parent).show())
    })?;
    Ok(Future::new(pending, needs_main_loop))
}
