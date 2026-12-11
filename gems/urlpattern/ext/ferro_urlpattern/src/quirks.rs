// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The functions of urlpattern's `quirks` module (urlpattern 0.6.0
//! `src/quirks.rs`), on `Ferro::Urlpattern::Native` as the rest of the
//! extension's are. Its values cross as plain Arrays: a `quirks`
//! `UrlPatternInit` as its nine fields, the base URL as the crate's own
//! text, and a `StringOrInit` as its variant's name and its value.

use std::borrow::Cow;

use magnus::{function, prelude::*, Error, RArray, RModule, RString, Ruby, Value};
use urlpattern::quirks::{self, StringOrInit, UrlPatternInit};

use super::{argument_error, guarded, init_value, raise};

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

/// Defines the `quirks` functions on `native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "quirks_process_construct_pattern_input",
        function!(process_construct_pattern_input, 2),
    )?;
    Ok(())
}
