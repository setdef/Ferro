// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! miette's `Diagnostic` trait (miette 7.6.0 `src/protocol.rs:20-70`), as
//! usage-lib 7.6.0 implements it for `UsageErr` (`src/error.rs:208-244`).
//!
//! A `Report` holds what the eight trait methods answer for one value, and
//! each answer comes from the crate's impl, or the trait's default where
//! usage-lib keeps it, so a release that changes one changes the gem's
//! answer with it. The `related` items and the `diagnostic_source` are
//! `&dyn Diagnostic` too, and a `Report` holds what the same eight methods
//! answer for each. Each answer is plain data that Ruby turns into the
//! value the translation table gives its type
//! (`docs/contributors/design/translation.md`, the row for a trait of
//! another crate): a boxed `Display` as its text, `Severity` by its
//! variant's name, a `LabeledSpan` as its label, offset, length, and
//! whether it is primary, and a `&dyn SourceCode` as the text it reads, with
//! the name it reports, if it has one.
//!
//! A `&dyn SourceCode` keeps its name, unlike ferro-kdl's, which answers the
//! text alone since kdl's sources have none: the text alone would drop the
//! name `NamedSource` exists to carry. A `&dyn Diagnostic` that `related`
//! yields is a Hash of the trait's answers, and two other forms lost: a Hash
//! of `KdlDiagnostic`'s public fields reaches them only through usage-lib's
//! hidden `kdl` module and leaves a caller to repeat usage-lib's defaults for
//! `message` and `label`, and a class of the gem's would name a type usage-lib
//! hides, which ferro-kdl's `KdlDiagnostic` already names for kdl.

use ::miette::{Diagnostic, SourceCode, SourceSpan};
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};

use crate::failure::{fields_from, usage_err_of, Field};

/// What a `&dyn SourceCode` reads: the whole text, and the name its spans
/// report where it has one (`NamedSource`'s, usage-lib 7.6.0
/// `src/miette.rs:79-98`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Source {
    Text(String),
    Named(String, String),
}

/// A `LabeledSpan`, by what its methods read.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Label {
    pub text: Option<String>,
    pub offset: usize,
    pub len: usize,
    pub primary: bool,
}

/// What the `Diagnostic` methods and `Display` answer for one value.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Report {
    pub message: String,
    pub code: Option<String>,
    /// The variant's name, which `Severity`'s derived `Debug` prints.
    pub severity: Option<String>,
    pub help: Option<String>,
    pub url: Option<String>,
    pub source: Option<Source>,
    pub labels: Option<Vec<Label>>,
    pub related: Option<Vec<Self>>,
    pub diagnostic_source: Option<Box<Self>>,
    /// What std's `Error::description` answers for the value, which a
    /// `Diagnostic` is (`Diagnostic: Error`).
    pub description: String,
    /// The `Display` text of the error std's `Error::source` answers, or
    /// `None`: the gem has no Ruby value for an error that only usage-lib
    /// holds, so the report keeps what it said when it was taken, for an
    /// exception whose value the native layer cannot ask later.
    pub error_source: Option<String>,
}

impl Report {
    /// Calls every method of the trait on `diagnostic`, and std's `Error`
    /// methods it is built on. `Err` names an answer the gem has no Ruby
    /// value for, which usage-lib 7.6.0 never gives.
    #[allow(deprecated)]
    pub fn of(diagnostic: &dyn Diagnostic) -> Result<Self, String> {
        Ok(Self {
            description: diagnostic.description().to_owned(),
            error_source: diagnostic.source().map(ToString::to_string),
            message: diagnostic.to_string(),
            code: diagnostic.code().map(|code| code.to_string()),
            severity: diagnostic
                .severity()
                .map(|severity| format!("{severity:?}")),
            help: diagnostic.help().map(|help| help.to_string()),
            url: diagnostic.url().map(|url| url.to_string()),
            source: diagnostic.source_code().map(read).transpose()?,
            labels: diagnostic.labels().map(|labels| {
                labels
                    .map(|labeled| Label {
                        text: labeled.label().map(str::to_owned),
                        offset: labeled.offset(),
                        len: labeled.len(),
                        primary: labeled.primary(),
                    })
                    .collect()
            }),
            related: diagnostic
                .related()
                .map(|related| related.map(Self::of).collect::<Result<Vec<_>, _>>())
                .transpose()?,
            diagnostic_source: diagnostic
                .diagnostic_source()
                .map(|source| Self::of(source).map(Box::new))
                .transpose()?,
        })
    }
}

/// What `source` reads. miette reads a span from the start of the line it
/// begins on, and goes on past its end for as many lines as it is asked
/// for, so a span at offset 0 with no length, and more lines after it than
/// any text has, reads every byte (miette 7.6.0 `src/source_impls.rs:8-93`).
/// A `NamedSource` reports its name in what it reads, and a `String`
/// reports none, which tells the two apart.
fn read(source: &dyn SourceCode) -> Result<Source, String> {
    let contents = source
        .read_span(&SourceSpan::new(0.into(), 0), 0, usize::MAX)
        .map_err(|error| format!("miette could not read usage-lib's source code: {error}"))?;
    let text = String::from_utf8(contents.data().to_vec())
        .map_err(|error| format!("usage-lib's source code is not UTF-8: {error}"))?;
    Ok(match contents.name() {
        Some(name) => Source::Named(name.to_owned(), text),
        None => Source::Text(text),
    })
}

/// The report Ruby reads, as an Array: `[message, code, severity, help,
/// url, source, labels, related, diagnostic_source]`, with `nil` for each
/// `None`, `source` as a String or `[:named, name, text]`, `labels` as
/// `[label, offset, len, primary]` each, `severity` as a Symbol, and
/// `related` and `diagnostic_source` as the same Array for each of theirs
/// (`lib/ferro/usage_lib/internal/diagnosis.rb`).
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

/// `Native.error_report(path, fields)`: the report of the `UsageErr` the
/// class at `path` and its fields stand for, as `to_ruby` gives it, or
/// `nil` when the native layer cannot rebuild the error, as for a field
/// of the wrong kind or a variant that holds a value only the crate makes
/// (`KdlError`, `TeraError`), whose report the exception carries from the
/// moment it was raised.
fn error_report(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields: Vec<Field> = fields_from(fields)?;
    let report =
        crate::capture(move || usage_err_of(&path, &fields).map(|error| Report::of(&error)))
            .map_err(|panic| crate::panic_error(ruby, &panic))?;
    match report {
        None => Ok(ruby.qnil().as_value()),
        Some(Ok(report)) => to_ruby(ruby, &report),
        Some(Err(message)) => Err(Error::new(crate::base_error(ruby)?, message)),
    }
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_report", function!(error_report, 2))
}

#[cfg(test)]
mod tests {
    use ::miette::NarratableReportHandler;
    use usage::error::UsageErr;
    use usage::miette::NamedSource;
    use usage::Spec;

    use super::{Label, Report, Source};

    fn report(error: &UsageErr) -> Report {
        Report::of(error).unwrap()
    }

    /// The answers of a variant that keeps the trait's defaults.
    fn plain(message: &str) -> Report {
        Report {
            message: message.to_owned(),
            code: None,
            severity: None,
            help: None,
            url: None,
            source: None,
            labels: None,
            related: None,
            diagnostic_source: None,
            description: "description() is deprecated; use Display".to_owned(),
            error_source: None,
        }
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    // SPDX-License-Identifier: MIT
    // SPDX-SnippetComment: usage-lib 7.6.0's own test of the impl
    //   (src/error.rs:282-288), which reads the code through the trait

    #[test]
    fn miette_interop_preserves_diagnostic_codes() {
        let error = UsageErr::ShellError("failed".into());
        assert_eq!(report(&error).code.as_deref(), Some("usage::shell"));
    }

    // SPDX-SnippetEnd

    /// `FileError` is the other variant with a code (`src/error.rs:174-179`).
    #[test]
    fn a_file_error_has_the_code_usage_file() {
        let error = UsageErr::FileError(
            std::io::Error::new(std::io::ErrorKind::NotFound, "missing"),
            "missing.kdl".into(),
        );
        assert_eq!(report(&error).code.as_deref(), Some("usage::file"));
    }

    /// `TeraError` keeps the trait's defaults too (`src/error.rs:88-90`, with
    /// no `diagnostic` attribute). No call of usage-lib 7.6.0 raises one
    /// without the Markdown renderer, so the Ruby tests reach it only in a
    /// build with markdown, and this test, which runs in every build with
    /// cli-help, answers for the others.
    #[cfg(feature = "cli-help")]
    #[test]
    fn a_tera_error_answers_the_defaults() {
        let error = UsageErr::TeraError(tera::Error::message("the template failed"));
        assert_eq!(report(&error), plain(&error.to_string()));
    }

    /// Every other variant keeps the trait's defaults (miette 7.6.0
    /// `src/protocol.rs:26-28`, `:33-35`, `:40-42`, `:47-49`, `:52-54`,
    /// `:57-59`, `:62-64`, `:67-69`).
    #[test]
    fn a_variant_without_an_impl_of_its_own_answers_the_defaults() {
        for error in [
            UsageErr::MissingArg("run".into()),
            UsageErr::Help("page".into()),
            UsageErr::InvalidSpec("spec".into()),
            UsageErr::UnknownEnv {
                prefix: "P_".into(),
                names: vec!["P_A".into()],
            },
        ] {
            assert_eq!(report(&error), plain(&error.to_string()));
        }
    }

    /// `InvalidInput` reads the `NamedSource` it holds and labels its span
    /// with its message (`src/error.rs:215-232`).
    #[test]
    fn invalid_input_answers_its_named_source_and_a_label() {
        let error = UsageErr::InvalidInput(
            "bad name".into(),
            (5, 4).into(),
            NamedSource::new("spec.kdl", "name oops\nbin x\n".to_owned()),
        );
        assert_eq!(
            report(&error),
            Report {
                source: Some(Source::Named(
                    "spec.kdl".to_owned(),
                    "name oops\nbin x\n".to_owned()
                )),
                labels: Some(vec![Label {
                    text: Some("bad name".to_owned()),
                    offset: 5,
                    len: 4,
                    primary: false,
                }]),
                ..plain("Invalid usage config")
            }
        );
    }

    /// `InvalidFlag` reads its `input`, a `String`, which reports no name,
    /// and labels its span with its reason.
    #[test]
    fn invalid_flag_answers_its_input_and_a_label() {
        let error = UsageErr::InvalidFlag {
            token: "--x".into(),
            reason: "nope".into(),
            span: (4, 3).into(),
            input: "run --x".into(),
        };
        assert_eq!(
            report(&error),
            Report {
                source: Some(Source::Text("run --x".to_owned())),
                labels: Some(vec![Label {
                    text: Some("nope".to_owned()),
                    offset: 4,
                    len: 3,
                    primary: false,
                }]),
                ..plain("Invalid flag `--x`: nope")
            }
        );
    }

    /// A span of no length and a text with no end of line still read whole.
    #[test]
    fn a_source_reads_every_byte_whatever_its_line_endings() {
        for text in [
            "",
            "a",
            "a\n",
            "a\r\nb\r\n",
            "\n\n\n",
            "\r",
            "Best🎊est 1asdf 2",
        ] {
            let error = UsageErr::InvalidInput(
                "m".into(),
                (0, 0).into(),
                NamedSource::new("n", text.to_owned()),
            );
            assert_eq!(
                report(&error).source,
                Some(Source::Named("n".to_owned(), text.to_owned())),
                "{text:?}"
            );
            let error = UsageErr::InvalidFlag {
                token: String::new(),
                reason: String::new(),
                span: (0, 0).into(),
                input: text.to_owned(),
            };
            assert_eq!(
                report(&error).source,
                Some(Source::Text(text.to_owned())),
                "{text:?}"
            );
        }
    }

    /// A `KdlError` lends the diagnostics it holds as the related ones
    /// (`src/error.rs:233-244`, `src/kdl/error.rs:52-63`), and each
    /// answers its severity, its help, its source, and one label
    /// (`src/kdl/error.rs:91-118`).
    #[test]
    fn a_kdl_error_answers_each_diagnostic_it_holds() {
        let error = "name broken\nflag --output {\n  arg \"unterminated\n}\n"
            .parse::<Spec>()
            .unwrap_err();
        assert!(matches!(error, UsageErr::KdlError(_)));
        let report = report(&error);
        assert_eq!(report.code, None);
        assert_eq!(report.source, None);
        assert_eq!(report.labels, None);
        let related = report.related.unwrap();
        let first = &related[0];
        assert_eq!(
            first.message,
            "Unexpected newline in single-line quoted string"
        );
        assert_eq!(first.severity.as_deref(), Some("Error"));
        assert_eq!(
            first.help.as_deref(),
            Some("You can make a string multi-line by wrapping it in '\"\"\"', with a newline immediately after the opening quotes.")
        );
        assert!(matches!(first.source, Some(Source::Text(_))));
        assert_eq!(first.labels.as_ref().unwrap().len(), 1);
        assert_eq!(
            (first.related.as_ref(), first.diagnostic_source.as_ref()),
            (None, None)
        );
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    // SPDX-License-Identifier: MIT
    // SPDX-SnippetComment: usage-lib 7.6.0's test that a KDL syntax error
    //   works with a miette reporter (src/miette.rs:436-465), which reads
    //   the same answers a report holds

    #[test]
    fn a_kdl_syntax_error_works_with_a_miette_reporter() {
        let source = "name broken\nflag --output {\n  arg \"unterminated\n}\n";
        let error = source.parse::<Spec>().unwrap_err();
        let mut rendered = String::new();

        NarratableReportHandler::new()
            .render_report(&mut rendered, &error)
            .unwrap();

        assert!(
            rendered.contains("Unexpected newline in single-line quoted string"),
            "{rendered}"
        );
        assert!(rendered.contains("line 3, columns 7 to 19"), "{rendered}");
        assert!(rendered.contains("not quoted string"), "{rendered}");
        assert!(
            rendered.contains("You can make a string multi-line"),
            "{rendered}"
        );
    }

    // SPDX-SnippetEnd

    /// A report holds what that reporter reads: the related diagnostics'
    /// first label and the help it renders.
    #[test]
    fn a_kdl_error_report_holds_what_the_reporter_renders() {
        let error = "name broken\nflag --output {\n  arg \"unterminated\n}\n"
            .parse::<Spec>()
            .unwrap_err();
        let report = report(&error);
        // usage's `KdlError` keeps std's defaults for `description` and
        // `source`, which the report took with the rest.
        assert_eq!(
            report.description,
            "description() is deprecated; use Display"
        );
        assert_eq!(report.error_source, None);
        let first = &report.related.unwrap()[0];
        let label = &first.labels.as_ref().unwrap()[0];
        assert_eq!(label.text.as_deref(), Some("not quoted string"));
        assert_eq!((label.offset, label.len), (34, 13));
    }
}
