// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The failures the native layer hands Ruby, built from the crates' errors
//! with nothing of Ruby's.
//!
//! The message is always the source crate's own `Display` text, and the
//! field is the value a tuple variant carries, tagged by its kind.

use std::io;
use std::str::FromStr;

use crossbeam_channel::{RecvError, RecvTimeoutError, TryRecvError};
use global_hotkey::hotkey::{Code, HotKeyParseError};

use crate::hotkey::{parts, Parts};
use crate::Panic;

/// What an `io::Error` carries into Ruby: its OS error code, if it has
/// one, and its text.
pub type OsError = (Option<i32>, String);

/// What a `hotkey::HotKeyParseError` carries into Ruby: the path of its
/// variant's class under `Ferro::GlobalHotkey`, and the `String` the
/// variant holds.
pub type ParseParts = (String, String);

/// The value a tuple variant carries (`Error::FailedToRegister(String)`),
/// as it crosses into Ruby.
#[derive(Debug, PartialEq, Eq)]
pub enum Field {
    /// A unit variant, or no variant of the crate's.
    None,
    /// A `String`.
    Text(String),
    /// A `HotKey`, by its parts.
    HotKey(Parts),
    /// An `io::Error`.
    Os(OsError),
    /// A `hotkey::HotKeyParseError`, by its class path and its `String`.
    Parse(ParseParts),
}

/// Where a failure goes in Ruby: the class path under
/// `Ferro::GlobalHotkey`, the message, and the field its variant carries.
#[derive(Debug, PartialEq, Eq)]
pub struct Failure {
    pub path: String,
    pub message: String,
    pub field: Field,
}

impl Failure {
    pub fn new(path: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            path: path.into(),
            message: message.into(),
            field: Field::None,
        }
    }
}

/// The base `Error` for a panic inside global-hotkey.
#[must_use]
pub fn panicked(panic: &Panic) -> Failure {
    Failure::new("Error", format!("global-hotkey panicked: {}", panic.0))
}

/// Where one of global-hotkey's errors goes (`src/error.rs:9-25`), with
/// the field its variant carries. A variant a later global-hotkey adds
/// goes to the base class, since the enum is `#[non_exhaustive]`.
#[must_use]
pub fn classify(error: &global_hotkey::Error) -> Failure {
    use global_hotkey::Error as E;
    let text = |text: &String| Field::Text(text.clone());
    let (variant, field) = match error {
        E::OsError(io) => ("OsError", Field::Os((io.raw_os_error(), io.to_string()))),
        E::HotKeyParseError(found) => ("HotKeyParseError", Field::Parse(parse_parts(found))),
        E::FailedToRegister(found) => ("FailedToRegister", text(found)),
        E::FailedToUnRegister(hotkey) => ("FailedToUnRegister", Field::HotKey(parts(hotkey))),
        E::AlreadyRegistered(hotkey) => ("AlreadyRegistered", Field::HotKey(parts(hotkey))),
        E::FailedToWatchMediaKeyEvent => ("FailedToWatchMediaKeyEvent", Field::None),
        _ => ("", Field::None),
    };
    Failure {
        path: if variant.is_empty() {
            "Error".to_owned()
        } else {
            format!("Error::{variant}")
        },
        message: error.to_string(),
        field,
    }
}

/// The class path and the `String` of one of `hotkey::HotKeyParseError`'s
/// variants (`src/hotkey.rs:38-46`).
#[must_use]
pub fn parse_parts(error: &HotKeyParseError) -> ParseParts {
    let (variant, text) = match error {
        HotKeyParseError::UnsupportedKey(text) => ("UnsupportedKey", text),
        HotKeyParseError::EmptyToken(text) => ("EmptyToken", text),
        HotKeyParseError::InvalidFormat(text) => ("InvalidFormat", text),
    };
    (format!("Hotkey::HotKeyParseError::{variant}"), text.clone())
}

/// The `hotkey::HotKeyParseError` whose parts `parse_parts` gave, or
/// `None` for a path that names none of its variants.
#[must_use]
pub fn parse_error((path, text): ParseParts) -> Option<HotKeyParseError> {
    Some(match path.as_str() {
        "Hotkey::HotKeyParseError::UnsupportedKey" => HotKeyParseError::UnsupportedKey(text),
        "Hotkey::HotKeyParseError::EmptyToken" => HotKeyParseError::EmptyToken(text),
        "Hotkey::HotKeyParseError::InvalidFormat" => HotKeyParseError::InvalidFormat(text),
        _ => return None,
    })
}

/// Where one of `hotkey::HotKeyParseError`'s variants goes
/// (`src/hotkey.rs:38-46`), with the `String` each carries.
#[must_use]
pub fn classify_parse(error: &HotKeyParseError) -> Failure {
    let (path, text) = parse_parts(error);
    Failure {
        path,
        message: error.to_string(),
        field: Field::Text(text),
    }
}

/// The `io::Error` an `OsError` carries, rebuilt from its code, or, for
/// one without a code, from its text.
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

/// The value of a fieldless error type at `path`: keyboard-types'
/// `UnrecognizedCodeError`, which global-hotkey does not re-export, so it
/// comes from a failed `Code::from_str`, and crossbeam's receive errors.
#[must_use]
pub fn unit_error(path: &str) -> Option<Rebuilt> {
    Some(match path {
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

/// The `Debug` text of a fieldless error type at `path`.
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
    use super::{
        base_error, classify, classify_parse, io_error, panicked, parse_error, parse_parts,
        std_answers, unit_debug, unit_error, Failure, Field,
    };
    use crate::Panic;
    use global_hotkey::hotkey::{Code, HotKey, HotKeyParseError, Modifiers};
    use global_hotkey::Error;

    fn failure(path: &str, message: &str) -> Failure {
        Failure::new(path, message)
    }

    fn carrying(path: &str, message: &str, text: &str) -> Failure {
        Failure {
            field: Field::Text(text.to_owned()),
            ..failure(path, message)
        }
    }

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

    #[test]
    fn each_variant_goes_to_its_class_with_global_hotkeys_text_and_field() {
        let os = std::io::Error::from_raw_os_error(1);
        let os_text = os.to_string();
        let expected = Failure {
            field: Field::Os((Some(1), os_text.clone())),
            ..failure("Error::OsError", &os_text)
        };
        assert_eq!(classify(&Error::OsError(os)), expected);
        let coded = classify(&Error::OsError(std::io::Error::other("no code")));
        assert_eq!(coded.field, Field::Os((None, "no code".to_owned())));
        // 0.11.0's variant holds the parse error, and its message is the
        // parse error's (src/error.rs:15-16).
        assert_eq!(
            classify(&Error::HotKeyParseError(HotKeyParseError::EmptyToken(
                "a++b".to_owned()
            ))),
            Failure {
                field: Field::Parse((
                    "Hotkey::HotKeyParseError::EmptyToken".to_owned(),
                    "a++b".to_owned()
                )),
                ..failure(
                    "Error::HotKeyParseError",
                    "Found empty token while parsing hotkey: a++b"
                )
            }
        );
        assert_eq!(
            classify(&Error::FailedToRegister(
                "Unknown scancode for F24".to_owned()
            )),
            carrying(
                "Error::FailedToRegister",
                "Unable to register hotkey: Unknown scancode for F24",
                "Unknown scancode for F24"
            )
        );
        assert_eq!(
            classify(&Error::FailedToWatchMediaKeyEvent),
            failure(
                "Error::FailedToWatchMediaKeyEvent",
                "Failed to watch media key event"
            )
        );
    }

    #[test]
    fn the_variants_with_a_hotkey_carry_it_and_its_debug_text() {
        let hotkey = HotKey::new(Some(Modifiers::SHIFT), Code::KeyD);
        let unregister = classify(&Error::FailedToUnRegister(hotkey));
        assert_eq!(unregister.path, "Error::FailedToUnRegister");
        assert_eq!(
            unregister.message,
            "Failed to unregister hotkey: HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }"
        );
        assert_eq!(
            unregister.field,
            Field::HotKey((0x200, "KeyD".to_owned(), false, 33_554_454))
        );

        let already = classify(&Error::AlreadyRegistered(hotkey));
        assert_eq!(already.path, "Error::AlreadyRegistered");
        assert_eq!(
            already.message,
            "HotKey already registered: HotKey { mods: Modifiers(SHIFT), key: KeyD, repeat: false, id: 33554454 }"
        );
        assert_eq!(already.field, unregister.field);
    }

    #[test]
    fn each_parse_error_goes_to_its_class_with_global_hotkeys_text_and_field() {
        assert_eq!(
            classify_parse(&HotKeyParseError::UnsupportedKey("Nope".to_owned())),
            carrying(
                "Hotkey::HotKeyParseError::UnsupportedKey",
                "Couldn't recognize \"Nope\" as a valid key for hotkey, if you feel like it should be, please report this to https://github.com/tauri-apps/muda",
                "Nope"
            )
        );
        assert_eq!(
            classify_parse(&HotKeyParseError::EmptyToken("a++b".to_owned())),
            carrying(
                "Hotkey::HotKeyParseError::EmptyToken",
                "Found empty token while parsing hotkey: a++b",
                "a++b"
            )
        );
        assert_eq!(
            classify_parse(&HotKeyParseError::InvalidFormat("a+b+c".to_owned())),
            carrying(
                "Hotkey::HotKeyParseError::InvalidFormat",
                "Invalid hotkey format: \"a+b+c\", an hotkey should have the modifiers first and only one main key, for example: \"Shift + Alt + K\"",
                "a+b+c"
            )
        );
    }

    /// An `io::Error` rebuilt from its code is the one the crate made
    /// from `last_os_error` (`macos/mod.rs:79`, `windows/mod.rs:74`),
    /// `Debug` text included; one without a code is rebuilt from its text.
    #[test]
    fn an_os_error_rebuilds_from_its_code_or_its_text() {
        let original = std::io::Error::from_raw_os_error(13);
        let rebuilt = io_error((original.raw_os_error(), original.to_string()));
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

    /// Each parse error's parts rebuild the same variant, and a path that
    /// names no variant rebuilds none.
    #[test]
    fn a_parse_errors_parts_rebuild_it() {
        let errors = [
            HotKeyParseError::UnsupportedKey("Nope".to_owned()),
            HotKeyParseError::EmptyToken("a++b".to_owned()),
            HotKeyParseError::InvalidFormat("a+b+c".to_owned()),
        ];
        for error in errors {
            let rebuilt = parse_error(parse_parts(&error)).expect("a variant's path");
            assert_eq!(format!("{rebuilt:?}"), format!("{error:?}"));
        }
        assert!(parse_error(("Hotkey::HotKeyParseError".to_owned(), String::new())).is_none());
    }

    #[test]
    fn a_panic_reads_as_global_hotkeys() {
        assert_eq!(
            panicked(&Panic("boom".to_owned())),
            failure("Error", "global-hotkey panicked: boom")
        );
    }
}

// SPDX-SnippetEnd
