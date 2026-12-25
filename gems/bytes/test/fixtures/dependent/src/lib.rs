// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls bytes's code, so the extension imports it
//! from bytes's shared library by name. It defines `FerroBytesDependent`
//! with what bytes answered.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and bytes from the shared
// libraries.
use bytes::BytesMut;
use ferro_bytes_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let tail = BytesMut::zeroed(6).split_off(2);
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroBytesDependent".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(tail.len().try_into().unwrap_or(-1)));
    }
}
