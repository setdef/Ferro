// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

use ferro_url_core::values::{
    parse_error_named, parse_error_path, std_answers, syntax_violation, syntax_violation_name,
};
use ferro_url_core::{cloned, debug_text, display_text, equal, hashed, panicked};
use magnus::{
    function, prelude::*, Error, Exception, IntoValue, RArray, RModule, Ruby, Symbol, Value,
};
use url::{Host, OpaqueOrigin, Origin, ParseError};

use crate::native_url::position;
use crate::{class, guarded, raise, Raise};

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
        ferro_url_core::capture(|| std_answers(&error)).map_err(|panic| panic.into_error(ruby))?;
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
/// `Debug` text and its integer value.
fn reported_parse_error(ruby: &Ruby, debug: &str, message: &str, to_i: u8) -> Error {
    class(ruby, "ParseError")
        .and_then(|class| class.funcall::<_, _, Exception>("reported", (debug, message, to_i)))
        .map_or_else(|error| error, Error::from)
}

/// `SyntaxViolation::description` (`src/parser.rs:123-131`) of the variant
/// named `name`.
fn syntax_violation_description(ruby: &Ruby, name: Symbol) -> Result<String, Error> {
    let name = name.name()?;
    let violation =
        syntax_violation(&name).ok_or_else(|| no_variant(ruby, "SyntaxViolation", &name))?;
    ferro_url_core::capture(|| violation.description().to_owned())
        .map_err(|panic| panic.into_error(ruby))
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
