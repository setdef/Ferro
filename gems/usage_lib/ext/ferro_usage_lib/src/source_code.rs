// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! miette's `SourceCode` for usage-lib 7.5.0's `NamedSource<String>`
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

use ::miette::{MietteError, SourceCode, SourceSpan};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};
use usage::miette::NamedSource;

/// The text miette's `RangeInclusive<usize>` conversion panics with
/// (miette 7.6.0 `src/protocol.rs:621-623`) for `0..=usize::MAX`.
const INCLUSIVE_RANGE_OVERFLOW: &str = "length of inclusive range should fit in a usize";

/// How Ruby passes the two numbers of a span.
const OFFSET_AND_LENGTH: usize = 0;
const EXCLUSIVE_RANGE: usize = 1;

/// A span, as one of the three values miette converts into a `SourceSpan`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Span {
    /// `(offset, length)`.
    Pair(usize, usize),
    /// `start..end`.
    Exclusive(usize, usize),
    /// `start..=end`.
    Inclusive(usize, usize),
}

impl Span {
    /// The span Ruby's two numbers and `shape` stand for. An inclusive range
    /// over every `usize` is refused with the text miette panics with.
    const fn of(first: usize, second: usize, shape: usize) -> Result<Self, &'static str> {
        match shape {
            OFFSET_AND_LENGTH => Ok(Self::Pair(first, second)),
            EXCLUSIVE_RANGE => Ok(Self::Exclusive(first, second)),
            _ if first == 0 && second == usize::MAX => Err(INCLUSIVE_RANGE_OVERFLOW),
            _ => Ok(Self::Inclusive(first, second)),
        }
    }

    /// The `SourceSpan` miette makes from this span. An inclusive range over
    /// every `usize` never gets here, since `of` refuses it.
    fn source_span(self) -> SourceSpan {
        match self {
            Self::Pair(offset, length) => SourceSpan::from((offset, length)),
            Self::Exclusive(start, end) => SourceSpan::from(start..end),
            Self::Inclusive(start, end) => SourceSpan::from(start..=end),
        }
    }
}

/// What `SpanContents`' seven methods answer for one read.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Contents {
    data: Vec<u8>,
    offset: usize,
    len: usize,
    name: Option<String>,
    line: usize,
    column: usize,
    line_count: usize,
    language: Option<String>,
}

/// Whether miette's impl for `String` panics, or overflows `usize`, for this
/// read, which `read_span` refuses first with the error miette answers for
/// a span past the end of the text (`MietteError::OutOfBounds`,
/// `src/error.rs:18-20`).
///
/// - A span whose end, `offset + len`, a `usize` cannot hold overflows the
///   additions at `src/source_impls.rs:38`, `:60`, and `:71`, which
///   panic where Rust checks overflow and wrap where it does not. No text
///   reaches that far.
/// - A span of no length one byte past the end of the text, with no line
///   before it kept, passes the check that the span was reached
///   (`:71`), and then slices the text from its start, past its end
///   (`:79-81`), which panics.
const fn would_panic(text_len: usize, span: SourceSpan, context_lines_before: usize) -> bool {
    span.offset().checked_add(span.len()).is_none()
        || (context_lines_before == 0 && span.is_empty() && span.offset() == text_len + 1)
}

/// Reads `span` of `source`, with the lines of context around it, as miette's
/// `SourceCode::read_span` does, after refusing what it panics on.
fn read_span(
    source: &NamedSource<String>,
    span: SourceSpan,
    context_lines_before: usize,
    context_lines_after: usize,
) -> Result<Contents, MietteError> {
    if would_panic(source.inner().len(), span, context_lines_before) {
        return Err(MietteError::OutOfBounds);
    }
    let contents = SourceCode::read_span(source, &span, context_lines_before, context_lines_after)?;
    Ok(Contents {
        data: contents.data().to_vec(),
        offset: contents.span().offset(),
        len: contents.span().len(),
        name: contents.name().map(str::to_owned),
        line: contents.line(),
        column: contents.column(),
        line_count: contents.line_count(),
        language: contents.language().map(str::to_owned),
    })
}

/// The Ruby class and text of miette's error, as `[kind, code, text]`:
/// `:out_of_bounds`, and `:io` with the OS error code, which a `String`
/// never makes (`src/error.rs:13-21`).
fn refusal(error: &MietteError) -> (&'static str, Option<i32>, String) {
    match error {
        MietteError::IoError(error) => ("io", error.raw_os_error(), error.to_string()),
        MietteError::OutOfBounds => ("out_of_bounds", None, error.to_string()),
    }
}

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

#[cfg(test)]
mod tests {
    use std::io;
    use std::panic::{self, AssertUnwindSafe};

    use ::miette::{MietteError, SourceCode, SourceSpan};
    use usage::miette::NamedSource;

    use super::{read_span, refusal, would_panic, Contents, Span, INCLUSIVE_RANGE_OVERFLOW};

    fn named(text: &str) -> NamedSource<String> {
        NamedSource::new("n", text.to_owned())
    }

    fn read(text: &str, span: (usize, usize), before: usize, after: usize) -> Contents {
        read_span(&named(text), span.into(), before, after).unwrap()
    }

    /// The contents of a read that keeps the name `n` and no language.
    fn contents(
        data: &str,
        span: (usize, usize),
        line: usize,
        column: usize,
        line_count: usize,
    ) -> Contents {
        Contents {
            data: data.as_bytes().to_vec(),
            offset: span.0,
            len: span.1,
            name: Some("n".to_owned()),
            line,
            column,
            line_count,
            language: None,
        }
    }

    /// The impl reads what miette's reads for the `String`, and adds the
    /// name (usage-lib 7.5.0 `src/miette.rs:79-98`).
    #[test]
    fn a_read_answers_what_miette_reads_with_the_name() {
        assert_eq!(
            read("foo\nbarbar\nbaz\n", (7, 4), 0, 0),
            contents("bar\n", (7, 4), 1, 3, 2)
        );
        assert_eq!(
            read("xxx\nfoo\nbar\nbaz\n\nyyy\n", (8, 3), 1, 1),
            contents("foo\nbar\nbaz\n", (4, 12), 1, 0, 4)
        );
        let text = "foo\nbarbar\nbaz\n".to_owned();
        let plain = text.read_span(&(7, 4).into(), 0, 0).unwrap();
        assert_eq!(plain.name(), None);
    }

    /// Each answer comes from the method of `SpanContents` it is named for,
    /// so `language`, which usage-lib never sets, is the trait's `None`.
    #[test]
    fn the_language_is_none() {
        assert_eq!(read("foo", (0, 1), 0, 0).language, None);
    }

    /// miette's error for a span past the end, with its `Display` text
    /// (miette 7.6.0 `src/error.rs:23-32`).
    #[test]
    fn a_span_past_the_end_is_out_of_bounds() {
        let error = read_span(&named("foo"), (5, 0).into(), 0, 0).unwrap_err();
        assert!(matches!(error, MietteError::OutOfBounds));
        assert_eq!(
            refusal(&error),
            (
                "out_of_bounds",
                None,
                "The given offset is outside the bounds of its Source".to_owned()
            )
        );
    }

    /// `IoError` is the other variant, which a `String` never makes.
    #[test]
    fn an_io_error_is_refused_with_its_os_code() {
        let error = MietteError::IoError(io::Error::from_raw_os_error(2));
        let (kind, code, text) = refusal(&error);
        assert_eq!((kind, code), ("io", Some(2)));
        assert_eq!(text, error.to_string());
        let other = MietteError::IoError(io::Error::other("halt and catch fire"));
        assert_eq!(
            refusal(&other),
            ("io", None, "halt and catch fire".to_owned())
        );
    }

    /// The panic is real: a span of no length one byte past the end, with no
    /// line before it kept, slices the text from past its end
    /// (miette 7.6.0 `src/source_impls.rs:79-81`).
    #[test]
    fn miette_panics_for_a_span_of_no_length_one_byte_past_the_end() {
        let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            let _ = SourceCode::read_span(&named("foo"), &(4, 0).into(), 0, 0);
        }));
        let payload = outcome.unwrap_err();
        assert_eq!(
            crate::panic_of(&payload).0,
            "range start index 4 out of range for slice of length 3"
        );
    }

    /// The additions overflow for a span whose end a `usize` cannot hold,
    /// which panics where Rust checks overflow (a debug build) and wraps
    /// where it does not.
    #[cfg(debug_assertions)]
    #[test]
    fn miette_overflows_for_a_span_whose_end_does_not_fit() {
        let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            let _ = SourceCode::read_span(&named("foo"), &(usize::MAX, 2).into(), 0, 0);
        }));
        let payload = outcome.unwrap_err();
        assert_eq!(crate::panic_of(&payload).0, "attempt to add with overflow");
    }

    /// Both are refused first, with the error miette answers for a span past
    /// the end, and the refusals are exactly those inputs: over every span,
    /// count of lines before and after, and text of a small set, a read is
    /// refused when miette would panic, and is miette's own answer when it
    /// would not.
    #[test]
    fn exactly_the_inputs_that_panic_are_refused() {
        let texts = [
            "",
            "a",
            "a\n",
            "a\r\nb",
            "\r",
            "ab\ncd\r\nef\n",
            "\n\n",
            "é\nx",
        ];
        for text in texts {
            let source = named(text);
            for offset in 0..text.len() + 4 {
                for len in 0..text.len() + 4 {
                    for before in 0..4 {
                        for after in 0..4 {
                            let span: SourceSpan = (offset, len).into();
                            let direct = panic::catch_unwind(AssertUnwindSafe(|| {
                                SourceCode::read_span(&source, &span, before, after)
                                    .map(|contents| contents.data().to_vec())
                            }));
                            let ours = read_span(&source, span, before, after);
                            let key = format!("{text:?} {span:?} {before} {after}");
                            match direct {
                                Err(_) => {
                                    assert!(would_panic(text.len(), span, before), "{key}");
                                    assert!(matches!(ours, Err(MietteError::OutOfBounds)), "{key}");
                                }
                                Ok(Err(_)) => {
                                    assert!(!would_panic(text.len(), span, before), "{key}");
                                    assert!(matches!(ours, Err(MietteError::OutOfBounds)), "{key}");
                                }
                                Ok(Ok(data)) => {
                                    assert!(!would_panic(text.len(), span, before), "{key}");
                                    assert_eq!(ours.unwrap().data, data, "{key}");
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    /// A span whose end overflows is refused, wherever it starts and
    /// however many lines are asked for.
    #[test]
    fn a_span_whose_end_overflows_is_refused() {
        for span in [
            (usize::MAX, 2),
            (1, usize::MAX),
            (usize::MAX, usize::MAX),
            (usize::MAX, 1),
        ] {
            assert!(would_panic(7, span.into(), 0), "{span:?}");
            assert!(would_panic(7, span.into(), usize::MAX), "{span:?}");
            assert!(matches!(
                read_span(&named("foo\nbar"), span.into(), 0, usize::MAX),
                Err(MietteError::OutOfBounds)
            ));
        }
        assert!(!would_panic(7, (usize::MAX - 1, 1).into(), 0));
    }

    /// miette's three conversions into a `SourceSpan`, which `Span` names
    /// (miette 7.6.0 `src/protocol.rs:585-640`).
    #[test]
    fn a_span_is_made_as_miette_makes_it() {
        let made = |first, second, shape| Span::of(first, second, shape).unwrap().source_span();
        assert_eq!(made(3, 4, 0), SourceSpan::from((3, 4)));
        assert_eq!(made(2, 5, 1), SourceSpan::from(2..5));
        assert_eq!(made(2, 5, 2), SourceSpan::from(2..=5));
        assert_eq!(made(5, 2, 1), SourceSpan::from((5, 0)));
        assert_eq!(made(5, 2, 2), SourceSpan::from((5, 0)));
        assert_eq!(made(0, 4, 2), SourceSpan::from(0..=4));
    }

    /// An inclusive range over every `usize` panics, which `Span::of` refuses
    /// first with the panic's text.
    #[test]
    fn an_inclusive_range_over_every_usize_panics_with_the_text_refused() {
        let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            let _ = SourceSpan::from(0..=usize::MAX);
        }));
        let payload = outcome.unwrap_err();
        assert_eq!(crate::panic_of(&payload).0, INCLUSIVE_RANGE_OVERFLOW);
        assert_eq!(Span::of(0, usize::MAX, 2), Err(INCLUSIVE_RANGE_OVERFLOW));
        assert!(Span::of(0, usize::MAX, 1).is_ok());
        assert!(Span::of(1, usize::MAX, 2).is_ok());
    }
}
