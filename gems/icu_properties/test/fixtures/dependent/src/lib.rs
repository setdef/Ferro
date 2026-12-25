// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which looks up the property `Alphabetic` by its
//! `ECMAScript` name, so the extension has `icu_properties`'s shared library
//! read the data compiled into it. It defines `FerroIcuPropertiesDependent`
//! with the number of characters of `a1b` that have the property.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc reads a crate only where code refers to it, so referring to the dylib
// crates is what makes rustc take rb-sys, icu_properties, and each crate
// below it from the shared libraries.
use ferro_icu_collections_dylib as _;
use ferro_icu_locale_core_dylib as _;
use ferro_icu_properties_data_dylib as _;
use ferro_icu_properties_dylib as _;
use ferro_icu_provider_dylib as _;
use ferro_litemap_dylib as _;
use ferro_potential_utf_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_stable_deref_trait_dylib as _;
use ferro_tinystr_dylib as _;
use ferro_utf8_iter_dylib as _;
use ferro_writeable_dylib as _;
use ferro_yoke_dylib as _;
use ferro_zerofrom_dylib as _;
use ferro_zerotrie_dylib as _;
use ferro_zerovec_dylib as _;
use icu_properties::CodePointSetData;
use rb_sys::{rb_define_const, rb_define_module, ruby_abi_version, LONG2NUM};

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
    let letters = CodePointSetData::new_for_ecma262(black_box(b"Alphabetic"))
        .map_or(0, |alphabetic| "a1b".chars().filter(|&ch| alphabetic.contains(ch)).count());
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, and each name is a NUL-terminated C string
    // (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroIcuPropertiesDependent".as_ptr());
        rb_define_const(module, c"LETTERS".as_ptr(), LONG2NUM(letters.try_into().unwrap_or(-1)));
    }
}
