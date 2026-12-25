// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls percent-encoding's code, so the extension
//! imports it from percent-encoding's shared library by name. It defines
//! `FerroPercentEncodingDependent` with what percent-encoding answered.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and percent-encoding from the
// shared libraries.
use ferro_percent_encoding_dylib as _;
use ferro_rb_sys_dylib as _;
use percent_encoding::{utf8_percent_encode, NON_ALPHANUMERIC};
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let encoded = utf8_percent_encode("a b", NON_ALPHANUMERIC).to_string();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroPercentEncodingDependent".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(encoded.len().try_into().unwrap_or(-1)));
    }
}
