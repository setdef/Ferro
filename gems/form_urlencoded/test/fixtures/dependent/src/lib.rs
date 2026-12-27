// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroFormUrlencodedDependent` with
//! magnus's code, and calls `form_urlencoded`'s and percent-encoding's, so
//! the extension imports them from their shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take each crate from its shared library.
use ferro_bytes_dylib as _;
use ferro_form_urlencoded_core::iter::Owned;
use ferro_form_urlencoded_dylib::NativeParse;
use ferro_magnus_dylib as _;
use ferro_percent_encoding_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, Error, Ruby};
use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroFormUrlencodedDependent")?;
    // "a b&c" as form_urlencoded's byte serializer writes it, worked out by
    // form_urlencoded's code.
    let serialized = form_urlencoded::byte_serialize(b"a b&c").collect::<String>();
    module.const_set("SERIALIZED", serialized)?;
    // "a b" percent encoded with NON_ALPHANUMERIC, by percent-encoding's.
    let encoded = utf8_percent_encode("a b", NON_ALPHANUMERIC).to_string();
    module.const_set("ENCODED", encoded)?;
    module.define_singleton_method("first_name", function!(first_name, 1))?;
    module.define_singleton_method("parse", function!(parse, 0))?;
    Ok(())
}

/// The first name of a `Parse` ferro-form_urlencoded made.
fn first_name(parse: &NativeParse) -> Option<String> {
    parse.lock().clone().next_pair().map(|(name, _)| name)
}

/// A `Parse` over `made=1`, for ferro-form_urlencoded to read.
fn parse() -> NativeParse {
    let parse = Owned::parse(b"made=1".to_vec()).expect("form_urlencoded reads a query");
    NativeParse::new(parse)
}
