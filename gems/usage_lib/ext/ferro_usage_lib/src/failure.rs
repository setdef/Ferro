// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's errors as Ruby reads them: `UsageErr` (`src/error.rs:10-169`),
//! `EnumParseError` (`:6-8`), and the `miette` module's `Error` and
//! `MietteError` (`src/miette.rs:104-176`), with the `SourceSpan` and
//! `NamedSource` they carry (`:11-77`).
//!
//! A failure crosses as `[:error, path, message, debug, fields]`: the class
//! path under `Ferro::UsageLib`, the crate's `Display` and `Debug` texts, and
//! the variant's fields in the crate's order, each a plain value or a tagged
//! Array (`Field`). Ruby builds the exception. An error built in Ruby crosses
//! back as its path and fields, and `rebuild` makes the Rust value again to
//! give its texts.

use std::io;
use std::path::{Path, PathBuf};

use magnus::{
    function, prelude::*, Error, IntoValue, RArray, RModule, RString, Ruby, Symbol, TryConvert,
    Value,
};
use usage::error::{EnumParseError, UsageErr};
use usage::miette::{self, MietteError, NamedSource, SourceSpan};

use crate::diagnostic::{self, Report};
use crate::Panic;

/// One field of an error variant.
#[derive(Debug, PartialEq, Eq, Clone)]
pub enum Field {
    /// No Ruby value.
    Nil,
    /// What the `Diagnostic` methods answered for the error that holds a
    /// value only usage makes, tera's or the hidden `kdl` module's
    /// (`reported`). The Ruby field reads `nil`, and the exception keeps
    /// the report.
    Report(Box<Report>),
    /// A `String`.
    Text(String),
    /// A `PathBuf`'s bytes, which a Ruby String holds as they are
    /// (`path_bytes`).
    Path(Vec<u8>),
    /// A `usize`.
    Int(usize),
    /// A `Vec<String>`.
    Names(Vec<String>),
    /// A `FromUtf8Error`'s bytes.
    Bytes(Vec<u8>),
    /// A `SourceSpan`, by its offset and length.
    Span(usize, usize),
    /// A `NamedSource<String>`, by its name and source.
    Named(String, String),
    /// An `io::Error`, by its OS error code and its text.
    Io(Option<i32>, String),
    /// An error of usage's held inside another: a `MietteError`, an
    /// `EnumParseError`, or the `UsageErr` a `miette::Error` holds.
    Error(Box<Failure>),
}

/// Where a failure goes in Ruby: the class path under `Ferro::UsageLib`, the
/// message, the `Debug` text, and the fields its variant carries.
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct Failure {
    pub path: String,
    pub message: String,
    pub debug: String,
    pub fields: Vec<Field>,
}

impl Failure {
    /// The base `Error` for a panic inside usage.
    pub fn panicked(panic: &Panic) -> Self {
        Self {
            path: "Error".to_owned(),
            message: format!("usage panicked: {}", panic.0),
            debug: String::new(),
            fields: Vec::new(),
        }
    }

    /// The `ArgumentError` a known panic raises with the panic's text, as
    /// translation.md's error rule has it.
    pub fn refused(panic: &Panic) -> Self {
        Self::argument_error(panic.0.clone())
    }

    /// An `ArgumentError` with `message`: an input the gem refuses before
    /// the crate reads it.
    pub fn argument_error(message: String) -> Self {
        Self {
            path: "ArgumentError".to_owned(),
            message,
            debug: String::new(),
            fields: Vec::new(),
        }
    }

    /// The `[:error, path, message, debug, fields]` Ruby reads.
    pub fn to_ruby(&self, ruby: &Ruby) -> Result<RArray, Error> {
        let fields = ruby.ary_new();
        for field in &self.fields {
            fields.push(field_value(ruby, field)?)?;
        }
        Ok(ruby.ary_new_from_values(&[
            ruby.to_symbol("error").as_value(),
            ruby.str_new(&self.path).as_value(),
            ruby.str_new(&self.message).as_value(),
            ruby.str_new(&self.debug).as_value(),
            fields.as_value(),
        ]))
    }
}

/// A tagged Array: `[tag, values...]`.
fn tagged(ruby: &Ruby, tag: &str, values: &[Value]) -> Value {
    let array = ruby.ary_new_from_values(&[ruby.to_symbol(tag).as_value()]);
    for value in values {
        // An Array just made has room for any number of values.
        let _ = array.push(*value);
    }
    array.as_value()
}

/// A field as Ruby reads it: `nil`, a String, an Integer, or a tagged
/// Array (`[:names, [...]]`, `[:bytes, binary]`, `[:span, offset, len]`,
/// `[:named, name, source]`, `[:io, code, text]`, `[:path, bytes]`,
/// `[:error, ...]`).
fn field_value(ruby: &Ruby, field: &Field) -> Result<Value, Error> {
    Ok(match field {
        Field::Nil => ruby.qnil().as_value(),
        Field::Text(text) => ruby.str_new(text).as_value(),
        Field::Path(bytes) => tagged(ruby, "path", &[ruby.str_from_slice(bytes).as_value()]),
        Field::Int(number) => (*number).into_value_with(ruby),
        Field::Names(names) => tagged(
            ruby,
            "names",
            &[ruby
                .ary_from_iter(names.iter().map(|name| ruby.str_new(name)))
                .as_value()],
        ),
        Field::Bytes(bytes) => tagged(ruby, "bytes", &[ruby.str_from_slice(bytes).as_value()]),
        Field::Span(offset, len) => tagged(
            ruby,
            "span",
            &[
                (*offset).into_value_with(ruby),
                (*len).into_value_with(ruby),
            ],
        ),
        Field::Named(name, source) => tagged(
            ruby,
            "named",
            &[
                ruby.str_new(name).as_value(),
                ruby.str_new(source).as_value(),
            ],
        ),
        Field::Io(code, text) => tagged(
            ruby,
            "io",
            &[(*code).into_value_with(ruby), ruby.str_new(text).as_value()],
        ),
        Field::Error(failure) => failure.to_ruby(ruby)?.as_value(),
        Field::Report(report) => diagnostic::to_ruby(ruby, report)?,
    })
}

/// The bytes of `path`: on Unix the ones the operating system has, which
/// need not be UTF-8; elsewhere its text, as Ruby's `Dir` gives it.
#[cfg(unix)]
fn path_bytes(path: &Path) -> Vec<u8> {
    use std::os::unix::ffi::OsStrExt;
    path.as_os_str().as_bytes().to_vec()
}

#[cfg(not(unix))]
fn path_bytes(path: &Path) -> Vec<u8> {
    path.to_string_lossy().into_owned().into_bytes()
}

/// The path of `bytes`, as `path_bytes` makes them.
#[cfg(unix)]
fn path_from(bytes: &[u8]) -> PathBuf {
    use std::os::unix::ffi::OsStringExt;
    std::ffi::OsString::from_vec(bytes.to_vec()).into()
}

#[cfg(not(unix))]
fn path_from(bytes: &[u8]) -> PathBuf {
    PathBuf::from(String::from_utf8_lossy(bytes).into_owned())
}

/// A `SourceSpan` as a field.
fn span(span: SourceSpan) -> Field {
    Field::Span(span.offset(), span.len())
}

/// An `io::Error` as a field.
fn io_field(error: &io::Error) -> Field {
    Field::Io(error.raw_os_error(), error.to_string())
}

/// A failure of the class at `path`, with `error`'s texts.
fn failure_of(
    path: &str,
    error: &(impl std::fmt::Display + std::fmt::Debug),
    fields: Vec<Field>,
) -> Failure {
    Failure {
        path: path.to_owned(),
        message: error.to_string(),
        debug: format!("{error:?}"),
        fields,
    }
}

/// `MietteError` (`src/miette.rs:104-119`), whose one field is private:
/// its message is its `Display` text.
pub fn miette_error(error: &MietteError) -> Failure {
    failure_of(
        "Miette::MietteError",
        error,
        vec![Field::Text(error.to_string())],
    )
}

/// `EnumParseError` (`src/error.rs:6-8`).
pub fn enum_parse_error(error: &EnumParseError) -> Failure {
    failure_of(
        "Error::EnumParseError",
        error,
        vec![Field::Text(error.0.clone())],
    )
}

/// The report of an error whose field holds a value no Ruby value stands
/// for, so the native layer cannot rebuild it later, as `error_report`
/// would: the answers of its `Diagnostic` methods, taken now.
fn reported(error: &UsageErr) -> Field {
    crate::capture(|| Report::of(error))
        .ok()
        .and_then(Result::ok)
        .map_or(Field::Nil, |report| Field::Report(Box::new(report)))
}

/// Where one of usage's `UsageErr` variants goes (`src/error.rs:20-169`),
/// with the fields it carries. A variant a later usage adds goes to
/// `UsageErr` itself, since the enum is `#[non_exhaustive]`.
pub fn classify(error: &UsageErr) -> Failure {
    use Field::{Int, Text};
    use UsageErr as E;
    let text = |value: &String| Text(value.clone());
    let (variant, fields): (&str, Vec<Field>) = match error {
        E::InvalidFlag {
            token,
            reason,
            span: at,
            input,
        } => (
            "InvalidFlag",
            vec![text(token), text(reason), span(*at), text(input)],
        ),
        E::MissingFlag(name) => ("MissingFlag", vec![text(name)]),
        E::DuplicateFlag(name) => ("DuplicateFlag", vec![text(name)]),
        E::MissingGroup { group, members } => ("MissingGroup", vec![text(group), text(members)]),
        E::InvalidInput(message, at, source) => (
            "InvalidInput",
            vec![
                text(message),
                span(*at),
                Field::Named(source.name().to_owned(), source.inner().clone()),
            ],
        ),
        E::InvalidSpec(message) => ("InvalidSpec", vec![text(message)]),
        E::MissingArg(name) => ("MissingArg", vec![text(name)]),
        E::MissingClauseArg {
            clause,
            instance,
            arg,
        } => (
            "MissingClauseArg",
            vec![text(clause), Int(*instance), text(arg)],
        ),
        E::MissingSubcommand(command, choices) => {
            ("MissingSubcommand", vec![text(command), text(choices)])
        }
        E::ArgRequiresDoubleDash(name) => ("ArgRequiresDoubleDash", vec![text(name)]),
        E::Help(page) => ("Help", vec![text(page)]),
        E::Version(version) => ("Version", vec![text(version)]),
        E::Miette(inner) => ("Miette", vec![Field::Error(Box::new(miette_error(inner)))]),
        E::IO(inner) => ("IO", vec![io_field(inner)]),
        E::Strum(inner) => (
            "Strum",
            vec![Field::Error(Box::new(enum_parse_error(inner)))],
        ),
        E::FromUtf8Error(inner) => (
            "FromUtf8Error",
            vec![Field::Bytes(inner.as_bytes().to_vec())],
        ),
        // usage has the variant only with tera, which cli-help brings
        // (src/error.rs:88-90).
        #[cfg(feature = "cli-help")]
        E::TeraError(_) => ("TeraError", vec![reported(error)]),
        E::KdlError(_) => ("KdlError", vec![reported(error)]),
        E::FileError(inner, path) => (
            "FileError",
            vec![io_field(inner), Field::Path(path_bytes(path))],
        ),
        E::ShellError(message) => ("ShellError", vec![text(message)]),
        E::VarArgTooFew { name, min, got } => {
            ("VarArgTooFew", vec![text(name), Int(*min), Int(*got)])
        }
        E::VarArgTooMany { name, max, got } => {
            ("VarArgTooMany", vec![text(name), Int(*max), Int(*got)])
        }
        E::VarFlagTooFew { name, min, got } => {
            ("VarFlagTooFew", vec![text(name), Int(*min), Int(*got)])
        }
        E::VarFlagTooMany { name, max, got } => {
            ("VarFlagTooMany", vec![text(name), Int(*max), Int(*got)])
        }
        E::InvalidPath(path) => ("InvalidPath", vec![text(path)]),
        E::InvalidView(message) => ("InvalidView", vec![text(message)]),
        E::InvalidOutput(message) => ("InvalidOutput", vec![text(message)]),
        E::InvalidValue {
            name,
            value,
            reason,
        } => ("InvalidValue", vec![text(name), text(value), text(reason)]),
        E::UnsupportedShell(shell) => ("UnsupportedShell", vec![text(shell)]),
        E::MissingMountOutput(run) => ("MissingMountOutput", vec![text(run)]),
        E::UnknownEnv { prefix, names } => (
            "UnknownEnv",
            vec![text(prefix), Field::Names(names.clone())],
        ),
        _ => ("", Vec::new()),
    };
    let path = if variant.is_empty() {
        "Error::UsageErr".to_owned()
    } else {
        format!("Error::UsageErr::{variant}")
    };
    failure_of(&path, error, fields)
}

/// `miette::Error` (`src/miette.rs:121-170`), whose one field is the
/// `UsageErr` or `MietteError` it boxes, or `nil` for another error type.
/// Its `Debug` text renders a `UsageErr`'s diagnostic (`:145-164`).
pub fn classify_miette(error: &miette::Error) -> Failure {
    let inner = error
        .downcast_ref::<UsageErr>()
        .map(classify)
        .or_else(|| error.downcast_ref::<MietteError>().map(miette_error))
        .map_or(Field::Nil, |failure| Field::Error(Box::new(failure)));
    failure_of("Miette::Error", error, vec![inner])
}

/// A field Ruby gave, read back.
fn field_from(value: Value) -> Result<Field, Error> {
    if value.is_nil() {
        return Ok(Field::Nil);
    }
    if let Some(text) = RString::from_value(value) {
        return Ok(Field::Text(text.to_string()?));
    }
    let Some(array) = RArray::from_value(value) else {
        return Ok(Field::Int(usize::try_convert(value)?));
    };
    let tag: Symbol = array.entry(0)?;
    Ok(match tag.name()?.as_ref() {
        "names" => Field::Names(array.entry(1)?),
        "bytes" => Field::Bytes(array.entry(1)?),
        "path" => Field::Path(array.entry(1)?),
        "span" => Field::Span(array.entry(1)?, array.entry(2)?),
        "named" => Field::Named(array.entry(1)?, array.entry(2)?),
        "io" => Field::Io(array.entry(1)?, array.entry(2)?),
        _ => {
            let path: String = array.entry(1)?;
            let fields: RArray = array.entry(2)?;
            Field::Error(Box::new(Failure {
                path,
                message: String::new(),
                debug: String::new(),
                fields: fields_from(fields)?,
            }))
        }
    })
}

/// Fields Ruby gave, read back.
pub fn fields_from(fields: RArray) -> Result<Vec<Field>, Error> {
    fields.into_iter().map(field_from).collect()
}

/// A field's text, or `None` for a field of another kind.
fn as_text(field: &Field) -> Option<String> {
    match field {
        Field::Text(text) => Some(text.clone()),
        _ => None,
    }
}

/// The `io::Error` a field stands for: from its OS error code, or from
/// its text when it has none.
fn as_io(field: &Field) -> Option<io::Error> {
    match field {
        Field::Io(code, text) => Some(code.map_or_else(
            || io::Error::other(text.clone()),
            io::Error::from_raw_os_error,
        )),
        _ => None,
    }
}

/// The fields of an error built in Ruby, read by position.
struct Reading<'a>(&'a [Field]);

impl Reading<'_> {
    fn text(&self, at: usize) -> Option<String> {
        self.0.get(at).and_then(as_text)
    }

    fn path(&self, at: usize) -> Option<PathBuf> {
        match self.0.get(at) {
            Some(Field::Path(bytes)) => Some(path_from(bytes)),
            _ => None,
        }
    }

    fn int(&self, at: usize) -> Option<usize> {
        match self.0.get(at) {
            Some(Field::Int(number)) => Some(*number),
            _ => None,
        }
    }

    fn span(&self, at: usize) -> Option<SourceSpan> {
        match self.0.get(at) {
            Some(Field::Span(offset, len)) => Some(SourceSpan::from((*offset, *len))),
            _ => None,
        }
    }

    /// The text of the inner error at `at`, if it is of the class at `path`.
    fn inner(&self, at: usize, path: &str) -> Option<String> {
        match self.0.get(at) {
            Some(Field::Error(failure)) if failure.path == path => {
                failure.fields.first().and_then(as_text)
            }
            _ => None,
        }
    }

    fn io(&self, at: usize) -> Option<io::Error> {
        self.0.get(at).and_then(as_io)
    }
}

/// The variant of `UsageErr` named `variant` whose one field is a
/// `String`, holding `text`.
fn one_string(variant: &str, text: String) -> Option<UsageErr> {
    use UsageErr as E;
    Some(match variant {
        "MissingFlag" => E::MissingFlag(text),
        "DuplicateFlag" => E::DuplicateFlag(text),
        "InvalidSpec" => E::InvalidSpec(text),
        "MissingArg" => E::MissingArg(text),
        "ArgRequiresDoubleDash" => E::ArgRequiresDoubleDash(text),
        "Help" => E::Help(text),
        "Version" => E::Version(text),
        "ShellError" => E::ShellError(text),
        "InvalidPath" => E::InvalidPath(text),
        "InvalidView" => E::InvalidView(text),
        "InvalidOutput" => E::InvalidOutput(text),
        "UnsupportedShell" => E::UnsupportedShell(text),
        "MissingMountOutput" => E::MissingMountOutput(text),
        _ => return None,
    })
}

/// The variant of `UsageErr` named `variant`, rebuilt from `fields`, or
/// `None`.
fn usage_err(variant: &str, fields: &Reading<'_>) -> Option<UsageErr> {
    use UsageErr as E;
    let at = |n| fields.text(n);
    Some(match variant {
        "InvalidFlag" => E::InvalidFlag {
            token: at(0)?,
            reason: at(1)?,
            span: fields.span(2)?,
            input: at(3)?,
        },
        "MissingGroup" => E::MissingGroup {
            group: at(0)?,
            members: at(1)?,
        },
        "InvalidInput" => {
            let Some(Field::Named(name, source)) = fields.0.get(2) else {
                return None;
            };
            E::InvalidInput(
                at(0)?,
                fields.span(1)?,
                NamedSource::new(name, source.clone()),
            )
        }
        "MissingClauseArg" => E::MissingClauseArg {
            clause: at(0)?,
            instance: fields.int(1)?,
            arg: at(2)?,
        },
        "MissingSubcommand" => E::MissingSubcommand(at(0)?, at(1)?),
        "Miette" => E::Miette(MietteError::new(fields.inner(0, "Miette::MietteError")?)),
        "IO" => E::IO(fields.io(0)?),
        "Strum" => E::Strum(EnumParseError(fields.inner(0, "Error::EnumParseError")?)),
        "FromUtf8Error" => match fields.0.first() {
            Some(Field::Bytes(bytes)) => E::FromUtf8Error(String::from_utf8(bytes.clone()).err()?),
            _ => return None,
        },
        "FileError" => E::FileError(fields.io(0)?, fields.path(1)?),
        "InvalidValue" => E::InvalidValue {
            name: at(0)?,
            value: at(1)?,
            reason: at(2)?,
        },
        "UnknownEnv" => match fields.0.get(1) {
            Some(Field::Names(names)) => E::UnknownEnv {
                prefix: at(0)?,
                names: names.clone(),
            },
            _ => return None,
        },
        _ => return counted(variant, fields).or_else(|| one_string(variant, at(0)?)),
    })
}

/// The variadic count variants of `UsageErr`, rebuilt from `fields`.
fn counted(variant: &str, fields: &Reading<'_>) -> Option<UsageErr> {
    use UsageErr as E;
    let (name, bound, got) = (fields.text(0), fields.int(1), fields.int(2));
    Some(match variant {
        "VarArgTooFew" => E::VarArgTooFew {
            name: name?,
            min: bound?,
            got: got?,
        },
        "VarArgTooMany" => E::VarArgTooMany {
            name: name?,
            max: bound?,
            got: got?,
        },
        "VarFlagTooFew" => E::VarFlagTooFew {
            name: name?,
            min: bound?,
            got: got?,
        },
        "VarFlagTooMany" => E::VarFlagTooMany {
            name: name?,
            max: bound?,
            got: got?,
        },
        _ => return None,
    })
}

/// The `UsageErr` the class at `path` stands for, rebuilt from its
/// fields, or `None`: what a writer takes from a Ruby exception.
pub fn usage_err_of(path: &str, fields: &[Field]) -> Option<UsageErr> {
    usage_err(path.strip_prefix("Error::UsageErr::")?, &Reading(fields))
}

/// The usage error the class at `path` stands for, rebuilt from its
/// fields, or `None` when the path names no variant usage can be given,
/// or a field is of the wrong kind.
pub fn rebuild(path: &str, fields: &[Field]) -> Option<Box<dyn std::error::Error>> {
    let reading = Reading(fields);
    match path {
        "Miette::MietteError" => Some(Box::new(MietteError::new(reading.text(0)?))),
        "Error::EnumParseError" => Some(Box::new(EnumParseError(reading.text(0)?))),
        _ => {
            let variant = path.strip_prefix("Error::UsageErr::")?;
            Some(Box::new(usage_err(variant, &reading)?))
        }
    }
}

/// `Native.error_texts(path, fields)`: the `Display` and `Debug` texts of
/// the error an exception built in Ruby stands for, or `nil` when the
/// native layer cannot rebuild it, as for a field of the wrong kind.
fn error_texts(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields = fields_from(fields)?;
    let rebuilt = crate::capture(move || {
        rebuild(&path, &fields).map(|error| (error.to_string(), format!("{error:?}")))
    });
    Ok(match rebuilt {
        Ok(Some((message, debug))) => ruby
            .ary_new_from_values(&[
                ruby.str_new(&message).as_value(),
                ruby.str_new(&debug).as_value(),
            ])
            .as_value(),
        _ => ruby.qnil().as_value(),
    })
}

/// `SourceSpan`'s and `SourceOffset`'s `Debug` texts
/// (`src/miette.rs:11-24`), and `NamedSource`'s (`:56-60`).
fn span_debug(offset: usize, len: usize) -> String {
    format!("{:?}", SourceSpan::from((offset, len)))
}

fn offset_debug(offset: usize) -> String {
    format!("{:?}", miette::SourceOffset::from(offset))
}

fn named_source_debug(name: String, source: String) -> String {
    format!("{:?}", NamedSource::new(name, source))
}

pub fn init(_ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_texts", function!(error_texts, 2))?;
    native.define_singleton_method("span_debug", function!(span_debug, 2))?;
    native.define_singleton_method("offset_debug", function!(offset_debug, 1))?;
    native.define_singleton_method("named_source_debug", function!(named_source_debug, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{classify, classify_miette, rebuild, Field};
    use crate::diagnostic::Source;
    use usage::error::UsageErr;

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    // SPDX-License-Identifier: MIT
    // SPDX-SnippetComment: the Display texts of usage-lib 7.6.0's UsageErr
    //   (src/error.rs:20-169), which the Ruby classes take as messages

    #[test]
    fn each_variant_keeps_the_crates_text() {
        let flag = UsageErr::InvalidFlag {
            token: "--x".into(),
            reason: "nope".into(),
            span: (0, 3).into(),
            input: "--x".into(),
        };
        assert_eq!(classify(&flag).message, "Invalid flag `--x`: nope");
        assert_eq!(classify(&flag).path, "Error::UsageErr::InvalidFlag");
        assert_eq!(
            classify(&UsageErr::MissingFlag("name".into())).message,
            "Missing required flag: --name <name>"
        );
        assert_eq!(
            classify(&UsageErr::MissingArg("run".into())).message,
            "Missing required arg: <run>"
        );
        let env = UsageErr::UnknownEnv {
            prefix: "P_".into(),
            names: vec!["P_A".into(), "P_B".into()],
        };
        assert_eq!(
            classify(&env).message,
            "Unknown environment variables under P_: P_A, P_B"
        );
    }

    // SPDX-SnippetEnd

    #[test]
    fn a_struct_variant_crosses_with_its_fields_in_order() {
        let error = UsageErr::VarArgTooFew {
            name: "x".into(),
            min: 2,
            got: 1,
        };
        assert_eq!(
            classify(&error).fields,
            vec![Field::Text("x".into()), Field::Int(2), Field::Int(1)]
        );
    }

    #[test]
    fn a_rebuilt_error_has_the_texts_of_the_original() {
        for error in [
            UsageErr::InvalidFlag {
                token: "-q".into(),
                reason: "why".into(),
                span: (1, 2).into(),
                input: "a -q".into(),
            },
            UsageErr::FileError(std::io::Error::from_raw_os_error(2), "missing.kdl".into()),
            UsageErr::FromUtf8Error(String::from_utf8(vec![0xff]).unwrap_err()),
            UsageErr::UnknownEnv {
                prefix: "P_".into(),
                names: vec!["P_A".into()],
            },
        ] {
            let failure = classify(&error);
            let rebuilt = rebuild(&failure.path, &failure.fields).unwrap();
            assert_eq!(rebuilt.to_string(), failure.message);
            assert_eq!(format!("{rebuilt:?}"), failure.debug);
        }
    }

    /// `UsageErr::FileError`'s path (`src/error.rs:100`) crosses as the bytes
    /// the operating system has, and a rebuilt error has the same `Debug`
    /// text, which spells the bytes out.
    #[cfg(unix)]
    #[test]
    fn a_path_that_is_not_utf8_keeps_its_bytes() {
        use std::os::unix::ffi::OsStringExt;
        let path: std::path::PathBuf = std::ffi::OsString::from_vec(b"a\xffb.kdl".to_vec()).into();
        let failure = classify(&UsageErr::FileError(
            std::io::Error::from_raw_os_error(2),
            path,
        ));
        assert_eq!(failure.fields[1], Field::Path(b"a\xffb.kdl".to_vec()));
        let rebuilt = rebuild(&failure.path, &failure.fields).unwrap();
        assert_eq!(format!("{rebuilt:?}"), failure.debug);
        assert!(failure.debug.contains("a\\xFFb.kdl"), "{}", failure.debug);
    }

    #[test]
    fn a_miette_error_holds_the_usage_error_it_boxes() {
        let boxed: usage::miette::Error = UsageErr::MissingArg("run".into()).into();
        let failure = classify_miette(&boxed);
        assert_eq!(failure.path, "Miette::Error");
        assert_eq!(failure.message, "Missing required arg: <run>");
        let Some(Field::Error(inner)) = failure.fields.first() else {
            panic!("no inner error");
        };
        assert_eq!(inner.path, "Error::UsageErr::MissingArg");
        let message = classify_miette(&usage::miette::Error::msg("plain"));
        let Some(Field::Error(inner)) = message.fields.first() else {
            panic!("no inner error");
        };
        assert_eq!(inner.path, "Miette::MietteError");
    }

    /// An error that holds a value only usage makes crosses with what its
    /// `Diagnostic` methods answered, since `rebuild` cannot make it again.
    #[test]
    fn a_kdl_error_crosses_with_its_report() {
        let error = "flag {".parse::<usage::Spec>().unwrap_err();
        let failure = classify(&error);
        assert_eq!(failure.path, "Error::UsageErr::KdlError");
        let [Field::Report(report)] = failure.fields.as_slice() else {
            panic!("no report: {:?}", failure.fields);
        };
        let related = report.related.as_ref().unwrap();
        assert_eq!(related[0].message, "No closing '}' for child block");
        assert_eq!(related[0].source, Some(Source::Text("flag {".to_owned())));
    }

    /// A `TeraError` crosses the same way, with the message tera gave. Only
    /// usage-lib's Markdown renderer returns one, so this test, which runs in
    /// every build with cli-help, is what reaches the arm in the others.
    #[cfg(feature = "cli-help")]
    #[test]
    fn a_tera_error_crosses_with_its_report() {
        let error = UsageErr::TeraError(tera::Error::message("the template failed"));
        let failure = classify(&error);
        assert_eq!(failure.path, "Error::UsageErr::TeraError");
        assert_eq!(failure.message, "the template failed");
        let [Field::Report(report)] = failure.fields.as_slice() else {
            panic!("no report: {:?}", failure.fields);
        };
        assert_eq!(report.message, "the template failed");
        assert_eq!(report.related, None);
    }

    #[test]
    fn a_field_of_the_wrong_kind_rebuilds_nothing() {
        assert!(rebuild("Error::UsageErr::MissingFlag", &[Field::Int(1)]).is_none());
        assert!(rebuild("Error::UsageErr::KdlError", &[Field::Nil]).is_none());
    }
}
