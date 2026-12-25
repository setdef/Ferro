// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-rb_sys.
//!
//! rustc links this extension with rb-sys's shared library,
//! `ferro_rb_sys_dylib`, and Rust's standard library as shared libraries,
//! so the system's loader loads rb-sys's library, from beside the
//! extension, when Ruby loads it. Every other Ferro gem whose extension
//! rustc linked the same way then finds the library already loaded, by its
//! name, and uses this copy (`gems/rb_sys/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::RbSys::Native`, a private module, and
//! nothing in it yet: the gem binds rb-sys's items as other gems come to
//! need them. It calls Ruby's C API through rb-sys, since magnus, which
//! the other gems call it through, is a crate of its own gem.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

use ferro_rb_sys_dylib::rb_sys::{self, rb_define_module, rb_define_module_under};

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case, unsafe_code)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_ferro_rb_sys() {
    // On a Ruby that isn't a release, Ruby looks up ruby_abi_version through
    // the extension's handle before it calls this function (Ruby
    // 4.1.0-preview1's dln.c, dln_load_and_init), which finds it in the
    // extension or in a library the extension depends on, and rb-sys
    // defines it in the shared library. The linker makes the extension
    // depend on a library only where the extension refers to one of its
    // symbols: rustc links with --as-needed on Linux, and a Windows DLL
    // imports only what it refers to. So the extension refers to it here.
    black_box(rb_sys::ruby_abi_version as extern "C" fn() -> c_ulonglong);
    // SAFETY: Ruby calls Init_ferro_rb_sys as it loads the extension, on
    // the thread that holds the GVL, as it calls every extension's
    // initializing function, which defines modules with these calls (Ruby
    // 4.1.0-preview1's doc/extension.rdoc, "Write the C Code" and "Class
    // and Module Definition"). Each name is a NUL-terminated C string that
    // lives for the whole program. rb_define_module raises TypeError when
    // Ferro is a class; the raise leaves this frame by longjmp, and the
    // frame holds no value with a destructor for the jump to skip.
    unsafe {
        let ferro = rb_define_module(c"Ferro".as_ptr());
        let gem = rb_define_module_under(ferro, c"RbSys".as_ptr());
        rb_define_module_under(gem, c"Native".as_ptr());
    }
}
