// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! idna's crate-level functions, its `punycode` module, and its `uts46`
//! module (idna 1.1.0 `src/lib.rs`, `src/punycode.rs`, `src/uts46.rs`).

use idna::uts46::{
    AsciiDenyList, DnsLength, ErrorPolicy, Hyphens, ProcessingError, ProcessingSuccess, Uts46,
};
use magnus::{Error, RString, Ruby, Symbol, Value};

use crate::callback::{Failure, OutputAsUnicode, Sink};
use crate::{debug_text, equal, errors, guarded, quietly};

/// The Ruby `Ferro::Idna::Native::AsciiDenyList`, which
/// `Ferro::Idna::Uts46::AsciiDenyList` holds. idna's `AsciiDenyList` keeps
/// its bits private (`src/uts46.rs:269-274`), so Ruby holds the value
/// itself. It is `Copy` and nothing changes it, so a frozen one is
/// shareable.
#[magnus::wrap(
    class = "Ferro::Idna::Native::AsciiDenyList",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct DenyList(pub AsciiDenyList);

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the assertions of idna 1.1.0's AsciiDenyList::new
//   (src/uts46.rs:294-322), checked here before idna would panic

/// The assertion idna's `AsciiDenyList::new` would fail on `deny_list`, in
/// the order it checks each byte (`src/uts46.rs:301-321`), or `None`.
pub fn refusal(deny_list: &str) -> Option<&'static str> {
    deny_list.bytes().find_map(|b| {
        if b >= 0x80 {
            Some("ASCII deny list must be ASCII.")
        } else if b == b'.' {
            Some("ASCII deny list must not contain the dot.")
        } else if b == b'-' {
            Some("ASCII deny list must not contain the hyphen.")
        } else if b.is_ascii_digit() {
            Some("ASCII deny list must not contain digits.")
        } else if b.is_ascii_alphabetic() {
            Some("ASCII deny list must not contain letters.")
        } else {
            None
        }
    })
}

// SPDX-SnippetEnd

/// `AsciiDenyList::new(deny_glyphless, deny_list)` (`src/uts46.rs:277-322`),
/// refusing with `ArgumentError` and idna's message what it would panic on.
pub fn ascii_deny_list_new(
    ruby: &Ruby,
    deny_glyphless: bool,
    deny_list: String,
) -> Result<DenyList, Error> {
    if let Some(message) = refusal(&deny_list) {
        return Err(Error::new(ruby.exception_arg_error(), message));
    }
    guarded(ruby, move || {
        Ok(DenyList(AsciiDenyList::new(deny_glyphless, &deny_list)))
    })
}

/// `AsciiDenyList::EMPTY`, `STD3`, or `URL` (`src/uts46.rs:325-351`).
pub fn ascii_deny_list_constant(ruby: &Ruby, name: Symbol) -> Result<DenyList, Error> {
    match name.name()?.as_ref() {
        "EMPTY" => Ok(DenyList(AsciiDenyList::EMPTY)),
        "STD3" => Ok(DenyList(AsciiDenyList::STD3)),
        "URL" => Ok(DenyList(AsciiDenyList::URL)),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no AsciiDenyList constant {other}"),
        )),
    }
}

/// `AsciiDenyList`'s `PartialEq` (`src/uts46.rs:270`), raising `Error` for
/// a panic in it.
pub fn ascii_deny_list_eq(ruby: &Ruby, left: &DenyList, right: &DenyList) -> Result<bool, Error> {
    equal(&left.0, &right.0).map_err(|panic| panic.into_error(ruby))
}

/// The `Hyphens` variant named `name` (`src/uts46.rs:354-376`).
fn hyphens(ruby: &Ruby, name: Symbol) -> Result<Hyphens, Error> {
    match name.name()?.as_ref() {
        "Allow" => Ok(Hyphens::Allow),
        "CheckFirstLast" => Ok(Hyphens::CheckFirstLast),
        "Check" => Ok(Hyphens::Check),
        other => Err(unknown(ruby, "Hyphens", other)),
    }
}

/// The `DnsLength` variant named `name` (`src/uts46.rs:378-389`).
fn dns_length(ruby: &Ruby, name: Symbol) -> Result<DnsLength, Error> {
    match name.name()?.as_ref() {
        "Ignore" => Ok(DnsLength::Ignore),
        "VerifyAllowRootDot" => Ok(DnsLength::VerifyAllowRootDot),
        "Verify" => Ok(DnsLength::Verify),
        other => Err(unknown(ruby, "DnsLength", other)),
    }
}

/// The `ErrorPolicy` variant named `name` (`src/uts46.rs:391-401`).
fn error_policy(ruby: &Ruby, name: Symbol) -> Result<ErrorPolicy, Error> {
    match name.name()?.as_ref() {
        "FailFast" => Ok(ErrorPolicy::FailFast),
        "MarkErrors" => Ok(ErrorPolicy::MarkErrors),
        other => Err(unknown(ruby, "ErrorPolicy", other)),
    }
}

fn unknown(ruby: &Ruby, enumeration: &str, name: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("no {enumeration} variant {name}"),
    )
}

/// A String's bytes, whatever its encoding
/// (`gems/idna/docs/contributors/design.md`, "Strings and encodings").
fn bytes(domain: RString) -> Vec<u8> {
    domain.to_bytes().to_vec()
}

/// `domain_to_ascii_cow(domain, ascii_deny_list)` (`src/lib.rs:86-115`).
pub fn domain_to_ascii_cow(ruby: &Ruby, domain: RString, list: &DenyList) -> Result<String, Error> {
    let domain = bytes(domain);
    let list = list.0;
    guarded(ruby, move || {
        idna::domain_to_ascii_cow(&domain, list)
            .map(std::borrow::Cow::into_owned)
            .map_err(|error| errors(ruby, &error))
    })
}

/// `domain_to_ascii_from_cow(domain, ascii_deny_list)` (`src/lib.rs:117-142`).
pub fn domain_to_ascii_from_cow(
    ruby: &Ruby,
    domain: RString,
    list: &DenyList,
) -> Result<String, Error> {
    let domain = bytes(domain);
    let list = list.0;
    guarded(ruby, move || {
        idna::domain_to_ascii_from_cow(domain.into(), list)
            .map(std::borrow::Cow::into_owned)
            .map_err(|error| errors(ruby, &error))
    })
}

/// `domain_to_ascii(domain)` (`src/lib.rs:144-157`).
pub fn domain_to_ascii(ruby: &Ruby, domain: String) -> Result<String, Error> {
    guarded(ruby, move || {
        idna::domain_to_ascii(&domain).map_err(|error| errors(ruby, &error))
    })
}

/// `domain_to_ascii_strict(domain)` (`src/lib.rs:159-175`).
pub fn domain_to_ascii_strict(ruby: &Ruby, domain: String) -> Result<String, Error> {
    guarded(ruby, move || {
        idna::domain_to_ascii_strict(&domain).map_err(|error| errors(ruby, &error))
    })
}

/// `domain_to_unicode(domain)` (`src/lib.rs:177-198`): the text, and
/// whether idna found no error.
pub fn domain_to_unicode(ruby: &Ruby, domain: String) -> Result<(String, bool), Error> {
    guarded(ruby, move || {
        let (text, result) = idna::domain_to_unicode(&domain);
        Ok((text, result.is_ok()))
    })
}

/// `punycode::decode_to_string(input)` (`src/punycode.rs:42-56`).
pub fn punycode_decode_to_string(ruby: &Ruby, input: String) -> Result<Option<String>, Error> {
    guarded(ruby, move || Ok(idna::punycode::decode_to_string(&input)))
}

/// `punycode::decode(input)` (`src/punycode.rs:57-70`).
pub fn punycode_decode(ruby: &Ruby, input: String) -> Result<Option<Vec<char>>, Error> {
    guarded(ruby, move || Ok(idna::punycode::decode(&input)))
}

/// `punycode::encode_str(input)` (`src/punycode.rs:318-330`).
pub fn punycode_encode_str(ruby: &Ruby, input: String) -> Result<Option<String>, Error> {
    guarded(ruby, move || Ok(idna::punycode::encode_str(&input)))
}

/// `punycode::encode(input)` (`src/punycode.rs:332-345`). magnus converts
/// each element to a `char`, raising `TypeError` for a String that is not
/// one character (`docs/contributors/design/translation.md`, the `char`
/// row).
pub fn punycode_encode(ruby: &Ruby, input: Vec<char>) -> Result<Option<String>, Error> {
    guarded(ruby, move || Ok(idna::punycode::encode(&input)))
}

/// `uts46::verify_dns_length(domain_name, allow_trailing_dot)`
/// (`src/uts46.rs:456-486`).
///
/// idna asserts that `domain_name` is ASCII with `debug_assert!`
/// (`src/uts46.rs:465`). An installed gem is a release build whatever
/// `RB_SYS_CARGO_PROFILE` says (`rb_sys` 0.9.130 `cargo_builder.rb`,
/// `profile` and `rubygems_invoked?`), so there the assertion is gone and
/// a non-ASCII name gets idna's verdict, counted in bytes, as the doc
/// comment on `Uts46.verify_dns_length` states. An extension built from a checkout with
/// `RB_SYS_CARGO_PROFILE=dev` panics on one instead, and raises `Error`.
pub fn verify_dns_length(
    ruby: &Ruby,
    domain_name: String,
    allow_trailing_dot: bool,
) -> Result<bool, Error> {
    guarded(ruby, move || {
        Ok(idna::uts46::verify_dns_length(
            &domain_name,
            allow_trailing_dot,
        ))
    })
}

/// `Uts46::to_ascii(domain_name, ascii_deny_list, hyphens, dns_length)`
/// (`src/uts46.rs:512-586`).
pub fn uts46_to_ascii(
    ruby: &Ruby,
    domain_name: RString,
    list: &DenyList,
    hyphens_name: Symbol,
    dns_length_name: Symbol,
) -> Result<String, Error> {
    let domain_name = bytes(domain_name);
    let list = list.0;
    let hyphens = hyphens(ruby, hyphens_name)?;
    let dns_length = dns_length(ruby, dns_length_name)?;
    guarded(ruby, move || {
        Uts46::new()
            .to_ascii(&domain_name, list, hyphens, dns_length)
            .map(std::borrow::Cow::into_owned)
            .map_err(|error| errors(ruby, &error))
    })
}

/// `Uts46::to_unicode(domain_name, ascii_deny_list, hyphens)`
/// (`src/uts46.rs:588-617`): the text, and whether idna found no error.
pub fn uts46_to_unicode(
    ruby: &Ruby,
    domain_name: RString,
    list: &DenyList,
    hyphens_name: Symbol,
) -> Result<(String, bool), Error> {
    let domain_name = bytes(domain_name);
    let list = list.0;
    let hyphens = hyphens(ruby, hyphens_name)?;
    guarded(ruby, move || {
        let (text, result) = Uts46::new().to_unicode(&domain_name, list, hyphens);
        Ok((text.into_owned(), result.is_ok()))
    })
}

/// `Uts46::to_user_interface(domain_name, ascii_deny_list, hyphens,
/// output_as_unicode)` (`src/uts46.rs:619-691`), with a Ruby callable as
/// the closure: the text, and whether idna found no error.
pub fn uts46_to_user_interface(
    ruby: &Ruby,
    domain_name: RString,
    list: &DenyList,
    hyphens_name: Symbol,
    callable: Value,
) -> Result<(String, bool), Error> {
    let domain_name = bytes(domain_name);
    let list = list.0;
    let hyphens = hyphens(ruby, hyphens_name)?;
    guarded(ruby, move || {
        let failure = Failure::default();
        let callback = OutputAsUnicode::new(ruby, callable, &failure);
        let (text, result) =
            Uts46::new().to_user_interface(&domain_name, list, hyphens, |label, tld, is_bidi| {
                callback.decide(label, tld, is_bidi)
            });
        let text = text.into_owned();
        failure
            .take()
            .map_or_else(|| Ok((text, result.is_ok())), Err)
    })
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the message of the panic in idna 1.1.0's
//   From<PunycodeEncodeError> for ProcessingError (src/uts46.rs:441-447)

/// What idna 1.1.0 panics with when a write fails among a label's Punycode
/// digits: `write_punycode_label` converts the failure with a `From` impl
/// that is `unreachable!` (`src/uts46.rs:108-115`, `:441-447`), where any
/// other failed write is `SinkError` (`:435-439`).
pub const FAILED_PUNYCODE_WRITE: &str = "internal error: entered unreachable code: \
    Punycode overflows should not be possible due to PUNYCODE_ENCODE_MAX_INPUT_LENGTH";

// SPDX-SnippetEnd

/// `Uts46::process(domain_name, ascii_deny_list, hyphens, error_policy,
/// output_as_unicode, sink, ascii_sink)` (`src/uts46.rs:693-1045`), with a
/// Ruby callable as the closure and a Ruby callable for each sink's
/// writes, `writers`, the second `None` for no `ascii_sink`
/// (`gems/idna/docs/contributors/design.md`, "Sinks"): the outcome's
/// variant name, under `ProcessingSuccess` or `ProcessingError`.
///
/// The first exception the callable or a sink raised is raised instead,
/// whatever idna answered after it, and so is the panic idna makes of a
/// failed write inside a label's Punycode (`FAILED_PUNYCODE_WRITE`), as the
/// error rule in `docs/contributors/design/translation.md` has a panic
/// known by its whole message raise the crate's variant.
pub fn uts46_process(
    ruby: &Ruby,
    domain_name: RString,
    list: &DenyList,
    hyphens_name: Symbol,
    error_policy_name: Symbol,
    callable: Value,
    writers: (Value, Option<Value>),
) -> Result<&'static str, Error> {
    let (write, write_ascii) = writers;
    let domain_name = bytes(domain_name);
    let list = list.0;
    let hyphens = hyphens(ruby, hyphens_name)?;
    let error_policy = error_policy(ruby, error_policy_name)?;
    guarded(ruby, move || {
        let failure = Failure::default();
        let callback = OutputAsUnicode::new(ruby, callable, &failure);
        let mut sink = Sink::new(ruby, write, &failure);
        let mut ascii_sink = write_ascii.map(|write| Sink::new(ruby, write, &failure));
        let outcome = quietly(|| {
            Uts46::new().process(
                &domain_name,
                list,
                hyphens,
                error_policy,
                |label, tld, is_bidi| callback.decide(label, tld, is_bidi),
                &mut sink,
                ascii_sink.as_mut(),
            )
        });
        match (failure.take(), outcome) {
            (Some(error), Ok(_)) => Err(error),
            (Some(error), Err(panic)) if panic.0 == FAILED_PUNYCODE_WRITE => Err(error),
            (_, Err(panic)) => Err(panic.into_error(ruby)),
            (None, Ok(outcome)) => Ok(outcome_name(outcome)),
        }
    })
}

/// The integer value of the variant `name` of `enumeration`, as a Rust
/// caller reads it with `as` (`src/uts46.rs:354-433`): idna gives its
/// variants no discriminants, so each counts from 0 in declaration
/// order.
pub fn variant_to_i(ruby: &Ruby, enumeration: Symbol, name: Symbol) -> Result<isize, Error> {
    match enumeration.name()?.as_ref() {
        "Hyphens" => Ok(hyphens(ruby, name)? as isize),
        "DnsLength" => Ok(dns_length(ruby, name)? as isize),
        "ErrorPolicy" => Ok(error_policy(ruby, name)? as isize),
        "ProcessingSuccess" => Ok(processing_success(ruby, name)? as isize),
        "ProcessingError" => Ok(processing_error(ruby, name)? as isize),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no enumeration {other}"),
        )),
    }
}

/// The `ProcessingSuccess` variant named `name` (`src/uts46.rs:403-419`).
fn processing_success(ruby: &Ruby, name: Symbol) -> Result<ProcessingSuccess, Error> {
    match name.name()?.as_ref() {
        "Passthrough" => Ok(ProcessingSuccess::Passthrough),
        "WroteToSink" => Ok(ProcessingSuccess::WroteToSink),
        other => Err(unknown(ruby, "ProcessingSuccess", other)),
    }
}

/// The `ProcessingError` variant named `name` (`src/uts46.rs:421-433`).
fn processing_error(ruby: &Ruby, name: Symbol) -> Result<ProcessingError, Error> {
    match name.name()?.as_ref() {
        "ValidityError" => Ok(ProcessingError::ValidityError),
        "SinkError" => Ok(ProcessingError::SinkError),
        other => Err(unknown(ruby, "ProcessingError", other)),
    }
}

/// The `Debug` text of `ProcessingSuccess` variant `name` (`src/uts46.rs:404`),
/// formatted by Rust, raising `Error` for a panic in it.
pub fn processing_success_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let value = processing_success(ruby, name)?;
    debug_text(&value).map_err(|panic| panic.into_error(ruby))
}

/// The `Debug` text of `ProcessingError` variant `name` (`src/uts46.rs:422`),
/// formatted by Rust, raising `Error` for a panic in it.
pub fn processing_error_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let value = processing_error(ruby, name)?;
    debug_text(&value).map_err(|panic| panic.into_error(ruby))
}

/// The path, under `Uts46`, of the class `ProcessingError::from` makes of
/// a `fmt::Error` (`src/uts46.rs:435-439`), which Ruby's `Uts46#process`
/// raises for a sink whose `write` raises.
pub fn processing_error_from_fmt_error(ruby: &Ruby) -> Result<&'static str, Error> {
    guarded(ruby, || Ok(from_fmt_error()))
}

/// The name of the variant `ProcessingError::from(fmt::Error)` answers.
fn from_fmt_error() -> &'static str {
    outcome_name(Err(ProcessingError::from(std::fmt::Error)))
}

/// The path, under `Uts46`, of the value or class `outcome` names.
const fn outcome_name(outcome: Result<ProcessingSuccess, ProcessingError>) -> &'static str {
    match outcome {
        Ok(ProcessingSuccess::Passthrough) => "ProcessingSuccess::Passthrough",
        Ok(ProcessingSuccess::WroteToSink) => "ProcessingSuccess::WroteToSink",
        Err(ProcessingError::ValidityError) => "ProcessingError::ValidityError",
        Err(ProcessingError::SinkError) => "ProcessingError::SinkError",
    }
}

#[cfg(test)]
mod tests {
    use super::{from_fmt_error, outcome_name, refusal};
    use crate::debug_text;
    use idna::uts46::{
        AsciiDenyList, DnsLength, ErrorPolicy, Hyphens, ProcessingError, ProcessingSuccess, Uts46,
    };

    /// The message `AsciiDenyList::new` panics with for `deny_list`.
    fn idnas_panic(deny_list: &str) -> String {
        let payload = std::panic::catch_unwind(|| AsciiDenyList::new(false, deny_list))
            .err()
            .expect("idna panics");
        crate::panic_of(&payload).0
    }

    #[test]
    fn each_refusal_is_idnas_own_panic() {
        for list in ["é", ".", "-", "7", "q", "Q", "%-", "%a."] {
            assert_eq!(refusal(list), Some(idnas_panic(list).as_str()), "{list}");
        }
    }

    #[test]
    fn idna_accepts_what_is_not_refused() {
        assert_eq!(refusal(""), None);
        assert_eq!(refusal("%#/:<>?@[\\]^|"), None);
        assert!(AsciiDenyList::new(true, "%#/:<>?@[\\]^|") == AsciiDenyList::URL);
    }

    #[test]
    fn debug_texts_are_idnas_own() {
        let text = |value: &dyn std::fmt::Debug| debug_text(value).expect("no panic");
        assert_eq!(text(&ProcessingSuccess::Passthrough), "Passthrough");
        assert_eq!(text(&ProcessingSuccess::WroteToSink), "WroteToSink");
        assert_eq!(text(&ProcessingError::ValidityError), "ValidityError");
        assert_eq!(text(&ProcessingError::SinkError), "SinkError");
        for success in [
            ProcessingSuccess::Passthrough,
            ProcessingSuccess::WroteToSink,
        ] {
            assert_eq!(text(&success), format!("{success:?}"));
        }
        for error in [ProcessingError::ValidityError, ProcessingError::SinkError] {
            assert_eq!(text(&error), format!("{error:?}"));
        }
    }

    /// A sink that refuses every write.
    struct FailingSink;

    impl std::fmt::Write for FailingSink {
        fn write_str(&mut self, _: &str) -> std::fmt::Result {
            Err(std::fmt::Error)
        }
    }

    // A failed write is idna's SinkError (src/uts46.rs:428-439), which the
    // gem raises as the exception the Ruby sink raised, and its name is the
    // class that exception is for an object sink.
    #[test]
    fn a_failing_sink_is_idnas_sink_error() {
        let outcome = Uts46::new().process(
            "Bücher.example".as_bytes(),
            AsciiDenyList::URL,
            Hyphens::Allow,
            ErrorPolicy::FailFast,
            |_, _, _| true,
            &mut FailingSink,
            None,
        );
        assert_eq!(outcome, Err(ProcessingError::SinkError));
        assert_eq!(outcome_name(outcome), "ProcessingError::SinkError");
    }

    /// The numbers a Rust caller reads with `as`, which Ruby's `to_i`
    /// answers for each variant.
    #[test]
    fn integer_values_are_idnas_own_casts() {
        assert_eq!(Hyphens::Allow as isize, 0);
        assert_eq!(Hyphens::CheckFirstLast as isize, 1);
        assert_eq!(Hyphens::Check as isize, 2);
        assert_eq!(DnsLength::Ignore as isize, 0);
        assert_eq!(DnsLength::VerifyAllowRootDot as isize, 1);
        assert_eq!(DnsLength::Verify as isize, 2);
        assert_eq!(ErrorPolicy::FailFast as isize, 0);
        assert_eq!(ErrorPolicy::MarkErrors as isize, 1);
        assert_eq!(ProcessingSuccess::Passthrough as isize, 0);
        assert_eq!(ProcessingSuccess::WroteToSink as isize, 1);
        assert_eq!(ProcessingError::ValidityError as isize, 0);
        assert_eq!(ProcessingError::SinkError as isize, 1);
    }

    /// A sink that fails its `fail_at`th write, counted from 1, as a Ruby
    /// sink does whose `write` raises there.
    struct FailingAt {
        writes: Vec<String>,
        fail_at: usize,
    }

    impl std::fmt::Write for FailingAt {
        fn write_str(&mut self, piece: &str) -> std::fmt::Result {
            self.writes.push(piece.to_owned());
            if self.writes.len() == self.fail_at {
                Err(std::fmt::Error)
            } else {
                Ok(())
            }
        }
    }

    /// `bücher.example` converted to ASCII, into a sink that fails its
    /// `fail_at`th write: what idna answered or the panic it made, and the
    /// writes.
    fn to_ascii_failing_at(
        fail_at: usize,
    ) -> (
        Result<Result<ProcessingSuccess, ProcessingError>, crate::Panic>,
        Vec<String>,
    ) {
        let mut sink = FailingAt {
            writes: Vec::new(),
            fail_at,
        };
        let outcome = crate::capture(|| {
            Uts46::new().process(
                "bücher.example".as_bytes(),
                AsciiDenyList::URL,
                Hyphens::Allow,
                ErrorPolicy::FailFast,
                |_, _, _| false,
                &mut sink,
                None,
            )
        });
        (outcome, sink.writes)
    }

    // idna writes "xn--" itself and then its Punycode encoder writes the
    // label's letters, so a failure of the second write is SinkError and a
    // failure of the third, the "b", panics with the message the gem knows.
    #[test]
    fn a_failed_write_inside_punycode_panics_with_the_known_message() {
        let (outcome, writes) = to_ascii_failing_at(2);
        assert_eq!(outcome, Ok(Err(ProcessingError::SinkError)));
        assert_eq!(writes, ["", "xn--"]);

        let (outcome, writes) = to_ascii_failing_at(3);
        assert_eq!(
            outcome,
            Err(crate::Panic(super::FAILED_PUNYCODE_WRITE.to_owned()))
        );
        assert_eq!(writes, ["", "xn--", "b"]);
    }

    // `From<fmt::Error> for ProcessingError` (src/uts46.rs:435-439) is what
    // `?` applies to a failed write, so it answers what the failing sink
    // above drives idna to.
    #[test]
    fn a_fmt_error_becomes_idnas_sink_error() {
        assert_eq!(
            ProcessingError::from(std::fmt::Error),
            ProcessingError::SinkError
        );
        assert_eq!(from_fmt_error(), "ProcessingError::SinkError");
    }

    #[test]
    fn outcomes_name_their_variants() {
        assert_eq!(
            outcome_name(Ok(ProcessingSuccess::Passthrough)),
            "ProcessingSuccess::Passthrough"
        );
        assert_eq!(
            outcome_name(Ok(ProcessingSuccess::WroteToSink)),
            "ProcessingSuccess::WroteToSink"
        );
        assert_eq!(
            outcome_name(Err(ProcessingError::ValidityError)),
            "ProcessingError::ValidityError"
        );
        assert_eq!(
            outcome_name(Err(ProcessingError::SinkError)),
            "ProcessingError::SinkError"
        );
    }

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Debug texts of idna 1.1.0's ProcessingError
    //   (src/uts46.rs:421-433), which Ruby's messages copy

    #[test]
    fn processing_errors_debug_as_their_names() {
        assert_eq!(
            format!("{:?}", ProcessingError::ValidityError),
            "ValidityError"
        );
        assert_eq!(format!("{:?}", ProcessingError::SinkError), "SinkError");
    }

    // SPDX-SnippetEnd
}
