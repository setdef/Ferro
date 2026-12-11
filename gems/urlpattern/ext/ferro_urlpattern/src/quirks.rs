// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The functions of urlpattern's `quirks` module (urlpattern 0.6.0
//! `src/quirks.rs`), on `Ferro::Urlpattern::Native` as the rest of the
//! extension's are. Its values cross as plain Arrays: a `quirks`
//! `UrlPatternInit` as its nine fields, the base URL as the crate's own
//! text, and a `StringOrInit` as its variant's name and its value.

use std::borrow::Cow;

use magnus::{function, prelude::*, Error, IntoValue, RArray, RModule, RString, Ruby, Value};
use urlpattern::quirks::{self, MatchInput, StringOrInit, UrlPatternInit};
use urlpattern::UrlPatternMatchInput;

use super::{argument_error, collect_array, guarded, init_value, match_input_of, raise};

/// A `quirks::UrlPatternInit` from the Array of its nine fields.
fn quirks_init_of(parts: RArray) -> Result<UrlPatternInit, Error> {
    Ok(UrlPatternInit {
        protocol: parts.entry(0)?,
        username: parts.entry(1)?,
        password: parts.entry(2)?,
        hostname: parts.entry(3)?,
        port: parts.entry(4)?,
        pathname: parts.entry(5)?,
        search: parts.entry(6)?,
        hash: parts.entry(7)?,
        base_url: parts.entry(8)?,
    })
}

/// The Array of nine fields for a `quirks::UrlPatternInit`.
fn quirks_init_value(ruby: &Ruby, init: &UrlPatternInit) -> Value {
    collect_array(
        ruby,
        [
            &init.protocol,
            &init.username,
            &init.password,
            &init.hostname,
            &init.port,
            &init.pathname,
            &init.search,
            &init.hash,
            &init.base_url,
        ]
        .into_iter()
        .map(|field| field.clone().into_value_with(ruby)),
    )
    .as_value()
}

/// A `StringOrInit` from `[variant, value]`: `"String"` with the text, or
/// `"Init"` with a `quirks::UrlPatternInit`'s nine fields.
fn string_or_init_of(ruby: &Ruby, parts: RArray) -> Result<StringOrInit<'static>, Error> {
    let variant: String = parts.entry(0)?;
    match variant.as_str() {
        "String" => Ok(StringOrInit::String(Cow::Owned(parts.entry(1)?))),
        "Init" => Ok(StringOrInit::Init(quirks_init_of(parts.entry(1)?)?)),
        other => Err(argument_error(ruby, format!("unknown input {other}"))),
    }
}

/// The `[variant, value]` of a `StringOrInit`, as `string_or_init_of`
/// reads it.
fn string_or_init_value(ruby: &Ruby, input: &StringOrInit) -> Value {
    match input {
        StringOrInit::String(text) => {
            ary![ruby; "String".into_value_with(ruby), text.as_ref().into_value_with(ruby)]
        }
        StringOrInit::Init(init) => {
            ary![ruby; "Init".into_value_with(ruby), quirks_init_value(ruby, init)]
        }
    }
    .as_value()
}

/// The `[variant, value]` of a `UrlPatternMatchInput`, as `match_input_of`
/// reads it: an init's nine fields, or a URL's text.
fn match_input_value(ruby: &Ruby, input: &UrlPatternMatchInput) -> Value {
    match input {
        UrlPatternMatchInput::Init(init) => {
            ary![ruby; "Init".into_value_with(ruby), init_value(ruby, init)]
        }
        UrlPatternMatchInput::Url(url) => {
            ary![ruby; "Url".into_value_with(ruby), url.as_str().into_value_with(ruby)]
        }
    }
    .as_value()
}

/// `Native.quirks_process_construct_pattern_input(input, base_url)`:
/// `quirks::process_construct_pattern_input`, answering the init's nine
/// fields as `init_value` writes them.
fn process_construct_pattern_input(
    ruby: &Ruby,
    input: RArray,
    base_url: Option<RString>,
) -> Result<Value, Error> {
    let input = string_or_init_of(ruby, input)?;
    let base_url = base_url.map(RString::to_string).transpose()?;
    let init = guarded(ruby, || {
        quirks::process_construct_pattern_input(input, base_url.as_deref())
    })?
    .map_err(|error| raise(ruby, &error))?;
    Ok(init_value(ruby, &init))
}

/// `Native.quirks_process_match_input(input, base_url_str)`:
/// `quirks::process_match_input`, answering `nil`, or the match input as
/// `match_input_value` writes it with the crate's `Inputs`, the input and
/// the base URL's text.
fn process_match_input(
    ruby: &Ruby,
    input: RArray,
    base_url_str: Option<RString>,
) -> Result<Value, Error> {
    let input = string_or_init_of(ruby, input)?;
    let base_url_str = base_url_str.map(RString::to_string).transpose()?;
    let processed = guarded(ruby, || {
        quirks::process_match_input(input, base_url_str.as_deref())
    })?
    .map_err(|error| raise(ruby, &error))?;
    let Some((match_input, (given, base))) = processed else {
        return Ok(ruby.qnil().as_value());
    };
    Ok(ary![
        ruby;
        match_input_value(ruby, &match_input),
        ary![ruby; string_or_init_value(ruby, &given), base.into_value_with(ruby)].as_value()
    ]
    .as_value())
}

/// `Native.quirks_parse_match_input(input)`: `quirks::parse_match_input`,
/// answering `nil` or the eight fields of the `MatchInput`.
fn parse_match_input(ruby: &Ruby, input: RArray) -> Result<Value, Error> {
    let input = match_input_of(ruby, input)?;
    let parsed = guarded(ruby, || quirks::parse_match_input(input))?;
    Ok(parsed.map_or_else(
        || ruby.qnil().as_value(),
        |parsed| match_fields_value(ruby, parsed),
    ))
}

/// The Array of a `MatchInput`'s eight fields.
fn match_fields_value(ruby: &Ruby, input: MatchInput) -> Value {
    collect_array(
        ruby,
        [
            input.protocol,
            input.username,
            input.password,
            input.hostname,
            input.port,
            input.pathname,
            input.search,
            input.hash,
        ]
        .into_iter()
        .map(|field| field.into_value_with(ruby)),
    )
    .as_value()
}

/// Defines the `quirks` functions on `native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "quirks_process_construct_pattern_input",
        function!(process_construct_pattern_input, 2),
    )?;
    native.define_singleton_method(
        "quirks_process_match_input",
        function!(process_match_input, 2),
    )?;
    native.define_singleton_method("quirks_parse_match_input", function!(parse_match_input, 1))?;
    Ok(())
}
