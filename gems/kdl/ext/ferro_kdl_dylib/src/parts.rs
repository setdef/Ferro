// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! kdl's values as plain Strings, Integers, and Arrays.
//!
//! The gem's Ruby makes its objects from them and takes objects apart into
//! them. ferro-kdl's
//! extension answers and reads them, and `values.rs` turns whole Ruby
//! objects into the crate's values through them.

use std::sync::{Arc, OnceLock};

use ferro_kdl_core::capture;
use ferro_kdl_core::diagnostic::Answers;
use kdl::{
    de, KdlDiagnostic, KdlDocumentFormat, KdlEntryFormat, KdlError, KdlNodeFormat, KdlValue,
    NodeKey,
};
use magnus::{prelude::*, Error, Ruby, TryConvert, Value};
use miette::{Diagnostic, Severity};

use crate::native::{NativeDeError, NativeIdentifier};
use crate::raise::{base_error, span_of, Raise};

/// A variant of `KdlValue`, as Ruby names it by position: the variant's
/// place in the enum's declaration, which is also the order the derived
/// `PartialOrd` sorts them in.
const STRING: usize = 0;

const INTEGER: usize = 1;

const FLOAT: usize = 2;

const BOOL: usize = 3;

const NULL: usize = 4;

/// The `KdlValue` `pair` stands for, `[tag, field]`.
///
/// # Errors
///
/// The error magnus raises for a field that is not what its variant holds.
pub fn value_of((tag, field): (usize, Value)) -> Result<KdlValue, Error> {
    Ok(match tag {
        STRING => KdlValue::String(String::try_convert(field)?),
        INTEGER => KdlValue::Integer(i128::try_convert(field)?),
        FLOAT => KdlValue::Float(f64::try_convert(field)?),
        BOOL => KdlValue::Bool(bool::try_convert(field)?),
        _ => KdlValue::Null,
    })
}

/// `value` as `[tag, field]`, with the field a new String, an Integer, a
/// Float, `true` or `false`, or `nil` for `Null`.
#[must_use]
pub fn value(ruby: &Ruby, value: &KdlValue) -> Value {
    let (tag, field) = match value {
        KdlValue::String(text) => (STRING, ruby.str_new(text).as_value()),
        KdlValue::Integer(integer) => (INTEGER, ruby.into_value(*integer)),
        KdlValue::Float(float) => (FLOAT, ruby.into_value(*float)),
        KdlValue::Bool(boolean) => (BOOL, ruby.into_value(*boolean)),
        KdlValue::Null => (NULL, ruby.qnil().as_value()),
    };
    ruby.ary_new_from_values(&[ruby.into_value(tag), field])
        .as_value()
}

/// The `NodeKey` `(tag, field)` stands for: `Key` is 0 and holds a
/// `Native::Identifier`, and `Index` is 1 and holds an Integer.
///
/// # Errors
///
/// The error magnus raises for a field that is not what its variant holds.
pub fn key_of((tag, field): (usize, Value)) -> Result<NodeKey, Error> {
    Ok(if tag == 0 {
        NodeKey::Key(<&NativeIdentifier>::try_convert(field)?.0.clone())
    } else {
        NodeKey::Index(usize::try_convert(field)?)
    })
}

/// A `KdlDocumentFormat`'s two texts, in the order the crate declares them.
#[must_use]
pub fn document_format(format: &KdlDocumentFormat) -> (String, String) {
    (format.leading.clone(), format.trailing.clone())
}

/// A `KdlNodeFormat`'s eight texts, in the order the crate declares them.
#[must_use]
pub fn node_format(format: &KdlNodeFormat) -> Vec<String> {
    vec![
        format.leading.clone(),
        format.before_ty_name.clone(),
        format.after_ty_name.clone(),
        format.after_ty.clone(),
        format.before_children.clone(),
        format.before_terminator.clone(),
        format.terminator.clone(),
        format.trailing.clone(),
    ]
}

/// The `KdlNodeFormat` with these eight texts, in the order the crate
/// declares them.
///
/// # Errors
///
/// `ArgumentError` for another number of texts.
pub fn node_format_of(ruby: &Ruby, fields: Vec<String>) -> Result<KdlNodeFormat, Error> {
    let [leading, before_ty_name, after_ty_name, after_ty, before_children, before_terminator, terminator, trailing] =
        <[String; 8]>::try_from(fields).map_err(|fields| {
            Error::new(
                ruby.exception_arg_error(),
                format!("a node's format has 8 fields, not {}", fields.len()),
            )
        })?;
    Ok(KdlNodeFormat {
        leading,
        before_ty_name,
        after_ty_name,
        after_ty,
        before_children,
        before_terminator,
        terminator,
        trailing,
    })
}

/// A `KdlEntryFormat`'s eight texts, in the order the crate declares them,
/// and `autoformat_keep`.
#[must_use]
pub fn entry_format(format: &KdlEntryFormat) -> (Vec<String>, bool) {
    let texts = vec![
        format.value_repr.clone(),
        format.leading.clone(),
        format.trailing.clone(),
        format.after_ty.clone(),
        format.before_ty_name.clone(),
        format.after_ty_name.clone(),
        format.after_key.clone(),
        format.after_eq.clone(),
    ];
    (texts, format.autoformat_keep)
}

/// The `KdlEntryFormat` with these eight texts, in the order the crate
/// declares them, and `autoformat_keep`.
///
/// # Errors
///
/// `ArgumentError` for another number of texts.
pub fn entry_format_of(
    ruby: &Ruby,
    texts: Vec<String>,
    autoformat_keep: bool,
) -> Result<KdlEntryFormat, Error> {
    let [value_repr, leading, trailing, after_ty, before_ty_name, after_ty_name, after_key, after_eq] =
        <[String; 8]>::try_from(texts).map_err(|texts| {
            Error::new(
                ruby.exception_arg_error(),
                format!("an entry's format has 8 texts, not {}", texts.len()),
            )
        })?;
    Ok(KdlEntryFormat {
        value_repr,
        leading,
        trailing,
        after_ty,
        before_ty_name,
        after_ty_name,
        after_key,
        after_eq,
        autoformat_keep,
    })
}

/// `[input, diagnostics]` for the error kdl returned.
#[must_use]
pub fn error(ruby: &Ruby, error: &KdlError) -> Value {
    let diagnostics = ruby.ary_from_iter(error.diagnostics.iter().map(|d| diagnostic(ruby, d)));
    ruby.ary_new_from_values(&[
        ruby.str_new(&error.input).as_value(),
        diagnostics.as_value(),
    ])
    .as_value()
}

/// One diagnostic as its six fields: the three optional texts as Strings or
/// `nil`, the severity as a Symbol named for miette's variant, and the span
/// as the byte offset and length miette's `SourceSpan` holds.
#[must_use]
pub fn diagnostic(ruby: &Ruby, diagnostic: &KdlDiagnostic) -> Value {
    let text = |field: &Option<String>| -> Value {
        field.as_deref().map_or_else(
            || ruby.qnil().as_value(),
            |text| ruby.str_new(text).as_value(),
        )
    };
    // miette's `Severity` is not re-exported by kdl, so it is read by its
    // `Debug` text, which for a fieldless enum is the variant's name
    // (miette 7.6.0 `src/protocol.rs:186-198`).
    let severity = ruby.to_symbol(format!("{:?}", diagnostic.severity));
    ruby.ary_new_from_values(&[
        text(&diagnostic.message),
        text(&diagnostic.label),
        text(&diagnostic.help),
        severity.as_value(),
        ruby.into_value(diagnostic.span.offset()),
        ruby.into_value(diagnostic.span.len()),
    ])
    .as_value()
}

/// A `KdlDiagnostic` as Ruby makes one: its input, and the six fields
/// `diagnostic` answers for it.
#[must_use]
pub fn whole_diagnostic(ruby: &Ruby, whole: &KdlDiagnostic) -> Value {
    ruby.ary_new_from_values(&[
        ruby.str_new(&whole.input).as_value(),
        diagnostic(ruby, whole),
    ])
    .as_value()
}

/// A diagnostic as Ruby sends it: `input`, the span's `first`, `second`,
/// and `shape` (`ferro_kdl_core`'s `span.rs`), `message`, `label`, `help`,
/// and the severity's name.
pub type Fields = (
    String,
    usize,
    usize,
    usize,
    Option<String>,
    Option<String>,
    Option<String>,
    String,
);

/// The severity named `name`, one of the three variants of miette's
/// `Severity` (miette 7.6.0 `src/protocol.rs:186-198`). Anything else is
/// refused with `ArgumentError`, since the enum has no other value.
fn severity(ruby: &Ruby, name: &str) -> Result<Severity, Error> {
    match name {
        "Advice" => Ok(Severity::Advice),
        "Warning" => Ok(Severity::Warning),
        "Error" => Ok(Severity::Error),
        _ => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no severity named {name}; miette's Severity is Advice, Warning, or Error"),
        )),
    }
}

/// The `KdlDiagnostic` that `fields` stand for, a struct literal as Rust
/// code builds one (`src/error.rs:67-86`).
///
/// # Errors
///
/// `ArgumentError` for a severity miette lacks, and `RangeError` for a span
/// miette panics on.
pub fn diagnostic_of(ruby: &Ruby, fields: Fields) -> Result<KdlDiagnostic, Error> {
    let (input, first, second, shape, message, label, help, name) = fields;
    Ok(KdlDiagnostic {
        input: Arc::new(input),
        span: span_of(ruby, first, second, shape)?.source_span(),
        message,
        label,
        help,
        severity: severity(ruby, &name)?,
    })
}

/// The `KdlError` that the text and each diagnostic's fields stand for, a
/// struct literal as Rust code builds one (`src/error.rs:36-43`).
///
/// # Errors
///
/// As `diagnostic_of`'s.
pub fn error_of(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<KdlError, Error> {
    let diagnostics = diagnostics
        .into_iter()
        .map(|fields| diagnostic_of(ruby, fields))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(KdlError {
        input: Arc::new(input),
        diagnostics,
    })
}

/// What miette's `Diagnostic` answers for `diagnostic`, as the Array that
/// `Diagnosis` reads (`lib/ferro/kdl/internal/diagnosis.rb`).
///
/// # Errors
///
/// The gem's base `Error`, for a panic or an answer the gem has no Ruby
/// value for.
pub fn answers(ruby: &Ruby, diagnostic: &dyn Diagnostic) -> Result<Value, Error> {
    let answered = capture(|| Answers::of(diagnostic))
        .map_err(|panic| panic.into_error(ruby))?
        .map_err(|message| match base_error(ruby) {
            Ok(class) => Error::new(class, message),
            Err(error) => error,
        })?;
    let text = |text: Option<String>| -> Value {
        text.map_or_else(
            || ruby.qnil().as_value(),
            |text| ruby.str_new(&text).as_value(),
        )
    };
    let labels = match answered.labels {
        None => ruby.qnil().as_value(),
        Some(labels) => {
            let array = ruby.ary_new();
            for labeled in labels {
                array.push(ruby.ary_new_from_values(&[
                    text(labeled.label().map(str::to_owned)),
                    ruby.into_value(labeled.offset()),
                    ruby.into_value(labeled.len()),
                    ruby.into_value(labeled.primary()),
                ]))?;
            }
            array.as_value()
        }
    };
    let related = match answered.related {
        None => ruby.qnil().as_value(),
        Some(related) => {
            let array = ruby.ary_new();
            for diagnostic in &related {
                array.push(whole_diagnostic(ruby, diagnostic))?;
            }
            array.as_value()
        }
    };
    let source = answered.diagnostic_source.as_ref().map_or_else(
        || ruby.qnil().as_value(),
        |diagnostic| whole_diagnostic(ruby, diagnostic),
    );
    // miette's `Severity` is read by its `Debug` text, the variant's
    // name, as `diagnostic` reads one.
    let severity = answered.severity.map_or_else(
        || ruby.qnil().as_value(),
        |severity| ruby.to_symbol(format!("{severity:?}")).as_value(),
    );
    Ok(ruby
        .ary_new_from_values(&[
            text(answered.code),
            severity,
            text(answered.help),
            text(answered.url),
            text(answered.source_code),
            labels,
            related,
            source,
        ])
        .as_value())
}

/// What Ruby makes a `De::Error` from.
///
/// Its `Display` text, its `span` as `[offset, length]` or `nil`, its
/// `diagnostic` as `whole_diagnostic` gives one, or `nil`, its derived
/// `Debug` text (`src/de.rs:213-283`), what miette's `Diagnostic` answers for
/// it (`:287-313`), and the error itself, as a frozen `Native::DeError`.
///
/// # Errors
///
/// The gem's base `Error`, for a panic or an answer the gem has no Ruby
/// value for.
pub fn de_error(ruby: &Ruby, error: de::Error) -> Result<Value, Error> {
    let (message, span, diagnostic, debug) = capture(|| {
        (
            error.to_string(),
            error.span(),
            error.diagnostic(),
            format!("{error:?}"),
        )
    })
    .map_err(|panic| panic.into_error(ruby))?;
    let span = span.map_or_else(
        || ruby.qnil().as_value(),
        |span| {
            ruby.ary_new_from_values(&[ruby.into_value(span.offset()), ruby.into_value(span.len())])
                .as_value()
        },
    );
    let diagnostic = diagnostic.map_or_else(
        || ruby.qnil().as_value(),
        |diagnostic| whole_diagnostic(ruby, &diagnostic),
    );
    let answers = answers(ruby, &error)?;
    let native = ruby.obj_wrap(NativeDeError(OnceLock::from(error)));
    native.freeze();
    Ok(ruby
        .ary_new_from_values(&[
            ruby.str_new(&message).as_value(),
            span,
            diagnostic,
            ruby.str_new(&debug).as_value(),
            answers,
            native.as_value(),
        ])
        .as_value())
}
