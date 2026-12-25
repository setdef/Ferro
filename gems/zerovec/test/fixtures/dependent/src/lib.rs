// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which asks zerovec to read one byte as `u16`s, so the
//! extension has zerovec's shared library write the `UleError`'s message. It
//! defines `FerroZerovecDependent` with that message's length in bytes.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, zerovec, yoke, zerofrom, and
// stable_deref_trait from the shared libraries.
use ferro_rb_sys_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerovec_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};
use zerovec::ZeroSlice;

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let message = ZeroSlice::<u16>::parse_bytes(std::hint::black_box(&[0]))
        .err()
        .map(|error| error.to_string())
        .unwrap_or_default();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroZerovecDependent".as_ptr());
        rb_define_const(module, c"LENGTH".as_ptr(), LONG2NUM(message.len().try_into().unwrap_or(-1)));
    }
}
