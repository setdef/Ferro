// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! url's values: `Host`, `Origin`, `OpaqueOrigin`, `ParseError`, and
//! `SyntaxViolation` (url 2.5.9 `src/host.rs`, `src/origin.rs`,
//! `src/parser.rs`).
//!
//! A host crosses as `[variant, value]`: `["Domain", String]`,
//! `["Ipv4", Integer]`, or `["Ipv6", Integer]`, the address as its number. An
//! origin crosses as `["Opaque", Native::OpaqueOrigin]` or
//! `["Tuple", scheme, host, port]` (`gems/url/docs/contributors/design.md`,
//! "How the halves divide the work").

use std::cmp::Ordering;
use std::net::{Ipv4Addr, Ipv6Addr};

use magnus::{
    function, prelude::*, Error, Exception, IntoValue, RArray, RModule, Ruby, Symbol, Value,
};
use url::{Host, OpaqueOrigin, Origin, ParseError, SyntaxViolation};

use crate::native_url::position;
use crate::{
    capture, class, cloned, debug_text, display_text, equal, guarded, hashed, panicked, raise,
    Panic,
};

/// The Ruby `Ferro::Url::Native::OpaqueOrigin`, which
/// `Ferro::Url::OpaqueOrigin` holds. url keeps its number private
/// (`src/origin.rs:115-117`), so Ruby holds the value itself.
#[magnus::wrap(
    class = "Ferro::Url::Native::OpaqueOrigin",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NativeOpaqueOrigin(pub OpaqueOrigin);

/// `host` as Ruby holds it: `[variant, value]`.
pub fn host_to_ruby<S: AsRef<str>>(ruby: &Ruby, host: &Host<S>) -> RArray {
    let (variant, value): (&str, Value) = match host {
        Host::Domain(domain) => (
            "Domain",
            ruby.str_new(domain.as_ref()).into_value_with(ruby),
        ),
        Host::Ipv4(address) => ("Ipv4", u32::from(*address).into_value_with(ruby)),
        Host::Ipv6(address) => (
            "Ipv6",
            ruby.integer_from_u128(u128::from(*address))
                .into_value_with(ruby),
        ),
    };
    ruby.ary_new_from_values(&[variant.into_value_with(ruby), value])
}

/// The `Host<String>` a Ruby `[variant, value]` describes.
pub fn host_from_ruby(ruby: &Ruby, parts: RArray) -> Result<Host, Error> {
    let variant: String = parts.entry(0)?;
    match variant.as_str() {
        "Domain" => Ok(Host::Domain(parts.entry(1)?)),
        "Ipv4" => Ok(Host::Ipv4(Ipv4Addr::from(parts.entry::<u32>(1)?))),
        "Ipv6" => Ok(Host::Ipv6(Ipv6Addr::from(parts.entry::<u128>(1)?))),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no Host variant {other}"),
        )),
    }
}

/// `origin` as Ruby holds it.
pub fn origin_to_ruby(ruby: &Ruby, origin: Origin) -> RArray {
    match origin {
        Origin::Opaque(opaque) => ruby.ary_new_from_values(&[
            "Opaque".into_value_with(ruby),
            NativeOpaqueOrigin(opaque).into_value_with(ruby),
        ]),
        Origin::Tuple(scheme, host, port) => ruby.ary_new_from_values(&[
            "Tuple".into_value_with(ruby),
            scheme.into_value_with(ruby),
            host_to_ruby(ruby, &host).into_value_with(ruby),
            port.into_value_with(ruby),
        ]),
    }
}

/// The `Origin` a Ruby origin describes.
fn origin_from_ruby(ruby: &Ruby, parts: RArray) -> Result<Origin, Error> {
    let variant: String = parts.entry(0)?;
    match variant.as_str() {
        "Opaque" => Ok(Origin::Opaque(
            cloned(&parts.entry::<&NativeOpaqueOrigin>(1)?.0)
                .map_err(|panic| panic.into_error(ruby))?,
        )),
        "Tuple" => Ok(Origin::Tuple(
            parts.entry(1)?,
            host_from_ruby(ruby, parts.entry(2)?)?,
            parts.entry(3)?,
        )),
        other => Err(Error::new(
            ruby.exception_arg_error(),
            format!("no Origin variant {other}"),
        )),
    }
}

/// A text argument as url and `form_urlencoded` take it, a `&str` or
/// `String`: the UTF-8 text magnus converts a Ruby object to, through
/// `to_str`, raising `TypeError` or `EncodingError` as for every text
/// argument. The Ruby side reads through it what it holds or hands on as
/// text before url sees it: a hand-built `Host::Domain`'s domain and
/// `Origin::Tuple`'s scheme, and each name and value a `Serializer` hands
/// an encoding override, which `form_urlencoded` calls with that text
/// (`form_urlencoded` 1.2.3 `src/lib.rs:383-392`).
const fn text(text: String) -> String {
    text
}

/// A `u16` as magnus converts a Ruby object to one, raising `TypeError` or
/// `RangeError` as for every `u16` argument: an `Origin::Tuple`'s port
/// (`src/origin.rs:63`).
const fn u16_value(value: u16) -> u16 {
    value
}

/// The class path, under `Ferro::Url`, of url's `ParseError` variant
/// (`src/parser.rs:87-98`). A variant a later url adds goes to the base
/// class, since the enum is `#[non_exhaustive]`.
pub const fn parse_error_path(error: ParseError) -> &'static str {
    match error {
        ParseError::EmptyHost => "ParseError::EmptyHost",
        ParseError::IdnaError => "ParseError::IdnaError",
        ParseError::InvalidPort => "ParseError::InvalidPort",
        ParseError::InvalidIpv4Address => "ParseError::InvalidIpv4Address",
        ParseError::InvalidIpv6Address => "ParseError::InvalidIpv6Address",
        ParseError::InvalidDomainCharacter => "ParseError::InvalidDomainCharacter",
        ParseError::RelativeUrlWithoutBase => "ParseError::RelativeUrlWithoutBase",
        ParseError::RelativeUrlWithCannotBeABaseBase => {
            "ParseError::RelativeUrlWithCannotBeABaseBase"
        }
        ParseError::SetHostOnCannotBeABaseUrl => "ParseError::SetHostOnCannotBeABaseUrl",
        ParseError::Overflow => "ParseError::Overflow",
        _ => "ParseError",
    }
}

/// url's `ParseError` variant named `name`, the last part of its Ruby
/// class's name (`src/parser.rs:49-98`).
fn parse_error_named(name: &str) -> Option<ParseError> {
    Some(match name {
        "EmptyHost" => ParseError::EmptyHost,
        "IdnaError" => ParseError::IdnaError,
        "InvalidPort" => ParseError::InvalidPort,
        "InvalidIpv4Address" => ParseError::InvalidIpv4Address,
        "InvalidIpv6Address" => ParseError::InvalidIpv6Address,
        "InvalidDomainCharacter" => ParseError::InvalidDomainCharacter,
        "RelativeUrlWithoutBase" => ParseError::RelativeUrlWithoutBase,
        "RelativeUrlWithCannotBeABaseBase" => ParseError::RelativeUrlWithCannotBeABaseBase,
        "SetHostOnCannotBeABaseUrl" => ParseError::SetHostOnCannotBeABaseUrl,
        "Overflow" => ParseError::Overflow,
        _ => return None,
    })
}

/// `ArgumentError` for a variant name the Ruby side never sends.
fn no_variant(ruby: &Ruby, what: &str, name: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("no {what} variant {name}"),
    )
}

/// What std's `Error` answers for url's `ParseError` (`src/parser.rs:82`,
/// `:85`): `description`, `source`, and `cause`. Both impls are empty, so
/// the trait's defaults answer, and no variant holds an error, so `source`
/// and `cause` are `None` and Ruby gets `nil`. `name` is a variant's name,
/// or `nil` for the base class, which stands for a variant the gem has no
/// class for: the impl is the same for every variant, so the answer is the
/// one for any. An answer that is an error is raised as the gem's base
/// `Error`, since the gem has no Ruby value for it.
fn parse_error_std(ruby: &Ruby, name: Option<Symbol>) -> Result<RArray, Error> {
    let error = match name {
        None => ParseError::EmptyHost,
        Some(name) => {
            let name = name.name()?;
            parse_error_named(&name).ok_or_else(|| no_variant(ruby, "ParseError", &name))?
        }
    };
    let (description, source, cause) =
        capture(|| std_answers(&error)).map_err(|panic| panic.into_error(ruby))?;
    if let Some(held) = source.or(cause) {
        return Err(crate::error(
            ruby,
            format!("url's ParseError answered an error the gem has no Ruby value for: {held}"),
        ));
    }
    Ok(ruby.ary_new_from_values(&[
        ruby.str_new(&description).as_value(),
        ruby.qnil().as_value(),
        ruby.qnil().as_value(),
    ]))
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

/// `ParseError`'s derived `Debug` (`src/parser.rs:55`) for the variant
/// named `name`, formatted by Rust.
fn parse_error_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let name = name.name()?;
    let error = parse_error_named(&name).ok_or_else(|| no_variant(ruby, "ParseError", &name))?;
    debug_text(&error).map_err(|panic| panic.into_error(ruby))
}

/// The integer value of url's `ParseError` variant named `name`, Rust's
/// `error as u8`: a fieldless enum's discriminant, which Rust code outside
/// url can take though the enum is `#[non_exhaustive]` (`src/parser.rs:55-98`).
fn parse_error_to_i(ruby: &Ruby, name: Symbol) -> Result<u8, Error> {
    let name = name.name()?;
    let error = parse_error_named(&name).ok_or_else(|| no_variant(ruby, "ParseError", &name))?;
    Ok(error as u8)
}

/// url's `ParseError` as a Ruby exception, with its `Display` text
/// (`src/parser.rs:63-71`). A panic in that `Display` raises `Error`, and
/// never another `ParseError`, so the two cannot call each other forever.
pub fn parse_error(ruby: &Ruby, error: ParseError) -> Error {
    let path = parse_error_path(error);
    let texts = display_text(&error).and_then(|message| Ok((message, debug_text(&error)?)));
    match texts {
        Ok((message, _)) if path != "ParseError" => raise(ruby, path, message),
        Ok((message, debug)) => reported_parse_error(ruby, &debug, &message, error as u8),
        Err(panic) => crate::error(ruby, panicked(&panic)),
    }
}

/// The base `ParseError` for a variant the gem has no class for, which a
/// later url may add, since the enum is `#[non_exhaustive]`: built by the
/// Ruby class's private `reported`, so that its `debug` answers url's
/// `Debug` text and its integer value (`gems/url/docs/contributors/design.md`,
/// "Errors").
fn reported_parse_error(ruby: &Ruby, debug: &str, message: &str, to_i: u8) -> Error {
    class(ruby, "ParseError")
        .and_then(|class| class.funcall::<_, _, Exception>("reported", (debug, message, to_i)))
        .map_or_else(|error| error, Error::from)
}

/// The constant name of url's `SyntaxViolation` variant
/// (`src/parser.rs:106-150`), its derived `Debug` text (`src/parser.rs:112`).
pub fn syntax_violation_name(violation: SyntaxViolation) -> Result<String, Panic> {
    debug_text(&violation)
}

/// The `SyntaxViolation` named `name`.
fn syntax_violation(name: &str) -> Option<SyntaxViolation> {
    Some(match name {
        "Backslash" => SyntaxViolation::Backslash,
        "C0SpaceIgnored" => SyntaxViolation::C0SpaceIgnored,
        "EmbeddedCredentials" => SyntaxViolation::EmbeddedCredentials,
        "ExpectedDoubleSlash" => SyntaxViolation::ExpectedDoubleSlash,
        "ExpectedFileDoubleSlash" => SyntaxViolation::ExpectedFileDoubleSlash,
        "FileWithHostAndWindowsDrive" => SyntaxViolation::FileWithHostAndWindowsDrive,
        "NonUrlCodePoint" => SyntaxViolation::NonUrlCodePoint,
        "NullInFragment" => SyntaxViolation::NullInFragment,
        "PercentDecode" => SyntaxViolation::PercentDecode,
        "TabOrNewlineIgnored" => SyntaxViolation::TabOrNewlineIgnored,
        "UnencodedAtSign" => SyntaxViolation::UnencodedAtSign,
        _ => return None,
    })
}

/// `SyntaxViolation::description` (`src/parser.rs:123-131`) of the variant
/// named `name`.
fn syntax_violation_description(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let name = name.name()?;
    let violation =
        syntax_violation(&name).ok_or_else(|| no_variant(ruby, "SyntaxViolation", &name))?;
    capture(|| violation.description().to_owned()).map_err(|panic| panic.into_error(ruby))
}

/// `SyntaxViolation`'s derived `Debug` (`src/parser.rs:112`) for the
/// variant named `name`, formatted by Rust.
fn syntax_violation_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let name = name.name()?;
    let violation =
        syntax_violation(&name).ok_or_else(|| no_variant(ruby, "SyntaxViolation", &name))?;
    syntax_violation_name(violation).map_err(|panic| panic.into_error(ruby))
}

/// The integer value of url's `SyntaxViolation` named `name`, Rust's
/// `violation as u8`: a fieldless enum's discriminant, which Rust code
/// outside url can take though the enum is `#[non_exhaustive]`
/// (`src/parser.rs:106-150`).
fn syntax_violation_to_i(ruby: &Ruby, name: Symbol) -> Result<u8, Error> {
    let name = name.name()?;
    let violation =
        syntax_violation(&name).ok_or_else(|| no_variant(ruby, "SyntaxViolation", &name))?;
    Ok(violation as u8)
}

/// `Position`'s derived `Debug` (`src/slicing.rs:104`) for the variant
/// named `name`, formatted by Rust.
fn position_debug(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let position = position(ruby, name)?;
    debug_text(&position).map_err(|panic| panic.into_error(ruby))
}

/// The integer value of the `Position` named `name`, Rust's
/// `position as u8`: a fieldless enum's discriminant, 0 for
/// `BeforeScheme` to 15 for `AfterFragment` (`src/slicing.rs:104-122`).
fn position_to_i(ruby: &Ruby, name: Symbol) -> Result<u8, Error> {
    Ok(position(ruby, name)? as u8)
}

/// `Host::parse(input)` (`src/host.rs:78-83`).
fn host_parse(ruby: &Ruby, input: String) -> Result<RArray, Error> {
    guarded(ruby, move || {
        Host::parse(&input)
            .map(|host| host_to_ruby(ruby, &host))
            .map_err(|error| parse_error(ruby, error))
    })
}

/// `Host::parse_opaque(input)` (`src/host.rs:85-88`).
fn host_parse_opaque(ruby: &Ruby, input: String) -> Result<RArray, Error> {
    guarded(ruby, move || {
        Host::parse_opaque(&input)
            .map(|host| host_to_ruby(ruby, &host))
            .map_err(|error| parse_error(ruby, error))
    })
}

/// `Host`'s `Display` (`src/host.rs:186-198`).
fn host_to_s(ruby: &Ruby, parts: RArray) -> Result<String, Error> {
    let host = host_from_ruby(ruby, parts)?;
    guarded(ruby, move || Ok(host.to_string()))
}

/// `Host`'s derived `Debug` (`src/host.rs:45`), formatted by Rust:
/// `Domain("example.com")`, `Ipv4(1.2.3.4)`, `Ipv6(::1)`.
fn host_debug(ruby: &Ruby, parts: RArray) -> Result<String, Error> {
    let host = host_from_ruby(ruby, parts)?;
    guarded(ruby, move || Ok(format!("{host:?}")))
}

/// `Host`'s derived `Ord` (`src/host.rs:44`): -1, 0, or 1.
fn host_cmp(ruby: &Ruby, left: RArray, right: RArray) -> Result<i8, Error> {
    let left = host_from_ruby(ruby, left)?;
    let right = host_from_ruby(ruby, right)?;
    guarded(ruby, move || {
        Ok(match left.cmp(&right) {
            Ordering::Less => -1,
            Ordering::Equal => 0,
            Ordering::Greater => 1,
        })
    })
}

/// `Origin::new_opaque()` (`src/origin.rs:67-71`).
fn origin_new_opaque(ruby: &Ruby) -> Result<RArray, Error> {
    guarded(ruby, || Ok(origin_to_ruby(ruby, Origin::new_opaque())))
}

/// `Origin::ascii_serialization` (`src/origin.rs:79-91`).
fn origin_ascii_serialization(ruby: &Ruby, parts: RArray) -> Result<String, Error> {
    let origin = origin_from_ruby(ruby, parts)?;
    guarded(ruby, move || Ok(origin.ascii_serialization()))
}

/// `Origin`'s derived `Debug` (`src/origin.rs:57`), formatted by Rust:
/// `Tuple("https", Domain("example.com"), 443)` or
/// `Opaque(OpaqueOrigin(3))`.
fn origin_debug(ruby: &Ruby, parts: RArray) -> Result<String, Error> {
    let origin = origin_from_ruby(ruby, parts)?;
    guarded(ruby, move || Ok(format!("{origin:?}")))
}

/// `Origin::unicode_serialization` (`src/origin.rs:93-112`).
fn origin_unicode_serialization(ruby: &Ruby, parts: RArray) -> Result<String, Error> {
    let origin = origin_from_ruby(ruby, parts)?;
    guarded(ruby, move || Ok(origin.unicode_serialization()))
}

/// `OpaqueOrigin`'s derived `PartialEq` (`src/origin.rs:115`).
fn opaque_origin_eq(
    ruby: &Ruby,
    left: &NativeOpaqueOrigin,
    right: &NativeOpaqueOrigin,
) -> Result<bool, Error> {
    equal(&left.0, &right.0).map_err(|panic| panic.into_error(ruby))
}

/// `OpaqueOrigin`'s derived `Hash` (`src/origin.rs:115`), through std's
/// default hasher, whose keys are fixed, so equal origins hash alike.
fn opaque_origin_hash(ruby: &Ruby, origin: &NativeOpaqueOrigin) -> Result<u64, Error> {
    hashed(&origin.0).map_err(|panic| panic.into_error(ruby))
}

/// `OpaqueOrigin`'s derived `Debug` (`src/origin.rs:115`), formatted by
/// Rust: `OpaqueOrigin(3)`.
fn opaque_origin_debug(ruby: &Ruby, origin: &NativeOpaqueOrigin) -> Result<String, Error> {
    debug_text(&origin.0).map_err(|panic| panic.into_error(ruby))
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("text", function!(text, 1))?;
    native.define_singleton_method("u16", function!(u16_value, 1))?;
    native.define_singleton_method("host_parse", function!(host_parse, 1))?;
    native.define_singleton_method("host_parse_opaque", function!(host_parse_opaque, 1))?;
    native.define_singleton_method("host_to_s", function!(host_to_s, 1))?;
    native.define_singleton_method("host_cmp", function!(host_cmp, 2))?;
    native.define_singleton_method("host_debug", function!(host_debug, 1))?;
    native.define_singleton_method("origin_new_opaque", function!(origin_new_opaque, 0))?;
    native.define_singleton_method(
        "origin_ascii_serialization",
        function!(origin_ascii_serialization, 1),
    )?;
    native.define_singleton_method(
        "origin_unicode_serialization",
        function!(origin_unicode_serialization, 1),
    )?;
    native.define_singleton_method("origin_debug", function!(origin_debug, 1))?;
    native.define_singleton_method("opaque_origin_eq", function!(opaque_origin_eq, 2))?;
    native.define_singleton_method("opaque_origin_hash", function!(opaque_origin_hash, 1))?;
    native.define_singleton_method("opaque_origin_debug", function!(opaque_origin_debug, 1))?;
    native.define_singleton_method(
        "syntax_violation_description",
        function!(syntax_violation_description, 1),
    )?;
    native.define_singleton_method(
        "syntax_violation_debug",
        function!(syntax_violation_debug, 1),
    )?;
    native.define_singleton_method("syntax_violation_to_i", function!(syntax_violation_to_i, 1))?;
    native.define_singleton_method("parse_error_debug", function!(parse_error_debug, 1))?;
    native.define_singleton_method("parse_error_to_i", function!(parse_error_to_i, 1))?;
    native.define_singleton_method("parse_error_std", function!(parse_error_std, 1))?;
    native.define_singleton_method("position_debug", function!(position_debug, 1))?;
    native.define_singleton_method("position_to_i", function!(position_to_i, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{
        parse_error_named, parse_error_path, std_answers, syntax_violation, syntax_violation_name,
    };
    use std::net::{Ipv4Addr, Ipv6Addr};
    use url::{Host, Origin, ParseError, Position, SyntaxViolation};

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2013-2025 The rust-url developers
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetComment: the Display texts of url 2.5.9's ParseError and
    //   the descriptions of its SyntaxViolation (src/parser.rs:87-150),
    //   which these tests pin

    /// Both of url's impls of std's `Error` are empty (`src/parser.rs:82`,
    /// `:85`), so each variant answers the trait's defaults: std's
    /// `description` text, and no source or cause.
    #[test]
    fn every_parse_error_answers_the_defaults_of_stds_error() {
        for name in [
            "EmptyHost",
            "IdnaError",
            "InvalidPort",
            "InvalidIpv4Address",
            "InvalidIpv6Address",
            "InvalidDomainCharacter",
            "RelativeUrlWithoutBase",
            "RelativeUrlWithCannotBeABaseBase",
            "SetHostOnCannotBeABaseUrl",
            "Overflow",
        ] {
            let error = parse_error_named(name).unwrap();
            assert_eq!(
                std_answers(&error),
                (
                    "description() is deprecated; use Display".to_owned(),
                    None,
                    None
                ),
                "{name}"
            );
        }
    }

    /// An error that holds another answers it from `source`, and `cause`
    /// follows it, so the gem raises where it has no Ruby value for one.
    #[test]
    fn an_error_with_a_source_answers_it_for_source_and_cause() {
        #[derive(Debug)]
        struct Outer;
        impl std::fmt::Display for Outer {
            fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                write!(f, "outer")
            }
        }
        impl std::error::Error for Outer {
            fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
                Some(&ParseError::EmptyHost)
            }
        }
        let (_, source, cause) = std_answers(&Outer);
        assert_eq!(source.as_deref(), Some("empty host"));
        assert_eq!(cause, source);
    }

    #[test]
    fn each_parse_error_goes_to_its_class_with_urls_text() {
        let cases = [
            (ParseError::EmptyHost, "EmptyHost", "empty host"),
            (
                ParseError::IdnaError,
                "IdnaError",
                "invalid international domain name",
            ),
            (
                ParseError::InvalidPort,
                "InvalidPort",
                "invalid port number",
            ),
            (
                ParseError::InvalidIpv4Address,
                "InvalidIpv4Address",
                "invalid IPv4 address",
            ),
            (
                ParseError::InvalidIpv6Address,
                "InvalidIpv6Address",
                "invalid IPv6 address",
            ),
            (
                ParseError::InvalidDomainCharacter,
                "InvalidDomainCharacter",
                "invalid domain character",
            ),
            (
                ParseError::RelativeUrlWithoutBase,
                "RelativeUrlWithoutBase",
                "relative URL without a base",
            ),
            (
                ParseError::RelativeUrlWithCannotBeABaseBase,
                "RelativeUrlWithCannotBeABaseBase",
                "relative URL with a cannot-be-a-base base",
            ),
            (
                ParseError::SetHostOnCannotBeABaseUrl,
                "SetHostOnCannotBeABaseUrl",
                "a cannot-be-a-base URL doesn\u{2019}t have a host to set",
            ),
            (
                ParseError::Overflow,
                "Overflow",
                "URLs more than 4 GB are not supported",
            ),
        ];
        for (error, variant, text) in cases {
            assert_eq!(parse_error_path(error), format!("ParseError::{variant}"));
            assert_eq!(error.to_string(), text);
            assert_eq!(format!("{error:?}"), variant);
            assert_eq!(parse_error_named(variant), Some(error));
        }
        assert_eq!(parse_error_named("ParseError"), None);
    }

    #[test]
    fn each_syntax_violation_round_trips_by_name_with_its_description() {
        let cases = [
            (SyntaxViolation::Backslash, "backslash"),
            (
                SyntaxViolation::C0SpaceIgnored,
                "leading or trailing control or space character are ignored in URLs",
            ),
            (
                SyntaxViolation::EmbeddedCredentials,
                "embedding authentication information (username or password) in an URL is not recommended",
            ),
            (SyntaxViolation::ExpectedDoubleSlash, "expected //"),
            (SyntaxViolation::ExpectedFileDoubleSlash, "expected // after file:"),
            (
                SyntaxViolation::FileWithHostAndWindowsDrive,
                "file: with host and Windows drive letter",
            ),
            (SyntaxViolation::NonUrlCodePoint, "non-URL code point"),
            (
                SyntaxViolation::NullInFragment,
                "NULL characters are ignored in URL fragment identifiers",
            ),
            (SyntaxViolation::PercentDecode, "expected 2 hex digits after %"),
            (
                SyntaxViolation::TabOrNewlineIgnored,
                "tabs or newlines are ignored in URLs",
            ),
            (
                SyntaxViolation::UnencodedAtSign,
                "unencoded @ sign in username or password",
            ),
        ];
        for (violation, description) in cases {
            let name = syntax_violation_name(violation).expect("a name");
            assert_eq!(syntax_violation(&name), Some(violation));
            assert_eq!(violation.description(), description);
            assert_eq!(violation.to_string(), description);
        }
        assert_eq!(syntax_violation("Nope"), None);
    }

    #[test]
    fn the_values_debug_as_url_derives() {
        assert_eq!(
            format!("{:?}", Host::Domain("example.com".to_owned())),
            "Domain(\"example.com\")"
        );
        assert_eq!(
            format!("{:?}", Host::<String>::Ipv4(Ipv4Addr::new(1, 2, 3, 4))),
            "Ipv4(1.2.3.4)"
        );
        assert_eq!(
            format!("{:?}", Host::<String>::Ipv6(Ipv6Addr::LOCALHOST)),
            "Ipv6(::1)"
        );
        let tuple = Origin::Tuple(
            "https".to_owned(),
            Host::Domain("example.com".to_owned()),
            8443,
        );
        assert_eq!(
            format!("{tuple:?}"),
            "Tuple(\"https\", Domain(\"example.com\"), 8443)"
        );
        let opaque = format!("{:?}", Origin::new_opaque());
        assert!(opaque.starts_with("Opaque(OpaqueOrigin("), "{opaque}");
        assert_eq!(format!("{:?}", Position::BeforePath), "BeforePath");
    }

    // SPDX-SnippetEnd

    /// `Position as u8`, the integer value Ruby's `Position#to_i` answers,
    /// counts from 0 in url's declaration order (`src/slicing.rs:104-122`),
    /// so a url that reorders or adds a variant fails here.
    #[test]
    fn each_position_casts_to_its_place_in_urls_declaration() {
        let positions = [
            Position::BeforeScheme,
            Position::AfterScheme,
            Position::BeforeUsername,
            Position::AfterUsername,
            Position::BeforePassword,
            Position::AfterPassword,
            Position::BeforeHost,
            Position::AfterHost,
            Position::BeforePort,
            Position::AfterPort,
            Position::BeforePath,
            Position::AfterPath,
            Position::BeforeQuery,
            Position::AfterQuery,
            Position::BeforeFragment,
            Position::AfterFragment,
        ];
        for (value, position) in (0_u8..).zip(positions) {
            assert_eq!(position as u8, value, "{position:?}");
        }
    }
}
