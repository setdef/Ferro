// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-percent_encoding.
//!
//! rustc links this extension with percent-encoding's shared library,
//! `ferro_percent_encoding_dylib`, with rb-sys's, which ferro-rb_sys
//! carries, and with Rust's standard library as shared libraries, so the
//! system's loader loads percent-encoding's library, from beside the
//! extension, when Ruby loads it. Every other Ferro gem whose extension
//! rustc linked the same way then finds the library already loaded, by its
//! name, and uses this copy
//! (`gems/percent_encoding/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::PercentEncoding::Native`, a private
//! module, and nothing in it yet: the gem's items are still to be bound.
//! It calls Ruby's C API through rb-sys.

use std::fmt::{self, Display};
use std::hint::black_box;
use std::os::raw::c_ulonglong;

use ferro_percent_encoding_dylib::percent_encoding::PercentEncode;
use ferro_rb_sys_dylib::rb_sys::{self, rb_define_module, rb_define_module_under};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case, unsafe_code)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_ferro_percent_encoding() {
    // The linker makes the extension depend on a library only where the
    // extension refers to one of its symbols: rustc links with
    // --as-needed on Linux, and a Windows DLL imports only what it refers
    // to. So the extension refers to a function of percent-encoding's
    // that is neither generic nor marked inline, PercentEncode's Display,
    // which the library defines, so that loading the extension loads the
    // library. It refers to rb-sys's ruby_abi_version too, which Ruby
    // looks up through the extension's handle on a Ruby that isn't a
    // release (gems/rb_sys/docs/contributors/design.md, "How the
    // libraries are linked").
    black_box(
        <PercentEncode<'static> as Display>::fmt
            as fn(&PercentEncode<'static>, &mut fmt::Formatter<'_>) -> fmt::Result,
    );
    black_box(rb_sys::ruby_abi_version as extern "C" fn() -> c_ulonglong);
    // SAFETY: Ruby calls Init_ferro_percent_encoding as it loads the
    // extension, on the thread that holds the GVL, as it calls every
    // extension's initializing function, which defines modules with these
    // calls (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code"
    // and "Class and Module Definition"). Each name is a NUL-terminated C
    // string that lives for the whole program. rb_define_module raises
    // TypeError when Ferro is a class; the raise leaves this frame by
    // longjmp, and the frame holds no value with a destructor for the jump
    // to skip.
    unsafe {
        let ferro = rb_define_module(c"Ferro".as_ptr());
        let gem = rb_define_module_under(ferro, c"PercentEncoding".as_ptr());
        rb_define_module_under(gem, c"Native".as_ptr());
    }
}
