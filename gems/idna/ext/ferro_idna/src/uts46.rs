// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! idna's crate-level functions, its `punycode` module, and its `uts46`
//! module (idna 1.1.0 `src/lib.rs`, `src/punycode.rs`, `src/uts46.rs`).

use idna::uts46::{
    AsciiDenyList, DnsLength, ErrorPolicy, Hyphens, ProcessingError, ProcessingSuccess, Uts46,
};
use magnus::{Error, RString, Ruby, Symbol, Value};

use crate::callback::{Failure, OutputAsUnicode, Sink};
use ferro_idna_core::uts46::{from_fmt_error, outcome_name, refusal, FAILED_PUNYCODE_WRITE};
use ferro_idna_core::{debug_text, equal, quietly};

use crate::{errors, guarded, panic_error};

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
    equal(&left.0, &right.0).map_err(|panic| panic_error(ruby, &panic))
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
            (_, Err(panic)) => Err(panic_error(ruby, &panic)),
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
    debug_text(&value).map_err(|panic| panic_error(ruby, &panic))
}

/// The `Debug` text of `ProcessingError` variant `name` (`src/uts46.rs:422`),
/// formatted by Rust, raising `Error` for a panic in it.
pub fn processing_error_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let value = processing_error(ruby, name)?;
    debug_text(&value).map_err(|panic| panic_error(ruby, &panic))
}

/// The path, under `Uts46`, of the class `ProcessingError::from` makes of
/// a `fmt::Error` (`src/uts46.rs:435-439`), which Ruby's `Uts46#process`
/// raises for a sink whose `write` raises.
pub fn processing_error_from_fmt_error(ruby: &Ruby) -> Result<&'static str, Error> {
    guarded(ruby, || Ok(from_fmt_error()))
}
