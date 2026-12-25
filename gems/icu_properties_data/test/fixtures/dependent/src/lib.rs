// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which takes the Unicode version of
//! `icu_properties_data`'s data from the crate's `unicode_tag!` macro. It
//! defines `FerroIcuPropertiesDataDependent` with that version.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc reads a crate only where code refers to it, so referring to the dylib
// crates is what makes rustc take rb-sys and icu_properties_data from the
// shared libraries.
use ferro_icu_properties_data_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    // Ruby 4.1.0-preview1 looks ruby_abi_version up through the extension's
    // handle, and rb-sys's library defines it. On Linux the extension
    // depends on that library only where it refers to one of its symbols
    // (gems/rb_sys/docs/contributors/design.md, "How the libraries are
    // linked").
    black_box(ruby_abi_version as extern "C" fn() -> c_ulonglong);
    let version = icu_properties_data::unicode_tag!();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, each name is a NUL-terminated C string, and
    // the pointer and length are those of a static UTF-8 str, which Ruby
    // copies (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroIcuPropertiesDataDependent".as_ptr());
        let value = rb_utf8_str_new(version.as_ptr().cast(), version.len().try_into().unwrap_or(0));
        rb_define_const(module, c"UNICODE_VERSION".as_ptr(), value);
    }
}
