// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! What miette's `Diagnostic` answers for an error, as an Array
//! (`ferro_usage_lib_core`'s `diagnostic.rs`).

use ferro_usage_lib_core::diagnostic::{Report, Source};
use magnus::{prelude::*, Error, Ruby, Value};

/// The report Ruby reads, as an Array.
///
/// It is `[message, code, severity, help,
/// url, source, labels, related, diagnostic_source]`, with `nil` for each
/// `None`, `source` as a String or `[:named, name, text]`, `labels` as
/// `[label, offset, len, primary]` each, `severity` as a Symbol, and
/// `related` and `diagnostic_source` as the same Array for each of theirs
/// (`lib/ferro/usage_lib/internal/diagnosis.rb`).
///
/// # Errors
///
/// An exception raised as Ruby makes the Array.
pub fn to_ruby(ruby: &Ruby, report: &Report) -> Result<Value, Error> {
    let text = |text: &Option<String>| -> Value {
        text.as_deref().map_or_else(
            || ruby.qnil().as_value(),
            |text| ruby.str_new(text).as_value(),
        )
    };
    let source = match &report.source {
        None => ruby.qnil().as_value(),
        Some(Source::Text(text)) => ruby.str_new(text).as_value(),
        Some(Source::Named(name, text)) => ruby
            .ary_new_from_values(&[
                ruby.to_symbol("named").as_value(),
                ruby.str_new(name).as_value(),
                ruby.str_new(text).as_value(),
            ])
            .as_value(),
    };
    let labels = match &report.labels {
        None => ruby.qnil().as_value(),
        Some(labels) => {
            let array = ruby.ary_new();
            for labeled in labels {
                array.push(ruby.ary_new_from_values(&[
                    text(&labeled.text),
                    ruby.into_value(labeled.offset),
                    ruby.into_value(labeled.len),
                    ruby.into_value(labeled.primary),
                ]))?;
            }
            array.as_value()
        }
    };
    let related = match &report.related {
        None => ruby.qnil().as_value(),
        Some(related) => {
            let array = ruby.ary_new();
            for item in related {
                array.push(to_ruby(ruby, item)?)?;
            }
            array.as_value()
        }
    };
    let diagnostic_source = match &report.diagnostic_source {
        None => ruby.qnil().as_value(),
        Some(item) => to_ruby(ruby, item)?,
    };
    let severity = report.severity.as_deref().map_or_else(
        || ruby.qnil().as_value(),
        |severity| ruby.to_symbol(severity).as_value(),
    );
    Ok(ruby
        .ary_new_from_values(&[
            ruby.str_new(&report.message).as_value(),
            text(&report.code),
            severity,
            text(&report.help),
            text(&report.url),
            source,
            labels,
            related,
            diagnostic_source,
            ruby.ary_new_from_values(&[
                ruby.str_new(&report.description).as_value(),
                text(&report.error_source),
            ])
            .as_value(),
        ])
        .as_value())
}
