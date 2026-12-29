// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which makes an `Either`, from the either in either's
//! shared library. It defines `FerroEitherDependent` with the length of
//! the text the `Either` holds.

use std::hint::black_box;

// rustc links a crate only where code refers to it, so referring to the
// dylib crates is what makes rustc take rb-sys and either from the shared
// libraries.
use either::Either;
use ferro_either_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let text: Either<&str, u8> = black_box(Either::Left("a b"));
    let length = text.either(str::len, usize::from);
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroEitherDependent".as_ptr());
        rb_define_const(
            module,
            c"LENGTH".as_ptr(),
            LONG2NUM(length.try_into().unwrap_or(-1)),
        );
    }
}
