// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which on Linux calls code of `x11rb`'s, so the
//! extension imports it from `x11rb`'s shared library by name. It defines
//! `FerroX11rbDependent` with what `x11rb` says of one of its errors, or,
//! on every other system, with what it says without `x11rb`.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and x11rb from the shared
// libraries.
#[cfg(target_os = "linux")]
use ferro_bitflags_dylib as _;
#[cfg(target_os = "linux")]
use ferro_rustix_dylib as _;
#[cfg(target_os = "linux")]
use ferro_x11rb_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};

/// What `x11rb` says of an unsupported extension, by the `Display` of
/// `ConnectionError`, which is compiled into `x11rb`'s library, so this code
/// imports it from there.
#[cfg(target_os = "linux")]
fn answer() -> String {
    x11rb::errors::ConnectionError::UnsupportedExtension.to_string()
}

#[cfg(not(target_os = "linux"))]
fn answer() -> String {
    String::from("no x11rb")
}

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
    let answer = answer();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, each name is a NUL-terminated C string, and
    // the pointer and length are those of a live UTF-8 str, which Ruby
    // copies (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroX11rbDependent".as_ptr());
        let string = rb_utf8_str_new(answer.as_ptr().cast(), answer.len().try_into().unwrap_or(0));
        rb_define_const(module, c"ANSWER".as_ptr(), string);
    }
}
