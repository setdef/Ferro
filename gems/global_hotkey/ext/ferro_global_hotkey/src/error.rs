// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! The failures the native layer hands Ruby, and the `Debug`
//! text of each error type, rebuilt from its field.
//!
//! A function that can fail returns `[:ok, value]` or
//! `[:error, path, message, field]`, and the Ruby side raises the class at
//! `path` under `Ferro::GlobalHotkey`. Building the exception in Ruby keeps
//! its constructor, its field, and its docs in one place. The message is
//! always the source crate's own `Display` text, and the field is the
//! value a tuple variant carries, tagged by its kind.

use std::io;
use std::str::FromStr;

use crossbeam_channel::{RecvError, RecvTimeoutError, TryRecvError};
use global_hotkey::hotkey::{Code, HotKeyParseError};
use magnus::{Error, IntoValue, RArray, RString, Ruby, TryConvert, Value};

use crate::hotkey::{hotkey, parts, Parts};
use crate::{shielded, Panic};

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
pub fn panicked(panic: &Panic) -> Failure {
    Failure::new("Error", format!("global-hotkey panicked: {}", panic.0))
}

/// Where one of global-hotkey's errors goes (`src/error.rs:9-25`), with
/// the field its variant carries. A variant a later global-hotkey adds
/// goes to the base class, since the enum is `#[non_exhaustive]`.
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
fn parse_error((path, text): ParseParts) -> Option<HotKeyParseError> {
    Some(match path.as_str() {
        "Hotkey::HotKeyParseError::UnsupportedKey" => HotKeyParseError::UnsupportedKey(text),
        "Hotkey::HotKeyParseError::EmptyToken" => HotKeyParseError::EmptyToken(text),
        "Hotkey::HotKeyParseError::InvalidFormat" => HotKeyParseError::InvalidFormat(text),
        _ => return None,
    })
}

/// Where one of `hotkey::HotKeyParseError`'s variants goes
/// (`src/hotkey.rs:38-46`), with the `String` each carries.
pub fn classify_parse(error: &HotKeyParseError) -> Failure {
    let (path, text) = parse_parts(error);
    Failure {
        path,
        message: error.to_string(),
        field: Field::Text(text),
    }
}

/// `[:ok, value]`.
pub fn ok(ruby: &Ruby, value: impl IntoValue) -> RArray {
    let tag: Value = ruby.to_symbol("ok").into_value_with(ruby);
    ruby.ary_new_from_values(&[tag, value.into_value_with(ruby)])
}

/// The field as Ruby reads it: `nil`, `[:text, string]`,
/// `[:hotkey, parts]`, `[:os, code, text]`, or `[:parse, path, text]`.
fn field_value(ruby: &Ruby, field: Field) -> Value {
    let tag = |name: &str| ruby.to_symbol(name).into_value_with(ruby);
    let tagged = |values: &[Value]| ruby.ary_new_from_values(values).into_value_with(ruby);
    match field {
        Field::None => ruby.qnil().into_value_with(ruby),
        Field::Text(text) => tagged(&[tag("text"), text.into_value_with(ruby)]),
        Field::HotKey(parts) => tagged(&[tag("hotkey"), parts.into_value_with(ruby)]),
        Field::Os((code, text)) => tagged(&[
            tag("os"),
            code.into_value_with(ruby),
            text.into_value_with(ruby),
        ]),
        Field::Parse((path, text)) => tagged(&[
            tag("parse"),
            path.into_value_with(ruby),
            text.into_value_with(ruby),
        ]),
    }
}

/// `[:error, path, message, field]`, `field` being what `field_value`
/// makes of the value the variant carries.
pub fn error(ruby: &Ruby, failure: Failure) -> RArray {
    let values: [Value; 4] = [
        ruby.to_symbol("error").into_value_with(ruby),
        failure.path.into_value_with(ruby),
        failure.message.into_value_with(ruby),
        field_value(ruby, failure.field),
    ];
    ruby.ary_new_from_values(&values)
}

/// `[:ok, value]` or `[:error, ...]` for `result`.
pub fn settle<T: IntoValue>(ruby: &Ruby, result: Result<T, Failure>) -> RArray {
    match result {
        Ok(value) => ok(ruby, value),
        Err(failure) => error(ruby, failure),
    }
}

/// The `io::Error` an `OsError` carries, rebuilt from its code, or, for
/// one without a code, from its text.
fn io_error((code, text): OsError) -> io::Error {
    code.map_or_else(|| io::Error::other(text), io::Error::from_raw_os_error)
}

/// A value of one of global-hotkey's two error types, rebuilt: each
/// derives `Debug` and `thiserror`'s `Display`.
type Rebuilt = Box<dyn std::error::Error>;

/// The global-hotkey value the error class at `path` under
/// `Ferro::GlobalHotkey` stands for, rebuilt from `value`, the field its
/// variant carries (`nil` for a unit variant), or `None` for a path that
/// names no variant of `Error` (`src/error.rs:10-25`) or
/// `hotkey::HotKeyParseError` (`src/hotkey.rs:38-46`). magnus raises
/// `TypeError` for a field of the wrong type, `nil` included.
fn rebuild(ruby: &Ruby, path: &str, value: Value) -> Result<Option<Rebuilt>, Error> {
    use global_hotkey::Error as E;
    use HotKeyParseError as P;
    let text = || String::try_convert(value);
    let rebuilt = || {
        hotkey(Parts::try_convert(value)?)
            .map_err(|failure| Error::new(ruby.exception_type_error(), failure.message))
    };
    let error = |error: E| -> Result<Option<Rebuilt>, Error> { Ok(Some(Box::new(error))) };
    let parse = |error: P| -> Result<Option<Rebuilt>, Error> { Ok(Some(Box::new(error))) };
    match path {
        "Error::OsError" => error(E::OsError(io_error(OsError::try_convert(value)?))),
        "Error::HotKeyParseError" => {
            let inner = parse_error(ParseParts::try_convert(value)?).ok_or_else(|| {
                Error::new(
                    ruby.exception_type_error(),
                    "the field is no variant of Hotkey::HotKeyParseError",
                )
            })?;
            error(E::HotKeyParseError(inner))
        }
        "Error::FailedToRegister" => error(E::FailedToRegister(text()?)),
        "Error::FailedToUnRegister" => error(E::FailedToUnRegister(rebuilt()?)),
        "Error::AlreadyRegistered" => error(E::AlreadyRegistered(rebuilt()?)),
        "Error::FailedToWatchMediaKeyEvent" => error(E::FailedToWatchMediaKeyEvent),
        "Hotkey::HotKeyParseError::UnsupportedKey" => parse(P::UnsupportedKey(text()?)),
        "Hotkey::HotKeyParseError::EmptyToken" => parse(P::EmptyToken(text()?)),
        "Hotkey::HotKeyParseError::InvalidFormat" => parse(P::InvalidFormat(text()?)),
        _ => Ok(None),
    }
}

/// The `Debug` text of the error class at `path` under
/// `Ferro::GlobalHotkey`, rebuilt from `value`, the field its variant
/// carries (`nil` for a unit variant): global-hotkey's derived `Debug`
/// (`src/error.rs:11`, `src/hotkey.rs:38`), keyboard-types'
/// (`src/code.rs:947`), and crossbeam's (`src/err.rs:53-74`). magnus
/// raises `TypeError` for a field of the wrong type, `nil` included, and
/// so does a path that names no error type with a `Debug`.
pub fn error_debug(ruby: &Ruby, path: RString, value: Option<Value>) -> Result<String, Error> {
    let value = value.unwrap_or_else(|| ruby.qnil().into_value_with(ruby));
    let path = path.to_string()?;
    shielded(ruby, || {
        if let Some(rebuilt) = rebuild(ruby, &path, value)? {
            return Ok(format!("{rebuilt:?}"));
        }
        unit_debug(&path).ok_or_else(|| {
            Error::new(
                ruby.exception_type_error(),
                format!("{path} is no error type with a Debug"),
            )
        })
    })
}

/// The `Display` text of the error class at `path` under
/// `Ferro::GlobalHotkey`, which global-hotkey's `thiserror` derive writes
/// from `value`, the field its variant carries (`src/error.rs:13-24`,
/// `src/hotkey.rs:40-45`): the message a variant built in Ruby takes, as
/// Rust's value has it. Raises `TypeError` as `error_debug` does.
pub fn error_display(ruby: &Ruby, path: RString, value: Value) -> Result<String, Error> {
    let path = path.to_string()?;
    shielded(ruby, || {
        rebuild(ruby, &path, value)?.map_or_else(
            || {
                Err(Error::new(
                    ruby.exception_type_error(),
                    format!("{path} is no variant of global-hotkey's errors"),
                ))
            },
            |rebuilt| Ok(rebuilt.to_string()),
        )
    })
}

/// What the three methods of std's `Error` answer for `error`, each error
/// as its `Display` text. `description` and `cause` are deprecated, and
/// bound all the same, as the translation table's row for std's `Error`
/// has it.
#[allow(deprecated)]
fn std_answers(error: &dyn std::error::Error) -> (String, Option<String>, Option<String>) {
    (
        error.description().to_owned(),
        error.source().map(ToString::to_string),
        error.cause().map(ToString::to_string),
    )
}

/// What std's `Error` answers for the error class at `path` under
/// `Ferro::GlobalHotkey`, rebuilt from `value` as `error_display` does:
/// `description`, then `source` and `cause`. The classes that stand for no
/// variant (`base_error`) answer as a variant does. A `source` or `cause`
/// that is an error is raised as the gem's base `Error`, since the gem has
/// no Ruby value for one; none of global-hotkey's two types' variants has a
/// source (`src/error.rs:10-25`, `src/hotkey.rs:38-46`: no field is
/// `source`, nor `#[source]` or `#[from]` but `OsError`'s, which is
/// transparent to an `io::Error` with none), and the four types of other
/// crates that `unit_error` builds have an empty `impl Error`
/// (crossbeam-channel 0.5.17 `src/err.rs`, keyboard-types 0.8.3
/// `src/code.rs:954`). Raises `TypeError` as `error_debug` does.
pub fn error_std(ruby: &Ruby, path: RString, value: Option<Value>) -> Result<RArray, Error> {
    let value = value.unwrap_or_else(|| ruby.qnil().into_value_with(ruby));
    let path = path.to_string()?;
    shielded(ruby, || {
        let rebuilt: Rebuilt = match base_error(&path).or_else(|| unit_error(&path)) {
            Some(rebuilt) => rebuilt,
            None => rebuild(ruby, &path, value)?.ok_or_else(|| {
                Error::new(
                    ruby.exception_type_error(),
                    format!("{path} is no variant of global-hotkey's errors"),
                )
            })?,
        };
        let (description, source, cause) = std_answers(&*rebuilt);
        if let Some(held) = source.or(cause) {
            return Err(Error::new(
                crate::base_error(ruby)?,
                format!("global-hotkey's {path} answered an error the gem has no Ruby value for: {held}"),
            ));
        }
        Ok(ruby.ary_new_from_values(&[
            ruby.str_new(&description).into_value_with(ruby),
            ruby.qnil().into_value_with(ruby),
            ruby.qnil().into_value_with(ruby),
        ]))
    })
}

/// The value a class stands for that is no variant but the base of some:
/// global-hotkey's `Error` and `hotkey::HotKeyParseError`, and crossbeam's
/// `TryRecvError` and `RecvTimeoutError`, whose subclasses are the variants.
/// A value of any of them answers std's `Error` as every variant does, so
/// one variant stands in.
fn base_error(path: &str) -> Option<Rebuilt> {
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
fn unit_error(path: &str) -> Option<Rebuilt> {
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
fn unit_debug(path: &str) -> Option<String> {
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
