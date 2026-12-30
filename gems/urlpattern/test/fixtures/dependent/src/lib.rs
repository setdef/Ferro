// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroUrlpatternDependent` with magnus's
//! code. Its functions take and make the Ruby objects ferro-urlpattern's
//! library wraps, and call urlpattern's code, so the extension imports both
//! from the shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, magnus, and serde from the shared
// libraries.
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_serde_dylib as _;
use ferro_urlpattern_dylib::ecma::Ecma;
use ferro_urlpattern_dylib::pattern::{NativePattern, Shared};
use magnus::{function, prelude::*, typed_data::Obj, Error, Ruby};
use urlpattern::regexp::RegExp;
use urlpattern::{UrlPattern, UrlPatternInit, UrlPatternOptions};

/// The init whose pathname is `pathname` and whose other fields are `None`.
fn init_of(pathname: &str) -> UrlPatternInit {
    UrlPatternInit {
        pathname: Some(pathname.to_owned()),
        ..UrlPatternInit::default()
    }
}

/// A `Quirks::EcmaRegexp` this extension made, as a Ruby object
/// ferro-urlpattern takes.
fn ecma(ruby: &Ruby, pattern: String) -> Result<Obj<Ecma>, Error> {
    Ecma::parse(&pattern, "u", false)
        .map(|regexp| ruby.obj_wrap(regexp))
        .map_err(|()| Error::new(ruby.exception_arg_error(), "no regular expression"))
}

/// The pattern string of a `Quirks::EcmaRegexp`, read from the value
/// ferro-urlpattern holds.
fn pattern_string(regexp: &Ecma) -> String {
    regexp.pattern_string().to_owned()
}

/// A compiled pattern this extension made, as the Ruby object
/// ferro-urlpattern takes.
fn parse(ruby: &Ruby, pathname: String) -> Result<Obj<NativePattern>, Error> {
    UrlPattern::parse(init_of(&pathname), UrlPatternOptions::default())
        .map(|pattern| {
            ruby.obj_wrap(NativePattern {
                compiled: Shared::Regex(pattern),
            })
        })
        .map_err(|error| Error::new(ruby.exception_arg_error(), error.to_string()))
}

/// The pathname's pattern string of a compiled pattern, read from the pattern
/// ferro-urlpattern holds.
fn pathname(pattern: &NativePattern) -> String {
    match &pattern.compiled {
        Shared::Regex(pattern) => pattern.pathname.pattern_string.clone(),
        Shared::EcmaRegexp(pattern) => pattern.pathname.pattern_string.clone(),
    }
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroUrlpatternDependent")?;
    module.define_singleton_method("ecma", function!(ecma, 1))?;
    module.define_singleton_method("pattern_string", function!(pattern_string, 1))?;
    module.define_singleton_method("parse", function!(parse, 1))?;
    module.define_singleton_method("pathname", function!(pathname, 1))?;
    Ok(())
}
