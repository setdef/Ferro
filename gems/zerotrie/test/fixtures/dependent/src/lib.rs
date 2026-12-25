// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which formats one of zerotrie's errors, so the extension
//! calls code that zerotrie's shared library holds. It defines
//! `FerroZerotrieDependent` with the length of the error's text.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, zerotrie, and the crates below it
// from the shared libraries.
use ferro_litemap_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerotrie_dylib as _;
use ferro_zerovec_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};
use zerotrie::ZeroTrieBuildError;

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let length = std::hint::black_box(ZeroTrieBuildError::MixedCase)
        .to_string()
        .len();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroZerotrieDependent".as_ptr());
        rb_define_const(
            module,
            c"LENGTH".as_ptr(),
            LONG2NUM(length.try_into().unwrap_or(-1)),
        );
    }
}
