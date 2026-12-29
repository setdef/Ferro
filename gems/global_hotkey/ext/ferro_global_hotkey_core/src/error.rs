// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The failures the gem raises, built from the crates' errors with nothing
//! of Ruby's.

use std::io;
use std::str::FromStr;

use crossbeam_channel::{RecvError, RecvTimeoutError, TryRecvError};
use global_hotkey::hotkey::{Code, HotKeyParseError};

use crate::Panic;

/// What an `io::Error` carries into Ruby: its OS error code, if it has
/// one, and its text.
pub type OsError = (Option<i32>, String);

/// What the gem raises an exception for.
#[derive(Debug)]
pub enum Failure {
    /// One of global-hotkey's errors.
    Error(global_hotkey::Error),
    /// The error of a hotkey's text.
    Parse(HotKeyParseError),
    /// An error with no field: the path of its class under
    /// `Ferro::GlobalHotkey`, and its message, the crate's `Display` text.
    Fieldless { path: String, message: String },
}

impl Failure {
    /// An error with no field, of the class at `path`.
    pub fn new(path: impl Into<String>, message: impl Into<String>) -> Self {
        Self::Fieldless {
            path: path.into(),
            message: message.into(),
        }
    }
}

impl From<global_hotkey::Error> for Failure {
    fn from(error: global_hotkey::Error) -> Self {
        Self::Error(error)
    }
}

impl From<HotKeyParseError> for Failure {
    fn from(error: HotKeyParseError) -> Self {
        Self::Parse(error)
    }
}

/// The base `Error` for a panic inside global-hotkey.
#[must_use]
pub fn panicked(panic: &Panic) -> Failure {
    Failure::new("Error", format!("global-hotkey panicked: {}", panic.0))
}

/// What `error` carries into Ruby.
#[must_use]
pub fn os_error(error: &io::Error) -> OsError {
    (error.raw_os_error(), error.to_string())
}

/// The `io::Error` an `OsError` carries, rebuilt from its code, or, for
/// one without a code, from its text.
#[must_use]
pub fn io_error((code, text): OsError) -> io::Error {
    code.map_or_else(|| io::Error::other(text), io::Error::from_raw_os_error)
}

/// A value of one of global-hotkey's two error types, rebuilt: each
/// derives `Debug` and `thiserror`'s `Display`.
pub type Rebuilt = Box<dyn std::error::Error>;

/// What the three methods of std's `Error` answer for `error`, each error
/// as its `Display` text.
///
/// `description` and `cause` are deprecated, and bound all the same, as the
/// translation table's row for std's `Error` has it.
#[allow(deprecated)]
pub fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

/// The value a class stands for that is no variant but the base of some:
///
/// global-hotkey's `Error` and `hotkey::HotKeyParseError`, and crossbeam's
/// `TryRecvError` and `RecvTimeoutError`, whose subclasses are the
/// variants. A value of any of them answers std's `Error` as every variant
/// does, so one variant stands in.
#[must_use]
pub fn base_error(path: &str) -> Option<Rebuilt> {
    Some(match path {
        "Error" => Box::new(global_hotkey::Error::FailedToWatchMediaKeyEvent),
        "Hotkey::HotKeyParseError" => Box::new(HotKeyParseError::EmptyToken(String::new())),
        "GlobalHotKeyEventReceiver::TryRecvError" => Box::new(TryRecvError::Empty),
        "GlobalHotKeyEventReceiver::RecvTimeoutError" => Box::new(RecvTimeoutError::Timeout),
        _ => return None,
    })
}

/// The value of the error at `path` that has no field:
///
/// global-hotkey's unit variant, keyboard-types' `UnrecognizedCodeError`,
/// which global-hotkey does not re-export, so it comes from a failed
/// `Code::from_str`, and crossbeam's receive errors.
#[must_use]
pub fn unit_error(path: &str) -> Option<Rebuilt> {
    Some(match path {
        "Error::FailedToWatchMediaKeyEvent" => {
            Box::new(global_hotkey::Error::FailedToWatchMediaKeyEvent)
        }
        "Hotkey::UnrecognizedCodeError" => Box::new(Code::from_str("").err()?),
        "GlobalHotKeyEventReceiver::RecvError" => Box::new(RecvError),
        "GlobalHotKeyEventReceiver::TryRecvError::Empty" => Box::new(TryRecvError::Empty),
        "GlobalHotKeyEventReceiver::TryRecvError::Disconnected" => {
            Box::new(TryRecvError::Disconnected)
        }
        "GlobalHotKeyEventReceiver::RecvTimeoutError::Timeout" => {
            Box::new(RecvTimeoutError::Timeout)
        }
        "GlobalHotKeyEventReceiver::RecvTimeoutError::Disconnected" => {
            Box::new(RecvTimeoutError::Disconnected)
        }
        _ => return None,
    })
}

/// The `Debug` text of the error at `path` that has no field.
#[must_use]
pub fn unit_debug(path: &str) -> Option<String> {
    unit_error(path).map(|error| format!("{error:?}"))
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2022-2022 Tauri Programme within The Commons Conservancy
// SPDX-License-Identifier: Apache-2.0 OR MIT
// SPDX-SnippetComment: the Display and Debug texts of global-hotkey 0.11.0's
//   errors (src/error.rs:11-25, src/hotkey.rs:38-46), which these tests pin

#[cfg(test)]
mod tests {
    use super::{base_error, io_error, os_error, panicked, std_answers, unit_debug, unit_error};
    use crate::Panic;
    use global_hotkey::hotkey::{Code, HotKey, HotKeyParseError, Modifiers};
    use global_hotkey::Error;

    /// thiserror derives only `source` for global-hotkey's two error types,
    /// so each variant answers std's `description` text and, since no
    /// variant holds a source, no source or cause. `OsError` is transparent
    /// to its `io::Error`, which has none either.
    #[test]
    fn every_error_answers_the_defaults_of_stds_error() {
        let defaults = (
            "description() is deprecated; use Display".to_owned(),
            None,
            None,
        );
        let hotkey = HotKey::new(Some(Modifiers::SHIFT), Code::KeyA);
        for error in [
            Error::OsError(std::io::Error::from_raw_os_error(1)),
            Error::OsError(std::io::Error::other("no code")),
            Error::HotKeyParseError(HotKeyParseError::EmptyToken("a".to_owned())),
            Error::FailedToRegister("x".to_owned()),
            Error::FailedToUnRegister(hotkey),
            Error::AlreadyRegistered(hotkey),
            Error::FailedToWatchMediaKeyEvent,
        ] {
            assert_eq!(std_answers(&error), defaults, "{error:?}");
        }
        for error in [
            HotKeyParseError::UnsupportedKey("a".to_owned()),
            HotKeyParseError::EmptyToken("a".to_owned()),
            HotKeyParseError::InvalidFormat("a".to_owned()),
        ] {
            assert_eq!(std_answers(&error), defaults, "{error:?}");
        }
    }

    /// The four error types of other crates that global-hotkey hands out
    /// each have an empty `impl Error` (crossbeam-channel 0.5.17
    /// `src/err.rs:288`, `:299`, `:336`; keyboard-types 0.8.3
    /// `src/code.rs:954`), so each answers std's defaults too, and so does
    /// the class that stands for the base of each family.
    #[test]
    fn every_error_of_another_crate_answers_the_defaults_of_stds_error() {
        let defaults = (
            "description() is deprecated; use Display".to_owned(),
            None,
            None,
        );
        for path in [
            "Hotkey::UnrecognizedCodeError",
            "GlobalHotKeyEventReceiver::RecvError",
            "GlobalHotKeyEventReceiver::TryRecvError::Empty",
            "GlobalHotKeyEventReceiver::TryRecvError::Disconnected",
            "GlobalHotKeyEventReceiver::RecvTimeoutError::Timeout",
            "GlobalHotKeyEventReceiver::RecvTimeoutError::Disconnected",
        ] {
            let error = unit_error(path).expect(path);
            assert_eq!(std_answers(&*error), defaults, "{path}");
        }
        for path in [
            "Error",
            "Hotkey::HotKeyParseError",
            "GlobalHotKeyEventReceiver::TryRecvError",
            "GlobalHotKeyEventReceiver::RecvTimeoutError",
        ] {
            let error = base_error(path).expect(path);
            assert_eq!(std_answers(&*error), defaults, "{path}");
        }
        assert!(base_error("GlobalHotKeyEventReceiver::RecvError").is_none());
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer(Error);
        impl std::fmt::Display for Outer {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&self.0)
            }
        }
        let (_, source, cause) = std_answers(&Outer(Error::FailedToWatchMediaKeyEvent));
        assert_eq!(source.as_deref(), Some("Failed to watch media key event"));
        assert_eq!(cause, source);
    }

    /// global-hotkey's `Display` text for each variant, which is the Ruby
    /// exception's message. `HotKeyParseError`'s is the parse error's
    /// (`src/error.rs:15-16`).
    #[test]
    fn each_variant_has_global_hotkeys_display_text() {
        let hotkey = HotKey::new(Some(Modifiers::SHIFT), Code::KeyD);
        let os = std::io::Error::from_raw_os_error(1);
        let os_text = os.to_string();
        let debug = "HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }";
        for (error, text) in [
            (Error::OsError(os), os_text),
            (
                Error::HotKeyParseError(HotKeyParseError::EmptyToken("a++b".to_owned())),
                "Found empty token while parsing hotkey: a++b".to_owned(),
            ),
            (
                Error::FailedToRegister("Unknown scancode for F24".to_owned()),
                "Unable to register hotkey: Unknown scancode for F24".to_owned(),
            ),
            (
                Error::FailedToUnRegister(hotkey),
                format!("Failed to unregister hotkey: {debug}"),
            ),
            (
                Error::AlreadyRegistered(hotkey),
                format!("HotKey already registered: {debug}"),
            ),
            (
                Error::FailedToWatchMediaKeyEvent,
                "Failed to watch media key event".to_owned(),
            ),
        ] {
            assert_eq!(error.to_string(), text);
        }
    }

    #[test]
    fn each_parse_error_has_global_hotkeys_display_text() {
        for (error, text) in [
            (
                HotKeyParseError::UnsupportedKey("Nope".to_owned()),
                "Couldn't recognize \"Nope\" as a valid key for hotkey, if you feel like it should be, please report this to https://github.com/tauri-apps/muda",
            ),
            (
                HotKeyParseError::EmptyToken("a++b".to_owned()),
                "Found empty token while parsing hotkey: a++b",
            ),
            (
                HotKeyParseError::InvalidFormat("a+b+c".to_owned()),
                "Invalid hotkey format: \"a+b+c\", an hotkey should have the modifiers first and only one main key, for example: \"Shift + Alt + K\"",
            ),
        ] {
            assert_eq!(error.to_string(), text);
        }
    }

    /// An `io::Error` rebuilt from its code is the one the crate made
    /// from `last_os_error` (`macos/mod.rs:79`, `windows/mod.rs:74`),
    /// `Debug` text included; one without a code is rebuilt from its text.
    #[test]
    fn an_os_error_rebuilds_from_its_code_or_its_text() {
        let original = std::io::Error::from_raw_os_error(13);
        let rebuilt = io_error(os_error(&original));
        assert_eq!(format!("{rebuilt:?}"), format!("{original:?}"));
        assert_eq!(rebuilt.to_string(), original.to_string());
        let other = io_error((None, "no code".to_owned()));
        assert_eq!(
            format!("{:?}", Error::OsError(other)),
            "OsError(Custom { kind: Other, error: \"no code\" })"
        );
    }

    #[test]
    fn the_fieldless_error_types_have_their_crates_debug_text() {
        let texts = [
            (
                "Error::FailedToWatchMediaKeyEvent",
                "FailedToWatchMediaKeyEvent",
            ),
            ("Hotkey::UnrecognizedCodeError", "UnrecognizedCodeError"),
            ("GlobalHotKeyEventReceiver::RecvError", "RecvError"),
            ("GlobalHotKeyEventReceiver::TryRecvError::Empty", "Empty"),
            (
                "GlobalHotKeyEventReceiver::TryRecvError::Disconnected",
                "Disconnected",
            ),
            (
                "GlobalHotKeyEventReceiver::RecvTimeoutError::Timeout",
                "Timeout",
            ),
            (
                "GlobalHotKeyEventReceiver::RecvTimeoutError::Disconnected",
                "Disconnected",
            ),
        ];
        for (path, text) in texts {
            assert_eq!(unit_debug(path).as_deref(), Some(text));
        }
        assert_eq!(unit_debug("Error"), None);
    }

    #[test]
    fn a_variants_debug_text_shows_its_field() {
        assert_eq!(
            format!("{:?}", Error::FailedToRegister("F24".to_owned())),
            "FailedToRegister(\"F24\")"
        );
        let hotkey = HotKey::new(Some(Modifiers::SHIFT), Code::KeyD);
        assert_eq!(
            format!("{:?}", Error::AlreadyRegistered(hotkey)),
            "AlreadyRegistered(HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 })"
        );
        assert_eq!(
            format!("{:?}", HotKeyParseError::EmptyToken("a++b".to_owned())),
            "EmptyToken(\"a++b\")"
        );
        assert_eq!(
            format!(
                "{:?}",
                Error::HotKeyParseError(HotKeyParseError::UnsupportedKey("Nope".to_owned()))
            ),
            "HotKeyParseError(UnsupportedKey(\"Nope\"))"
        );
    }

    #[test]
    fn a_panic_reads_as_global_hotkeys() {
        let failure = panicked(&Panic("boom".to_owned()));
        assert_eq!(
            format!("{failure:?}"),
            "Fieldless { path: \"Error\", message: \"global-hotkey panicked: boom\" }"
        );
    }
}

// SPDX-SnippetEnd
