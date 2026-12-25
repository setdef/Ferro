// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which makes a yoke with no cart, so the extension reads
//! the static that stands for `None` from yoke's shared library. It defines
//! `FerroYokeDependent` with whether the yoke has a cart.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, yoke, zerofrom, and
// stable_deref_trait from the shared libraries.
use ferro_rb_sys_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, LONG2NUM};
use yoke::Yoke;

/// What Ruby calls once it has loaded the extension.
#[allow(non_snake_case)]
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let owned = Yoke::<&'static str, Option<&'static ()>>::new_owned(std::hint::black_box("yoke"));
    let none = std::hint::black_box(owned.convert_cart_into_option_pointer())
        .backing_cart()
        .is_none();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroYokeDependent".as_ptr());
        rb_define_const(module, c"NONE".as_ptr(), LONG2NUM(i64::from(none).try_into().unwrap_or(-1)));
    }
}
