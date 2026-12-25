// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which makes a `LiteMap`. It defines
//! `FerroLitemapDependent` with the map's length.

// rustc reads a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and litemap from the shared
// libraries.
use ferro_litemap_dylib as _;
use ferro_rb_sys_dylib as _;
use litemap::LiteMap;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let store: &[(i32, ())] = std::hint::black_box(&[(1, ())]);
    let length = LiteMap::from_sorted_store_unchecked(store).len();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroLitemapDependent".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(length.try_into().unwrap_or(-1)));
    }
}
