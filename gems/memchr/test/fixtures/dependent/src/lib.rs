// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Unlicense

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls code of `memchr`'s, so the extension
//! imports it from `memchr`'s shared library by name. It defines
//! `FerroMemchrDependent` with where the crate finds text in other text.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and memchr from the shared
// libraries.
use ferro_rb_sys_dylib as _;
use ferro_memchr_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};
use memchr::memmem;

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
    // The next match of a FindIter is compiled into memchr's library, so
    // this code imports it from there.
    let answers = memmem::find_iter(black_box(b"abcabc"), black_box("bc"))
        .map(|position| position.to_string())
        .collect::<Vec<_>>()
        .join(" ");
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, each name is a NUL-terminated C string, and
    // the pointer and length are those of a live UTF-8 str, which Ruby
    // copies (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroMemchrDependent".as_ptr());
        let string = rb_utf8_str_new(
            answers.as_ptr().cast(),
            answers.len().try_into().unwrap_or(0),
        );
        rb_define_const(module, c"ANSWERS".as_ptr(), string);
    }
}
