// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls the C library's `strlen`, as the libc in
//! libc's shared library declares it. It defines `FerroLibcDependent` with
//! the length of what it measured.

// rustc links a crate only where code refers to it, so referring to the
// dylib crates is what makes rustc take rb-sys and libc from the shared
// libraries.
use ferro_libc_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    // SAFETY: the string is a NUL-terminated C string, which strlen reads up
    // to its NUL (C17 7.24.6.3).
    let length = unsafe { libc::strlen(c"a b".as_ptr()) };
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroLibcDependent".as_ptr());
        rb_define_const(
            module,
            c"LENGTH".as_ptr(),
            LONG2NUM(length.try_into().unwrap_or(-1)),
        );
    }
}
