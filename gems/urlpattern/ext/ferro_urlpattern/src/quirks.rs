// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The functions of urlpattern's `quirks` module (urlpattern 0.6.0
//! `src/quirks.rs`), on `Ferro::Urlpattern::Native` as the rest of the
//! extension's are. Its values cross as plain Arrays: a `quirks`
//! `UrlPatternInit` as its nine fields, the base URL as the crate's own
//! text, and a `StringOrInit` as its variant's name and its value.

use std::borrow::Cow;

use super::{magnus, regex, urlpattern};
use magnus::{function, prelude::*, Error, IntoValue, RArray, RModule, RString, Ruby, Value};
use regex::Regex;
use urlpattern::quirks::{
    self, InnerMatcher, MatchInput, Matcher, StringOrInit, UrlPatternComponent, UrlPatternInit,
};
use urlpattern::UrlPatternMatchInput;

use super::{
    argument_error, caller, collect_array, component_of, crate_call, debugged, guarded, init_of,
    init_value, inner_matcher_of, kind_named, kind_of, match_input_of, matcher_of, options_of,
    parse_as, raise, single_char, Compiled, Ecma, Held, Kind,
};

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

/// The crate's `Debug` text of a `quirks::UrlPatternInit`, from the Array
/// of its nine fields: `Native.quirks_init_debug(init)` (`src/quirks.rs:15`).
fn quirks_init_debug(ruby: &Ruby, init: RArray) -> Result<String, Error> {
    debugged(ruby, quirks_init_of(init))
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

/// The crate's `Debug` text of a `StringOrInit`, from the Array
/// `string_or_init_of` reads: `Native.quirks_string_or_init_debug(input)`
/// (`src/quirks.rs:38`).
fn quirks_string_or_init_debug(ruby: &Ruby, input: RArray) -> Result<String, Error> {
    debugged(ruby, string_or_init_of(ruby, input))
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

/// A `MatchInput` from the Array of its eight fields.
fn match_fields_of(parts: RArray) -> Result<MatchInput, Error> {
    Ok(MatchInput {
        protocol: parts.entry(0)?,
        username: parts.entry(1)?,
        password: parts.entry(2)?,
        hostname: parts.entry(3)?,
        port: parts.entry(4)?,
        pathname: parts.entry(5)?,
        search: parts.entry(6)?,
        hash: parts.entry(7)?,
    })
}

/// The crate's `Debug` text of a `MatchInput`, from the Array
/// `match_fields_of` reads: `Native.quirks_match_input_debug(input)`
/// (`src/quirks.rs:287`).
fn quirks_match_input_debug(ruby: &Ruby, input: RArray) -> Result<String, Error> {
    debugged(ruby, match_fields_of(input))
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

/// A `quirks::InnerMatcher` as the Array `[kind, a, b]`: `["Literal",
/// literal, nil]`, `["SingleCapture", filter, allow_empty]`, or `["RegExp",
/// regexp, nil]`.
fn quirks_inner_matcher_value(ruby: &Ruby, inner: &InnerMatcher) -> Value {
    match inner {
        InnerMatcher::Literal { literal } => ary![
            ruby;
            "Literal".into_value_with(ruby),
            literal.as_str().into_value_with(ruby),
            ruby.qnil().as_value()
        ],
        InnerMatcher::SingleCapture {
            filter,
            allow_empty,
        } => ary![
            ruby;
            "SingleCapture".into_value_with(ruby),
            filter.map(String::from).into_value_with(ruby),
            allow_empty.into_value_with(ruby)
        ],
        InnerMatcher::RegExp { regexp } => ary![
            ruby;
            "RegExp".into_value_with(ruby),
            regexp.as_str().into_value_with(ruby),
            ruby.qnil().as_value()
        ],
    }
    .as_value()
}

/// A `quirks::Matcher` as the Array `[prefix, suffix, inner]`.
fn quirks_matcher_value(ruby: &Ruby, matcher: &Matcher) -> Value {
    ary![
        ruby;
        matcher.prefix.as_str().into_value_with(ruby),
        matcher.suffix.as_str().into_value_with(ruby),
        quirks_inner_matcher_value(ruby, &matcher.inner)
    ]
    .as_value()
}

/// A `quirks::InnerMatcher` from the Array `quirks_inner_matcher_value`
/// writes.
fn quirks_inner_matcher_of(ruby: &Ruby, parts: RArray) -> Result<InnerMatcher, Error> {
    let kind: String = parts.entry(0)?;
    match kind.as_str() {
        "Literal" => Ok(InnerMatcher::Literal {
            literal: parts.entry(1)?,
        }),
        "SingleCapture" => Ok(InnerMatcher::SingleCapture {
            filter: parts
                .entry::<Option<String>>(1)?
                .map(|text| single_char(ruby, &text))
                .transpose()?,
            allow_empty: parts.entry(2)?,
        }),
        "RegExp" => Ok(InnerMatcher::RegExp {
            regexp: parts.entry(1)?,
        }),
        other => Err(argument_error(ruby, format!("unknown matcher {other}"))),
    }
}

/// A `quirks::Matcher` from the Array `quirks_matcher_value` writes.
fn quirks_matcher_of(ruby: &Ruby, parts: RArray) -> Result<Matcher, Error> {
    Ok(Matcher {
        prefix: parts.entry(0)?,
        suffix: parts.entry(1)?,
        inner: quirks_inner_matcher_of(ruby, parts.entry(2)?)?,
    })
}

/// A `UrlPatternComponent` from the Array `quirks_component_value` writes.
fn quirks_component_of(ruby: &Ruby, parts: RArray) -> Result<UrlPatternComponent, Error> {
    Ok(UrlPatternComponent {
        pattern_string: parts.entry(0)?,
        regexp_string: parts.entry(1)?,
        matcher: quirks_matcher_of(ruby, parts.entry(2)?)?,
        group_name_list: parts.entry(3)?,
    })
}

/// A `quirks::UrlPattern` from the Array `quirks_pattern_value` writes.
fn quirks_pattern_of(ruby: &Ruby, parts: RArray) -> Result<quirks::UrlPattern, Error> {
    let mut index = 0;
    let mut next = || {
        index += 1;
        quirks_component_of(ruby, parts.entry::<RArray>(index - 1)?)
    };
    Ok(quirks::UrlPattern {
        protocol: next()?,
        username: next()?,
        password: next()?,
        hostname: next()?,
        port: next()?,
        pathname: next()?,
        search: next()?,
        hash: next()?,
        has_regexp_groups: parts.entry(8)?,
    })
}

/// The crate's `Debug` text of a `quirks::InnerMatcher`, from the Array
/// `quirks_inner_matcher_of` reads: `Native.quirks_inner_matcher_debug`
/// (`src/quirks.rs:130`).
fn quirks_inner_matcher_debug(ruby: &Ruby, inner: RArray) -> Result<String, Error> {
    debugged(ruby, quirks_inner_matcher_of(ruby, inner))
}

/// The crate's `Debug` text of a `quirks::Matcher`, from the Array
/// `quirks_matcher_of` reads: `Native.quirks_matcher_debug` (`src/quirks.rs:121`).
fn quirks_matcher_debug(ruby: &Ruby, matcher: RArray) -> Result<String, Error> {
    debugged(ruby, quirks_matcher_of(ruby, matcher))
}

/// The crate's `Debug` text of a `UrlPatternComponent`, from the Array
/// `quirks_component_of` reads: `Native.quirks_component_debug`
/// (`src/quirks.rs:97`).
fn quirks_component_debug(ruby: &Ruby, component: RArray) -> Result<String, Error> {
    debugged(ruby, quirks_component_of(ruby, component))
}

/// The crate's `Debug` text of a `quirks::UrlPattern`, from the Array
/// `quirks_pattern_of` reads: `Native.quirks_pattern_debug` (`src/quirks.rs:83`).
fn quirks_pattern_debug(ruby: &Ruby, pattern: RArray) -> Result<String, Error> {
    debugged(ruby, quirks_pattern_of(ruby, pattern))
}

/// A `UrlPatternComponent` as the Array `[pattern_string, regexp_string,
/// matcher, group_name_list]`.
fn quirks_component_value(ruby: &Ruby, component: &UrlPatternComponent) -> Value {
    ary![
        ruby;
        component.pattern_string.as_str().into_value_with(ruby),
        component.regexp_string.as_str().into_value_with(ruby),
        quirks_matcher_value(ruby, &component.matcher),
        component.group_name_list.clone().into_value_with(ruby)
    ]
    .as_value()
}

/// The crate's `From` impl of `Q` for a value that `read` makes of
/// `parts`, written as `write` writes it. A caller's regular expression
/// answers `pattern_string` from Ruby, so what it raises leaves through
/// `crate_call`.
fn converted<T, Q: From<T>>(
    ruby: &Ruby,
    parts: RArray,
    read: fn(&Ruby, RArray) -> Result<T, Error>,
    write: fn(&Ruby, &Q) -> Value,
) -> Result<Value, Error> {
    let value = read(ruby, parts)?;
    let converted = crate_call(ruby, || Q::from(value))?;
    Ok(write(ruby, &converted))
}

/// `Native.quirks_inner_matcher_from(kind, inner)`: `quirks::InnerMatcher`'s
/// `From<matcher::InnerMatcher<R>>`, for the `R` that `kind` names.
fn inner_matcher_from(ruby: &Ruby, kind: RString, parts: RArray) -> Result<Value, Error> {
    let write = quirks_inner_matcher_value;
    match kind_named(ruby, kind)? {
        Kind::Regex => converted(ruby, parts, inner_matcher_of::<Regex>, write),
        Kind::EcmaRegexp => converted(ruby, parts, inner_matcher_of::<Ecma>, write),
        Kind::Caller(_) => converted(ruby, parts, inner_matcher_of::<Held>, write),
    }
}

/// `Native.quirks_matcher_from(kind, matcher)`: `quirks::Matcher`'s
/// `From<matcher::Matcher<R>>`, for the `R` that `kind` names.
fn matcher_from(ruby: &Ruby, kind: RString, parts: RArray) -> Result<Value, Error> {
    let write = quirks_matcher_value;
    match kind_named(ruby, kind)? {
        Kind::Regex => converted(ruby, parts, matcher_of::<Regex>, write),
        Kind::EcmaRegexp => converted(ruby, parts, matcher_of::<Ecma>, write),
        Kind::Caller(_) => converted(ruby, parts, matcher_of::<Held>, write),
    }
}

/// `Native.quirks_component_from(kind, component)`:
/// `UrlPatternComponent`'s `From<Component<R>>`, for the `R` that `kind`
/// names.
fn component_from(ruby: &Ruby, kind: RString, parts: RArray) -> Result<Value, Error> {
    let write = quirks_component_value;
    match kind_named(ruby, kind)? {
        Kind::Regex => converted(ruby, parts, component_of::<Regex>, write),
        Kind::EcmaRegexp => converted(ruby, parts, component_of::<Ecma>, write),
        Kind::Caller(_) => converted(ruby, parts, component_of::<Held>, write),
    }
}

/// A `quirks::UrlPattern` as the Array of its eight components, as
/// `quirks_component_value` writes each, and `has_regexp_groups`.
fn quirks_pattern_value(ruby: &Ruby, pattern: &quirks::UrlPattern) -> Value {
    let values = collect_array(
        ruby,
        [
            &pattern.protocol,
            &pattern.username,
            &pattern.password,
            &pattern.hostname,
            &pattern.port,
            &pattern.pathname,
            &pattern.search,
            &pattern.hash,
        ]
        .into_iter()
        .map(|component| quirks_component_value(ruby, component)),
    );
    // `push` fails only for a frozen Array, which this one is not.
    let _ = values.push(pattern.has_regexp_groups);
    values.as_value()
}

/// `Native.quirks_parse_pattern(regexp, init, syntax, ignore_case)`:
/// `quirks::parse_pattern::<R>` for the regular expression type `regexp`
/// names, answering the pattern as `quirks_pattern_value` writes it.
fn parse_pattern(
    ruby: &Ruby,
    regexp: Value,
    init: RArray,
    syntax: RString,
    ignore_case: bool,
) -> Result<Value, Error> {
    let init = init_of(ruby, init)?;
    let options = options_of(ruby, &syntax.to_string()?, ignore_case)?;
    let pattern = match kind_of(ruby, regexp)? {
        Kind::Regex => crate_call(ruby, || quirks::parse_pattern::<Regex>(init, options)),
        Kind::EcmaRegexp => crate_call(ruby, || quirks::parse_pattern::<Ecma>(init, options)),
        Kind::Caller(class) => caller::in_call(ruby, class, || {
            crate_call(ruby, || quirks::parse_pattern::<Held>(init, options))
        }),
    }?
    .map_err(|error| raise(ruby, &error))?;
    Ok(quirks_pattern_value(ruby, &pattern))
}

/// `Native.quirks_parse_pattern_as_lib(regexp, init, syntax, ignore_case)`:
/// `quirks::parse_pattern_as_lib::<R>` for the regular expression type
/// `regexp` names, answering `[pattern, components]` as `Native.parse`
/// does.
fn parse_pattern_as_lib(
    ruby: &Ruby,
    regexp: Value,
    init: RArray,
    syntax: RString,
    ignore_case: bool,
) -> Result<RArray, Error> {
    let input = (
        init_of(ruby, init)?,
        options_of(ruby, &syntax.to_string()?, ignore_case)?,
    );
    match kind_of(ruby, regexp)? {
        Kind::Regex => parse_as(ruby, input, quirks::parse_pattern_as_lib, Compiled::Regex),
        Kind::EcmaRegexp => parse_as(
            ruby,
            input,
            quirks::parse_pattern_as_lib,
            Compiled::EcmaRegexp,
        ),
        Kind::Caller(class) => caller::in_call(ruby, class, || {
            parse_as(ruby, input, quirks::parse_pattern_as_lib, Compiled::Caller)
        }),
    }
}

/// Defines the `quirks` functions on `native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("quirks_init_debug", function!(quirks_init_debug, 1))?;
    native.define_singleton_method(
        "quirks_string_or_init_debug",
        function!(quirks_string_or_init_debug, 1),
    )?;
    native.define_singleton_method(
        "quirks_match_input_debug",
        function!(quirks_match_input_debug, 1),
    )?;
    native.define_singleton_method(
        "quirks_inner_matcher_debug",
        function!(quirks_inner_matcher_debug, 1),
    )?;
    native.define_singleton_method("quirks_matcher_debug", function!(quirks_matcher_debug, 1))?;
    native.define_singleton_method(
        "quirks_component_debug",
        function!(quirks_component_debug, 1),
    )?;
    native.define_singleton_method("quirks_pattern_debug", function!(quirks_pattern_debug, 1))?;
    native.define_singleton_method(
        "quirks_process_construct_pattern_input",
        function!(process_construct_pattern_input, 2),
    )?;
    native.define_singleton_method(
        "quirks_process_match_input",
        function!(process_match_input, 2),
    )?;
    native.define_singleton_method("quirks_parse_match_input", function!(parse_match_input, 1))?;
    native.define_singleton_method(
        "quirks_inner_matcher_from",
        function!(inner_matcher_from, 2),
    )?;
    native.define_singleton_method("quirks_matcher_from", function!(matcher_from, 2))?;
    native.define_singleton_method("quirks_component_from", function!(component_from, 2))?;
    native.define_singleton_method("quirks_parse_pattern", function!(parse_pattern, 4))?;
    native.define_singleton_method(
        "quirks_parse_pattern_as_lib",
        function!(parse_pattern_as_lib, 4),
    )?;
    Ok(())
}
