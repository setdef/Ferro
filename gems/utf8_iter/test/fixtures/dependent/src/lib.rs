// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls code of `utf8_iter`'s and of
//! `utf_types`', so the extension imports both from `utf8_iter`'s shared
//! library by name. It defines `FerroUtf8IterDependent` with the errors the
//! two crates give.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and utf8_iter from the
// shared libraries.
use ferro_rb_sys_dylib as _;
use ferro_utf8_iter_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version, VALUE};
use utf8_iter::ErrorReportingUtf8Chars;
use utf_types::utf8::Ascii;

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
    let byte = black_box(0xFF);
    let message = |error: Option<String>| error.unwrap_or_default();
    let char_error = message(
        ErrorReportingUtf8Chars::new(&[byte])
            .next()
            .and_then(Result::err)
            .map(|error| error.to_string()),
    );
    let byte_error = message(Ascii::try_new(byte).err().map(|error| error.to_string()));
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroUtf8IterDependent".as_ptr());
        rb_define_const(module, c"CHAR_ERROR".as_ptr(), string(&char_error));
        rb_define_const(module, c"BYTE_ERROR".as_ptr(), string(&byte_error));
    }
}

/// A new Ruby String of `text`.
///
/// # Safety
///
/// The caller holds the GVL.
unsafe fn string(text: &str) -> VALUE {
    // SAFETY: the caller holds the GVL, and the pointer and length are
    // those of a live UTF-8 str, which Ruby copies.
    unsafe { rb_utf8_str_new(text.as_ptr().cast(), text.len().try_into().unwrap_or(0)) }
}
