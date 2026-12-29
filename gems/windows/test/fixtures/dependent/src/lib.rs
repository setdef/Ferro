// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it. On Windows it reads an XML document with the windows in
//! the gem's shared library, and defines `FerroWindowsDependent` with the
//! document's text. Elsewhere it says it has no windows.

use std::hint::black_box;
use std::os::raw::c_ulonglong;

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys and windows from the shared
// libraries.
#[cfg(windows)]
use ferro_windows_dylib as _;
use ferro_rb_sys_dylib as _;
use rb_sys::{rb_define_const, rb_define_module, rb_utf8_str_new, ruby_abi_version};

/// The text of a document that the Windows Runtime's `XmlDocument` reads.
/// Its methods are compiled into windows' library, so this code imports them
/// from there.
#[cfg(windows)]
fn answer() -> String {
    use windows::core::HSTRING;
    use windows::Data::Xml::Dom::XmlDocument;

    XmlDocument::new()
        .and_then(|document| {
            document.LoadXml(&HSTRING::from("<gem>ferro</gem>"))?;
            document.InnerText()
        })
        .map_or_else(|error| error.message(), |text| text.to_string_lossy())
}

#[cfg(not(windows))]
fn answer() -> String {
    String::from("no windows")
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
        let module = rb_define_module(c"FerroWindowsDependent".as_ptr());
        let string = rb_utf8_str_new(answer.as_ptr().cast(), answer.len().try_into().unwrap_or(0));
        rb_define_const(module, c"ANSWER".as_ptr(), string);
    }
}
