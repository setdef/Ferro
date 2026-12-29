// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! rfd's four builders, made from the settings a Ruby builder kept
//! (`gems/rfd/docs/contributors/design.md`, "Replay"), their terminal calls,
//! and the inputs rfd is known to panic on.
//!
//! The extension's `dialogs.rs` converts the settings from Ruby.

use std::ffi::CString;
use std::path::{Path, PathBuf};

use rfd::{
    AsyncFileDialog, AsyncMessageDialog, FileDialog, MessageButtons, MessageDialog, MessageLevel,
};

use crate::future::{Output, Pending};
use crate::handles::{Parent, ParentSpec};
use crate::platform;

/// A file dialog's settings, converted to Rust values. The default is rfd's
/// `FileDialog::new()`.
#[derive(Clone, Debug, Default)]
pub struct FileSettings {
    pub filters: Vec<(String, Vec<String>)>,
    pub directory: Option<PathBuf>,
    pub file_name: Option<String>,
    pub title: Option<String>,
    pub parent: Option<ParentSpec>,
    pub can_create_directories: Option<bool>,
    pub show_hidden_files: Option<bool>,
    pub format_label: Option<String>,
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2022 Bartłomiej Maryńczak
// SPDX-License-Identifier: MIT
// SPDX-SnippetComment: the CString conversions of rfd 0.18.0's
//   From<&Filter> for portal::FileFilter (src/backend/xdg_desktop_portal.rs:47-65)

/// The text rfd's portal backend panics with for a filter named `name` with
/// `extensions`, if it panics.
///
/// It unwraps `CString::new` on the name, then on `*.{extension}` for each
/// extension but `*` and the empty one (rfd
/// `src/backend/xdg_desktop_portal.rs:47-65`), and `Result::unwrap` panics with
/// its own words and the `NulError`'s `Debug`.
#[must_use]
pub fn filter_panic(name: &str, extensions: &[String]) -> Option<String> {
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

/// The text rfd's GTK3 backend panics with for `text`, if it panics.
///
/// It unwraps `CString::new` on a file dialog's title (rfd
/// `src/backend/gtk3/file_dialog/dialog_ffi.rs:26`) and on a message's custom
/// labels, title, and description (`message_dialog.rs:44-82`).
///
/// It does so on GTK's thread, inside a `GLib` callback, an `extern "C"`
/// frame, so the panic aborts the process rather than unwinding, and only a
/// refusal beforehand keeps Ruby alive
/// (`gems/rfd/docs/contributors/design.md`, "Inputs rfd is known to panic
/// on").
#[must_use]
pub fn text_panic(text: &[u8]) -> Option<String> {
    CString::new(text)
        .err()
        .map(|error| format!("called `Result::unwrap()` on an `Err` value: {error:?}"))
}

/// The text glib panics with when rfd's GTK4 backend opens a pick dialog in
/// `directory` with a `file_name` that holds a NUL byte, if it panics.
///
/// rfd joins the two and hands the path to `gio::File::for_path` (rfd
/// `src/backend/gtk4.rs:96-98`, `:160-169`), and glib's conversion of a path to
/// a C string expects no NUL byte (glib 0.22.11 `src/translate.rs:735-743`),
/// with no debug assertion around it.
///
/// The panic happens in a task on GTK's thread, which glib catches; rfd then
/// panics on the calling thread with "GTK4 dialog task was dropped"
/// (`gtk4.rs:71`, `:93`).
#[must_use]
pub fn path_panic(directory: &Path, file_name: &str) -> Option<String> {
    CString::new(directory.join(file_name).as_os_str().as_encoded_bytes())
        .err()
        .map(|error| format!("Invalid path with NUL bytes: {error:?}"))
}

/// rfd's `FileDialog` with these settings and `parent`, the one `settings`
/// describes, set through rfd's own setters (rfd `src/file_dialog.rs:37-134`).
///
/// The settings move into rfd's setters, which take their text as `impl
/// Into<String>`, so each text is copied from Ruby once.
#[must_use]
pub fn file_dialog_of(settings: FileSettings, parent: Option<&Parent>) -> FileDialog {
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
#[must_use]
pub fn async_file_dialog_of(settings: FileSettings, parent: Option<&Parent>) -> AsyncFileDialog {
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

/// A terminal call of a file dialog.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum FileOp {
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

/// What a sync file dialog returned.
pub enum Picked {
    One(Option<PathBuf>),
    Many(Option<Vec<PathBuf>>),
}

impl Picked {
    /// Runs `op` on `dialog` (rfd `src/file_dialog.rs:143-202`).
    #[must_use]
    pub fn run(op: FileOp, dialog: FileDialog) -> Self {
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
}

/// Starts rfd's future for `op` (rfd `src/file_dialog.rs:314-383`).
///
/// The call to rfd happens here, not when the future is first polled, since on
/// macOS that call opens the dialog (`gems/rfd/docs/contributors/design.md`,
/// "Futures").
pub fn start(op: FileOp, dialog: AsyncFileDialog) -> Pending {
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

/// A message dialog's settings, converted to Rust values. The default is rfd's
/// `MessageDialog::new()`.
#[derive(Clone, Debug, Default)]
pub struct MessageSettings {
    pub level: MessageLevel,
    pub title: Option<String>,
    pub description: Option<String>,
    pub buttons: MessageButtons,
    pub parent: Option<ParentSpec>,
}

/// A custom set's labels, in the order rfd's GTK3 backend converts them
/// (`backend/gtk3/message_dialog.rs:44-75`); none for a standard set.
#[must_use]
pub fn labels(buttons: &MessageButtons) -> Vec<&str> {
    match buttons {
        MessageButtons::OkCustom(ok) => vec![ok.as_str()],
        MessageButtons::OkCancelCustom(ok, cancel) => vec![ok.as_str(), cancel.as_str()],
        MessageButtons::YesNoCancelCustom(yes, no, cancel) => {
            vec![yes.as_str(), no.as_str(), cancel.as_str()]
        }
        _ => vec![],
    }
}

/// rfd's `MessageDialog` with these settings and `parent` (rfd
/// `src/message_dialog.rs:28-80`). The settings move into rfd's setters, as
/// `file_dialog_of` moves a file dialog's.
#[must_use]
pub fn message_dialog_of(settings: MessageSettings, parent: Option<&Parent>) -> MessageDialog {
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
#[must_use]
pub fn async_message_dialog_of(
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

/// Whether an async message dialog with `parent` attaches to a window.
///
/// It follows rfd's macOS backend, which decides by the window handle alone, so
/// a parent that answered only a display runs rfd's free alert
/// (`src/backend/macos/message_dialog.rs:172-183`).
#[must_use]
pub fn attaches(parent: Option<ParentSpec>) -> bool {
    parent.is_some_and(|parent| parent.has_window())
}

/// What `async_message_dialog` decides from its parent before it starts: the
/// refusal rfd's fallback would make, and whether the future finishes on the
/// main thread's run loop.
///
/// The call site takes both from here, so a test of this function tests the
/// call site's decision.
#[must_use]
pub fn async_message_launch(parent: Option<ParentSpec>) -> (Option<&'static str>, bool) {
    let attaches = attaches(parent);
    (
        platform::refuse_async(attaches),
        platform::needs_main_loop(attaches),
    )
}

#[cfg(test)]
mod tests {
    use super::{async_message_launch, attaches, filter_panic, labels, path_panic, text_panic};
    use crate::handles::ParentSpec;
    use ferro_raw_window_handle_core::{DisplayNumbers, WindowNumbers};
    use std::ffi::CString;

    /// A parent that answers an `AppKit` display and no window.
    const fn display_only() -> ParentSpec {
        ParentSpec {
            window: None,
            display: Some(DisplayNumbers::AppKit {}),
        }
    }

    /// rfd's macOS backend shows a message as a sheet only when its parent
    /// has a window (`src/backend/macos/message_dialog.rs:172-183`); a
    /// parent with a display alone runs rfd's free alert.
    #[test]
    fn a_message_attaches_only_to_a_parent_with_a_window() {
        let window = WindowNumbers::AppKit { window_number: 7 };
        assert!(attaches(Some(ParentSpec::of_window(window))));
        assert!(!attaches(Some(display_only())));
        assert!(!attaches(None));
    }

    /// The call site's decision: only a parent with a window finishes on
    /// the main loop, and none refuses (the test runs off the main
    /// thread with no application, where a window parent would refuse on
    /// macOS).
    #[test]
    fn an_async_message_launch_follows_the_window_of_its_parent() {
        let window = ParentSpec::of_window(WindowNumbers::AppKit { window_number: 7 });
        assert_eq!(
            async_message_launch(Some(window)).1,
            cfg!(target_os = "macos")
        );
        assert!(!async_message_launch(Some(display_only())).1);
        assert_eq!(async_message_launch(Some(display_only())).0, None);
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
