// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! idna's deprecated `Config` and `Idna` (idna 1.1.0 `src/deprecated.rs`).
//!
//! `Config`'s fields are private, so Ruby holds its four flags and each
//! function here rebuilds the value through idna's own setters. The crate marks both types `#[deprecated]`, and binding them is
//! the point, so this module allows the lint.
#![allow(deprecated)]

use ferro_idna_core::deprecated::{config, Flags, IDNA_2008};
use ferro_idna_dylib::idna;
use ferro_magnus_dylib::magnus::{Error, Ruby};
use idna::{Config, Idna};

use crate::{errors, guarded};

/// `Config::use_idna_2008_rules(value)` (`src/deprecated.rs:204-214`),
/// which changes nothing and panics for `true`; `true` is refused first
/// with `ArgumentError` and idna's message
/// (`docs/contributors/design/translation.md`, the error rule).
pub fn config_use_idna_2008_rules(ruby: &Ruby, value: bool) -> Result<(), Error> {
    if value {
        return Err(Error::new(ruby.exception_arg_error(), IDNA_2008));
    }
    guarded(ruby, move || {
        let _ = Config::default().use_idna_2008_rules(value);
        Ok(())
    })
}

/// `Config::to_ascii(domain)` (`src/deprecated.rs:234-239`).
pub fn config_to_ascii(ruby: &Ruby, flags: Flags, domain: String) -> Result<String, Error> {
    guarded(ruby, move || {
        config(flags)
            .to_ascii(&domain)
            .map_err(|error| errors(ruby, &error))
    })
}

/// `Config::to_unicode(domain)` (`src/deprecated.rs:241-247`): the text,
/// and whether idna found no error.
pub fn config_to_unicode(
    ruby: &Ruby,
    flags: Flags,
    domain: String,
) -> Result<(String, bool), Error> {
    guarded(ruby, move || {
        let (text, result) = config(flags).to_unicode(&domain);
        Ok((text, result.is_ok()))
    })
}

/// `Idna::new(config).to_ascii(domain, &mut out)` (`src/deprecated.rs:76-106`),
/// with `out` starting as Ruby's String: what idna appended to it, and
/// whether it succeeded. When idna rewrites the domain, it checks the DNS
/// length, when its Config asks, against all of `out`, and on that failure
/// the appended text stays. When the domain passes through unchanged, idna
/// checks the domain alone and appends nothing on failure. Ruby appends
/// the text, so `out` keeps its encoding.
pub fn idna_to_ascii(
    ruby: &Ruby,
    flags: Flags,
    domain: String,
    out: String,
) -> Result<(String, bool), Error> {
    guarded(ruby, move || {
        let mut out = out;
        let start = out.len();
        let result = Idna::new(config(flags)).to_ascii(&domain, &mut out);
        Ok((out.split_off(start), result.is_ok()))
    })
}

/// `Idna::new(config).to_unicode(domain, &mut out)`
/// (`src/deprecated.rs:108-128`): what idna appended to the String, and
/// whether it succeeded.
pub fn idna_to_unicode(
    ruby: &Ruby,
    flags: Flags,
    domain: String,
    out: String,
) -> Result<(String, bool), Error> {
    guarded(ruby, move || {
        let mut out = out;
        let start = out.len();
        let result = Idna::new(config(flags)).to_unicode(&domain, &mut out);
        Ok((out.split_off(start), result.is_ok()))
    })
}
