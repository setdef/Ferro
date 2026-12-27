// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: (MIT OR Apache-2.0) AND Unicode-3.0

//! Gives the extension a run-time search path of its own folder, where
//! the gem carries `unicode_ident`'s shared library, so the system's
//! loader finds the library there when Ruby loads the extension. Windows
//! has no such path; there `lib/ferro/unicode_ident.rb` adds the
//! folder to the DLL search
//! (`gems/unicode_ident/docs/contributors/design.md`, "Where the
//! library is found"). On macOS it also binds every symbol as Ruby loads
//! the extension, so that a name one of the shared libraries it links
//! doesn't export is a `LoadError` there, rather than a crash at the
//! first call
//! (`gems/rb_sys/docs/contributors/design.md`, "A gem that uses
//! ferro-rb_sys").

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,@loader_path");
            println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
        }
        Ok("windows") => {}
        _ => println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,$ORIGIN"),
    }
}
