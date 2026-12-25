// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which calls rb-sys's own Rust code and, on a Ruby
//! newer than rb-sys's Rust stable API, its C fallbacks, so the extension
//! imports both from rb-sys's shared library by name. It defines
//! `FerroRbSysDependent` with what they answered.

// rustc links a crate only where the code names it, so naming the dylib
// crate is what makes rustc take rb-sys from the shared library.
use ferro_rb_sys_dylib as _;
use rb_sys::tracking_allocator::ManuallyTracked;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new_cstr, LONG2NUM, RSTRING_LEN};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let tracked = ManuallyTracked::new(0);
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroRbSysDependent".as_ptr());
        let text = rb_utf8_str_new_cstr(c"rb-sys".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(RSTRING_LEN(text)));
        rb_define_const(module, c"MEMSIZE_DELTA".as_ptr(), LONG2NUM(tracked.memsize_delta().try_into().unwrap_or(-1)));
    }
}
