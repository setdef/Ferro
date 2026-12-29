// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it. It takes `cfg_if!` from the cfg-if in cfg-if's shared
//! library, and defines `FerroCfgIfDependent` with a length the macro's
//! choice gives.

// rustc links a crate only where code refers to it, so referring to the
// dylib crates is what makes rustc take rb-sys and cfg-if from the shared
// libraries.
use ferro_cfg_if_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};

cfg_if::cfg_if! {
    if #[cfg(any(unix, windows))] {
        const WORD: &str = "cfg";
    } else {
        const WORD: &str = "";
    }
}

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroCfgIfDependent".as_ptr());
        rb_define_const(
            module,
            c"LENGTH".as_ptr(),
            LONG2NUM(WORD.len().try_into().unwrap_or(-1)),
        );
    }
}
