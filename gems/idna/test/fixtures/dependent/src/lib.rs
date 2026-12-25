// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroIdnaDependent` with magnus's code.
//! Its functions take and make idna's `AsciiDenyList` as the Ruby object
//! ferro-idna's library wraps, and call idna's code, so the extension
//! imports both from the shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_idna_dylib::DenyList;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use idna::uts46::AsciiDenyList;
use magnus::{function, prelude::*, typed_data::Obj, Error, Ruby};

/// `bücher.example` converted to ASCII by idna's code, which the library
/// holds.
fn ascii() -> String {
    idna::domain_to_ascii("bücher.example").unwrap_or_default()
}

/// idna's `STD3` deny list, made by this extension as a frozen Ruby deny
/// list, as ferro-idna makes each one.
fn std3(ruby: &Ruby) -> Obj<DenyList> {
    let list = ruby.obj_wrap(DenyList(AsciiDenyList::STD3));
    list.freeze();
    list
}

/// Whether `list` is idna's `URL` deny list, by the crate's `PartialEq`.
fn url(list: &DenyList) -> bool {
    list.0 == AsciiDenyList::URL
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroIdnaDependent")?;
    module.const_set("ASCII", ascii())?;
    module.define_singleton_method("std3", function!(std3, 0))?;
    module.define_singleton_method("url?", function!(url, 1))?;
    Ok(())
}
