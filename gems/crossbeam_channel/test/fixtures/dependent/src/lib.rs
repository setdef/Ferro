// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it,
//! which sends through a channel and waits on an `after` channel, with code the
//! extension imports from the shared libraries by name. It defines
//! `FerroCrossbeamChannelDependent` with what it got.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and crossbeam_channel from the shared
// libraries.
use ferro_crossbeam_channel_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};
use std::time::Duration;
use ferro_crossbeam_utils_dylib as _;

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
    let (sender, receiver) = crossbeam_channel::unbounded();
    let sent = sender.send(black_box(7)).is_ok();
    let number = receiver.recv().unwrap_or(0);
    let waited = crossbeam_channel::after(Duration::ZERO).recv().is_ok();
    let answers = format!("{number} {}", sent && waited);
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, each name is a NUL-terminated C string, and
    // the pointer and length are those of a live UTF-8 str, which Ruby
    // copies (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroCrossbeamChannelDependent".as_ptr());
        let string = rb_utf8_str_new(
            answers.as_ptr().cast(),
            answers.len().try_into().unwrap_or(0),
        );
        rb_define_const(module, c"ANSWERS".as_ptr(), string);
    }
}
