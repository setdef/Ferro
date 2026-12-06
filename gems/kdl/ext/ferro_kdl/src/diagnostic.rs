// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! miette's `Diagnostic` trait (miette 7.6.0 `src/protocol.rs:20-70`), as
//! kdl implements it for `KdlError` (kdl 6.7.1 `src/error.rs:52-62`),
//! `KdlDiagnostic` (`:99-118`), and `de::Error` (`src/de.rs:287-313`).
//!
//! Ruby asks for the answers of all eight trait methods at once, and each
//! comes from the crate's impl, or the trait's default where kdl keeps it,
//! so a release that changes one changes the gem's answer with it. Each
//! answer crosses as the Ruby value the translation table gives its type
//! (`docs/contributors/design/translation.md`, the row for a trait of
//! another crate): a boxed `Display` as its text, `Severity` by its
//! variant's name, a `LabeledSpan` as its label, offset, length, and
//! whether it is primary, the `&dyn SourceCode` as the whole text it reads,
//! and each `&dyn Diagnostic` as the `KdlDiagnostic` behind it
//! (`gems/kdl/docs/contributors/design.md`,
//! "How the halves divide the work").

use std::sync::Arc;

use kdl::KdlDiagnostic;
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};
use miette::{Diagnostic, LabeledSpan, Severity, SourceCode, SourceSpan};

use crate::error::{self, Fields};
use crate::{base_error, capture, document, Panic};

/// What the eight trait methods answer for one value, in Rust's values.
#[derive(Debug, PartialEq)]
struct Answers {
    code: Option<String>,
    severity: Option<Severity>,
    help: Option<String>,
    url: Option<String>,
    source_code: Option<String>,
    labels: Option<Vec<LabeledSpan>>,
    related: Option<Vec<KdlDiagnostic>>,
    diagnostic_source: Option<KdlDiagnostic>,
}

impl Answers {
    /// Calls every method of the trait on `diagnostic`. `Err` names an
    /// answer the gem has no Ruby value for, which kdl 6.7.1 never gives.
    fn of(diagnostic: &dyn Diagnostic) -> Result<Self, String> {
        Ok(Self {
            code: diagnostic.code().map(|code| code.to_string()),
            severity: diagnostic.severity(),
            help: diagnostic.help().map(|help| help.to_string()),
            url: diagnostic.url().map(|url| url.to_string()),
            source_code: diagnostic.source_code().map(whole).transpose()?,
            labels: diagnostic.labels().map(Iterator::collect),
            related: diagnostic
                .related()
                .map(|related| related.map(recovered).collect::<Result<Vec<_>, _>>())
                .transpose()?,
            diagnostic_source: diagnostic.diagnostic_source().map(recovered).transpose()?,
        })
    }

    /// The Ruby Array `Diagnosis` reads (`lib/ferro/kdl/internal/diagnosis.rb`).
    fn into_value(self, ruby: &Ruby) -> Result<Value, Error> {
        let text = |text: Option<String>| -> Value {
            text.map_or_else(
                || ruby.qnil().as_value(),
                |text| ruby.str_new(&text).as_value(),
            )
        };
        let labels = match self.labels {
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
        let related = match self.related {
            None => ruby.qnil().as_value(),
            Some(related) => {
                let array = ruby.ary_new();
                for diagnostic in &related {
                    array.push(kdl_diagnostic(ruby, diagnostic))?;
                }
                array.as_value()
            }
        };
        let source = self.diagnostic_source.as_ref().map_or_else(
            || ruby.qnil().as_value(),
            |diagnostic| kdl_diagnostic(ruby, diagnostic),
        );
        // miette's `Severity` is read by its `Debug` text, the variant's
        // name, as `document.rs` reads a diagnostic's.
        let severity = self.severity.map_or_else(
            || ruby.qnil().as_value(),
            |severity| ruby.to_symbol(format!("{severity:?}")).as_value(),
        );
        Ok(ruby
            .ary_new_from_values(&[
                text(self.code),
                severity,
                text(self.help),
                text(self.url),
                text(self.source_code),
                labels,
                related,
                source,
            ])
            .as_value())
    }
}

/// A `KdlDiagnostic` as Ruby makes one: its input, and the six fields
/// `document.rs` sends for one.
fn kdl_diagnostic(ruby: &Ruby, diagnostic: &KdlDiagnostic) -> Value {
    ruby.ary_new_from_values(&[
        ruby.str_new(&diagnostic.input).as_value(),
        document::diagnostic(ruby, diagnostic),
    ])
    .as_value()
}

/// The whole text `source` reads. miette reads a span from the start of
/// the line it begins on, and goes on past its end for as many lines as it
/// is asked for, so a span at offset 0 with no length, and more lines after
/// it than any text has, reads every byte (`src/source_impls.rs:8-93`). kdl
/// hands over its input, an `Arc<String>`, so the bytes are UTF-8.
fn whole(source: &dyn SourceCode) -> Result<String, String> {
    let contents = source
        .read_span(&SourceSpan::new(0.into(), 0), 0, usize::MAX)
        .map_err(|error| format!("miette could not read kdl's source code: {error}"))?;
    String::from_utf8(contents.data().to_vec())
        .map_err(|error| format!("kdl's source code is not UTF-8: {error}"))
}

/// The `KdlDiagnostic` behind a `&dyn Diagnostic`, which `related` yields
/// and `diagnostic_source` answers. Rust code sees only the trait there,
/// and kdl's impls hand over a `KdlDiagnostic` (`src/error.rs:57-61`,
/// `src/de.rs:305-312`), whose fields the trait gives back but for two
/// answers that stand for two values each: its `Display` is `Unexpected
/// error` for no message as well as for that message, and its label is
/// `here` for no label as well as for that label (`:88-96`, `:112-117`).
/// The derived `Debug` prints every field (`:67`), so the one of those
/// values whose `Debug` text is the item's is the item. Anything else is
/// not a `KdlDiagnostic`, which kdl 6.7.1 never hands over.
fn recovered(item: &dyn Diagnostic) -> Result<KdlDiagnostic, String> {
    let shown = format!("{item:?}");
    let unknown = || format!("kdl handed over a diagnostic that is not a KdlDiagnostic: {shown}");
    let input = Arc::new(whole(item.source_code().ok_or_else(unknown)?)?);
    let labeled = item
        .labels()
        .and_then(|mut labels| labels.next())
        .ok_or_else(unknown)?;
    let severity = item.severity().ok_or_else(unknown)?;
    let help = item.help().map(|help| help.to_string());
    let messages = [Some(item.to_string()), None];
    let labels = [labeled.label().map(str::to_owned), None];
    for message in &messages {
        for label in &labels {
            let candidate = KdlDiagnostic {
                input: input.clone(),
                span: *labeled.inner(),
                message: message.clone(),
                label: label.clone(),
                help: help.clone(),
                severity,
            };
            if format!("{candidate:?}") == shown {
                return Ok(candidate);
            }
        }
    }
    Err(unknown())
}

/// The answers for `diagnostic`, as `Answers::into_value` gives them, with
/// a panic or an answer the gem has no Ruby value for raised as the gem's
/// base `Error`.
pub fn answers(ruby: &Ruby, diagnostic: &dyn Diagnostic) -> Result<Value, Error> {
    capture(|| Answers::of(diagnostic))
        .map_err(|panic: Panic| panic.into_error(ruby))?
        .map_err(|message| match base_error(ruby) {
            Ok(class) => Error::new(class, message),
            Err(error) => error,
        })?
        .into_value(ruby)
}

/// The trait's answers for the `KdlError` the text and the diagnostics'
/// fields stand for (`src/error.rs:52-62`).
fn error_answers(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    answers(ruby, &error::kdl_error(ruby, input, diagnostics)?)
}

/// The trait's answers for the `KdlDiagnostic` the fields stand for
/// (`src/error.rs:99-118`).
fn diagnostic_answers(ruby: &Ruby, fields: Fields) -> Result<Value, Error> {
    answers(ruby, &error::diagnostic(ruby, fields)?)
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_answers", function!(error_answers, 2))?;
    native.define_singleton_method("diagnostic_answers", function!(diagnostic_answers, 1))
}

#[cfg(test)]
mod tests {
    use std::sync::Arc;

    use kdl::{de, KdlDiagnostic, KdlError};
    use miette::{LabeledSpan, Severity, SourceSpan};

    use super::{recovered, whole, Answers};

    fn diagnostic(message: Option<&str>, label: Option<&str>, help: Option<&str>) -> KdlDiagnostic {
        KdlDiagnostic {
            input: Arc::new("Catastrophic failure!!!".to_owned()),
            span: SourceSpan::new(0.into(), 3),
            message: message.map(str::to_owned),
            label: label.map(str::to_owned),
            help: help.map(str::to_owned),
            severity: Severity::Warning,
        }
    }

    /// The span miette reads from `whole` covers every byte, whatever lines
    /// and line endings the text has.
    #[test]
    fn whole_reads_every_byte_of_the_text() {
        for text in [
            "",
            "a",
            "a\n",
            "a\nb",
            "a\r\nb\r\n",
            "\n\n\n",
            "\r",
            "Best🎊est 1asdf 2",
        ] {
            assert_eq!(whole(&Arc::new(text.to_owned())).unwrap(), text, "{text:?}");
        }
    }

    /// `KdlDiagnostic`'s impl (`src/error.rs:99-118`): its input, its
    /// severity, its help, and one span labeled `here` where it has no
    /// label, with the trait's defaults for the rest.
    #[test]
    fn a_diagnostic_answers_what_kdl_gives() {
        let labeled = diagnostic(Some("m"), Some("cute"), Some("try harder?"));
        assert_eq!(
            Answers::of(&labeled).unwrap(),
            Answers {
                code: None,
                severity: Some(Severity::Warning),
                help: Some("try harder?".to_owned()),
                url: None,
                source_code: Some("Catastrophic failure!!!".to_owned()),
                labels: Some(vec![LabeledSpan::new(Some("cute".to_owned()), 0, 3)]),
                related: None,
                diagnostic_source: None,
            }
        );
        let unlabeled = Answers::of(&diagnostic(None, None, None)).unwrap();
        assert_eq!(
            unlabeled.labels,
            Some(vec![LabeledSpan::new(Some("here".to_owned()), 0, 3)])
        );
        assert_eq!(unlabeled.help, None);
        assert!(!unlabeled.labels.unwrap()[0].primary());
    }

    /// `KdlError`'s impl (`src/error.rs:52-62`), after kdl's own
    /// `kdl_error` test (`:142-173`): its input, and its diagnostics as
    /// the related ones, with the trait's defaults for the rest.
    #[test]
    fn an_error_answers_its_input_and_its_diagnostics() {
        let diagnostics = vec![
            diagnostic(None, None, None),
            diagnostic(Some("m"), Some("l"), Some("h")),
        ];
        let error = KdlError {
            input: Arc::new("bark? i guess?".to_owned()),
            diagnostics: diagnostics.clone(),
        };
        assert_eq!(
            Answers::of(&error).unwrap(),
            Answers {
                code: None,
                severity: None,
                help: None,
                url: None,
                source_code: Some("bark? i guess?".to_owned()),
                labels: None,
                related: Some(diagnostics),
                diagnostic_source: None,
            }
        );
        let empty = KdlError {
            input: Arc::new(String::new()),
            diagnostics: vec![],
        };
        assert_eq!(Answers::of(&empty).unwrap().related, Some(vec![]));
    }

    /// Each related diagnostic is the very value kdl lent, for every value
    /// whose `Display` or label the trait gives for two.
    #[test]
    fn recovered_gives_back_each_diagnostic_exactly() {
        let texts = [None, Some("Unexpected error"), Some("here"), Some("m")];
        for message in texts {
            for label in texts {
                for help in [None, Some("h")] {
                    for severity in [Severity::Advice, Severity::Warning, Severity::Error] {
                        let original = KdlDiagnostic {
                            severity,
                            ..diagnostic(message, label, help)
                        };
                        assert_eq!(recovered(&original).unwrap(), original);
                    }
                }
            }
        }
    }

    /// An item that is not a `KdlDiagnostic` is refused by name, not taken
    /// for one: `de::Error` gives a `Display`, a source, a span, and a
    /// severity, but its `Debug` is its own.
    #[test]
    fn recovered_refuses_what_is_not_a_kdl_diagnostic() {
        let error = KdlError {
            input: Arc::new("foo 1.".to_owned()),
            diagnostics: vec![diagnostic(Some("m"), Some("l"), None)],
        };
        let message = recovered(&de::Error::from(error)).unwrap_err();
        assert!(
            message
                .starts_with("kdl handed over a diagnostic that is not a KdlDiagnostic: Error {"),
            "{message}"
        );
    }

    /// `de::Error`'s impl (`src/de.rs:287-313`) for the error of a parse:
    /// its input, the first diagnostic's span with its label, which is not
    /// `here` where it has none, and every diagnostic as a related one.
    #[test]
    fn a_de_error_of_a_parse_answers_its_input_span_and_diagnostics() {
        let failure = "foo 1.".parse::<kdl::KdlDocument>().unwrap_err();
        let answers = Answers::of(&de::Error::from(failure.clone())).unwrap();
        assert_eq!(answers.severity, Some(Severity::Error));
        assert_eq!(answers.source_code.as_deref(), Some("foo 1."));
        assert_eq!(
            answers.labels,
            Some(vec![LabeledSpan::new(Some("not float".to_owned()), 4, 2)])
        );
        assert_eq!(answers.related, Some(failure.diagnostics));
        assert_eq!(
            (answers.code, answers.help, answers.url),
            (None, None, None)
        );
        assert_eq!(answers.diagnostic_source, None);

        let unlabeled = KdlError {
            input: Arc::new("x".to_owned()),
            diagnostics: vec![diagnostic(None, None, None)],
        };
        let answers = Answers::of(&de::Error::from(unlabeled)).unwrap();
        assert_eq!(answers.labels, Some(vec![LabeledSpan::new(None, 0, 3)]));
    }

    /// A `de::Error` with no diagnostics has no related ones, and one with
    /// no span no labels; serde's `custom` error has no source either.
    #[test]
    fn a_de_error_without_diagnostics_or_a_span_answers_none_for_them() {
        let empty = KdlError {
            input: Arc::new("x".to_owned()),
            diagnostics: vec![],
        };
        let answers = Answers::of(&de::Error::from(empty)).unwrap();
        assert_eq!(answers.source_code.as_deref(), Some("x"));
        assert_eq!((answers.labels, answers.related), (None, None));

        let custom = <de::Error as serde::de::Error>::custom("expected a port");
        assert_eq!(
            Answers::of(&custom).unwrap(),
            Answers {
                code: None,
                severity: Some(Severity::Error),
                help: None,
                url: None,
                source_code: None,
                labels: None,
                related: None,
                diagnostic_source: None,
            }
        );
    }
}
