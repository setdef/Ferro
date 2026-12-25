// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroPercentEncodingDependent` with
//! magnus's code. Its functions take and make percent-encoding's
//! `AsciiSet` as the Ruby object ferro-percent_encoding's library wraps,
//! and call percent-encoding's code, so the extension imports both from
//! the shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_percent_encoding_dylib::NativeAsciiSet;
use ferro_rb_sys_dylib as _;
use magnus::{function, prelude::*, typed_data::Obj, Error, Ruby};
use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};

/// The length of "a b" percent encoded with `NON_ALPHANUMERIC`, worked out
/// by percent-encoding's code.
fn length() -> usize {
    utf8_percent_encode("a b", NON_ALPHANUMERIC)
        .to_string()
        .len()
}

/// `set` with `byte` added, as percent-encoding's `AsciiSet::add` answers
/// it, made by this extension as a frozen Ruby `AsciiSet`, as
/// ferro-percent_encoding makes each one. A byte past ASCII panics in the
/// crate, so the tests pass only ASCII.
fn add(ruby: &Ruby, set: &NativeAsciiSet, byte: u8) -> Obj<NativeAsciiSet> {
    let added = ruby.obj_wrap(NativeAsciiSet::new(set.set().add(byte)));
    added.freeze();
    added
}

/// Whether `set` is percent-encoding's `NON_ALPHANUMERIC`, by the crate's
/// `PartialEq`.
fn non_alphanumeric(set: &NativeAsciiSet) -> bool {
    set.set() == NON_ALPHANUMERIC
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroPercentEncodingDependent")?;
    module.const_set("LENGTH", length())?;
    module.define_singleton_method("add", function!(add, 2))?;
    module.define_singleton_method("non_alphanumeric?", function!(non_alphanumeric, 1))?;
    Ok(())
}
