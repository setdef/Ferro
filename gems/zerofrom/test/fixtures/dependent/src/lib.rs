// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which converts a `&str` with zerofrom's `ZeroFrom`, code
//! the extension compiles from the zerofrom in zerofrom's shared library. It
//! defines `FerroZerofromDependent` with the length of what it got.

// rustc links a crate only where code refers to it, so referring to the
// dylib crates is what makes rustc take rb-sys and zerofrom from the shared
// libraries.
use ferro_rb_sys_dylib as _;
use ferro_zerofrom_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};
use zerofrom::ZeroFrom;

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let converted = <&str as ZeroFrom<str>>::zero_from("a b");
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroZerofromDependent".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(converted.len().try_into().unwrap_or(-1)));
    }
}
