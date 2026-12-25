// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which writes the message of a `CodePointTrie` error, so
//! the extension has `icu_collections`'s shared library write the text. It
//! defines `FerroIcuCollectionsDependent` with that text.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, icu_collections, and the crates
// below it from the shared libraries.
use ferro_icu_collections_dylib as _;
use ferro_potential_utf_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_utf8_iter_dylib as _;
use ferro_writeable_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerovec_dylib as _;
use icu_collections::codepointtrie::CodePointTrieError;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    // Ruby 4.1.0-preview1 looks ruby_abi_version up through the extension's
    // handle, and rb-sys's library defines it. On Linux the extension
    // depends on that library only where it refers to one of its symbols
    // (gems/rb_sys/docs/contributors/design.md, "How the libraries are
    // linked").
    black_box(rb_sys::ruby_abi_version as extern "C" fn() -> c_ulonglong);
    let text = black_box(CodePointTrieError::EmptyDataVector).to_string();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code"). The
    // pointer and length are those of a live UTF-8 str, which Ruby copies.
    unsafe {
        let module = rb_define_module(c"FerroIcuCollectionsDependent".as_ptr());
        let string = rb_utf8_str_new(text.as_ptr().cast(), text.len().try_into().unwrap_or(0));
        rb_define_const(module, c"MESSAGE".as_ptr(), string);
    }
}
