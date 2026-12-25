// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls writeable's code, so the extension
//! imports it from writeable's shared library by name. It defines
//! `FerroWriteableDependent` with what writeable answered.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and writeable from the
// shared libraries.
use ferro_rb_sys_dylib as _;
use ferro_writeable_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};
use writeable::Writeable;

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let length = std::hint::black_box(-12345_i128).writeable_length_hint().capacity();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroWriteableDependent".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(length.try_into().unwrap_or(-1)));
    }
}
