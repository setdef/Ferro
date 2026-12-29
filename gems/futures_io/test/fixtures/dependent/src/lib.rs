// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which on Linux and macOS calls code of `futures-io`'s,
//! so the extension imports it from `futures-io`'s shared library by name.
//! It defines `FerroFuturesIoDependent` with how many bytes it read, or,
//! elsewhere, with what it says without `futures-io`.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and futures-io from the shared
// libraries.
#[cfg(any(target_os = "linux", target_os = "macos"))]
use ferro_futures_io_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};

/// How many bytes a byte slice gives as `AsyncRead`, by a function that is
/// compiled into `futures-io`'s library, so this code imports it from there.
#[cfg(any(target_os = "linux", target_os = "macos"))]
fn answer() -> String {
    use futures_io::AsyncRead;
    use std::pin::Pin;
    use std::task::{Context, Poll, Waker};

    let mut source: &[u8] = black_box(b"ferro");
    let mut buffer = [0; 8];
    let mut context = Context::from_waker(Waker::noop());
    match Pin::new(&mut source).poll_read(&mut context, &mut buffer) {
        Poll::Ready(Ok(read)) => read.to_string(),
        other => format!("{other:?}"),
    }
}

#[cfg(not(any(target_os = "linux", target_os = "macos")))]
fn answer() -> String {
    String::from("no futures-io")
}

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
    let answer = answer();
    // SAFETY: Ruby calls Init_dependent as it loads the extension, on the
    // thread that holds the GVL, each name is a NUL-terminated C string, and
    // the pointer and length are those of a live UTF-8 str, which Ruby
    // copies (Ruby 4.1.0-preview1's doc/extension.rdoc, "Write the C Code").
    unsafe {
        let module = rb_define_module(c"FerroFuturesIoDependent".as_ptr());
        let string = rb_utf8_str_new(answer.as_ptr().cast(), answer.len().try_into().unwrap_or(0));
        rb_define_const(module, c"ANSWER".as_ptr(), string);
    }
}
