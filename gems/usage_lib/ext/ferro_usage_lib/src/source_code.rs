// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! miette's `SourceCode` for usage-lib 7.6.0's `NamedSource<String>`
//! (`src/miette.rs:79-98`), which reads a span of the text through miette's
//! impl for `String` (miette 7.6.0 `src/source_impls.rs:8-93`) and reports
//! the source's name in what it reads.
//!
//! The answer, a `Box<dyn SpanContents>`, is read by every method of the
//! trait (miette 7.6.0 `src/protocol.rs:426-452`), as plain data that Ruby
//! turns into a Hash. The span Ruby passes is miette's `SourceSpan`, which
//! no gem names: Ruby passes its two numbers and which of miette's three
//! conversions makes the span from them, as ferro-kdl does for `set_span`
//! (miette 7.6.0 `src/protocol.rs:585-640`). A Range alone could not name every
//! span a Rust caller can write, such as `(usize::MAX, 5)`, and taking the
//! gem's `Miette::SourceSpan` too would add a conversion usage-lib lacks, since
//! that type is usage-lib's and not miette's. The data is a binary String
//! whatever its bytes, since the span counts bytes and can cut a character, so
//! a String whose encoding depended on the span would make every caller handle
//! both.

use ferro_usage_lib_core::source_code::{read_span, refusal, Span};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};
use usage::miette::NamedSource;

/// `Native.named_source_read_span(name, source, [first, second, shape], before, after)`:
/// `[:ok, data, offset, len, name, line, column, line_count, language]`, or
/// `[:error, kind, code, text]`, for Ruby to build its Hash or raise from
/// (`lib/ferro/usage_lib/miette.rb`, `NamedSource#read_span`).
fn named_source_read_span(
    ruby: &Ruby,
    name: String,
    source: String,
    (first, second, shape): (usize, usize, usize),
    context_lines_before: usize,
    context_lines_after: usize,
) -> Result<Value, Error> {
    let span = Span::of(first, second, shape)
        .map_err(|text| Error::new(ruby.exception_range_error(), text))?;
    let read = crate::on(ruby, move || {
        read_span(
            &NamedSource::new(name, source),
            span.source_span(),
            context_lines_before,
            context_lines_after,
        )
    })?;
    let text = |text: &Option<String>| -> Value {
        text.as_deref().map_or_else(
            || ruby.qnil().as_value(),
            |text| ruby.str_new(text).as_value(),
        )
    };
    Ok(match read {
        Ok(contents) => ruby
            .ary_new_from_values(&[
                ruby.to_symbol("ok").as_value(),
                ruby.str_from_slice(&contents.data).as_value(),
                ruby.into_value(contents.offset),
                ruby.into_value(contents.len),
                text(&contents.name),
                ruby.into_value(contents.line),
                ruby.into_value(contents.column),
                ruby.into_value(contents.line_count),
                text(&contents.language),
            ])
            .as_value(),
        Err(error) => {
            let (kind, code, message) = refusal(&error);
            ruby.ary_new_from_values(&[
                ruby.to_symbol("error").as_value(),
                ruby.to_symbol(kind).as_value(),
                code.map_or_else(|| ruby.qnil().as_value(), |code| ruby.into_value(code)),
                ruby.str_new(&message).as_value(),
            ])
            .as_value()
        }
    })
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "named_source_read_span",
        function!(named_source_read_span, 5),
    )
}
