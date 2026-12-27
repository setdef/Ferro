// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroUrlDependent` with magnus's code.
//! Its functions take and make url's `Url` as the Ruby object ferro-url's
//! library wraps, and call url's code, so the extension imports both from the
//! shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_url_dylib::NativeUrl;
use magnus::{function, prelude::*, typed_data::Obj, Error, Ruby};
use url::Url;

/// `https://b\u{fc}cher.example/` as url writes it, with url's code, which
/// the library holds.
fn ascii() -> String {
    Url::parse("https://b\u{fc}cher.example/").map_or_else(|_| String::new(), Into::into)
}

/// A `Url` this extension made, as a Ruby object ferro-url takes.
fn parse(ruby: &Ruby) -> Result<Obj<NativeUrl>, Error> {
    Url::parse("https://example.com/made")
        .map(|url| ruby.obj_wrap(NativeUrl::new(url)))
        .map_err(|error| Error::new(ruby.exception_arg_error(), error.to_string()))
}

/// The path of a `Url`, read from the `Url` ferro-url holds.
fn path(url: &NativeUrl) -> String {
    url.lock().path().to_owned()
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroUrlDependent")?;
    module.const_set("ASCII", ascii())?;
    module.define_singleton_method("parse", function!(parse, 0))?;
    module.define_singleton_method("path", function!(path, 1))?;
    Ok(())
}
