// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which runs code from Rust's standard library, so the
//! extension imports that library by name.

use std::hint::black_box;

/// What Ruby calls once it has loaded the extension.
#[unsafe(no_mangle)]
pub extern "C" fn Init_dependent() {
    let words = black_box(vec![String::from("std")]);
    black_box(words.concat());
}

/// The ABI version of the Ruby the test builds for, which a Ruby that is
/// not a release checks before it calls `Init_dependent`: the number after
/// the `+` of `RbConfig::CONFIG["ruby_version"]`, which the test passes in
/// `FERRO_STD_RUBY_ABI` (Ruby 4.1.0 `include/ruby/internal/abi.h`).
#[unsafe(no_mangle)]
pub extern "C" fn ruby_abi_version() -> u64 {
    option_env!("FERRO_STD_RUBY_ABI").map_or(0, |abi| abi.parse().unwrap_or(0))
}
