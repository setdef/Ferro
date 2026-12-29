// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! On macOS, binds every symbol as Ruby loads the extension, so that a name
//! one of the shared libraries it links doesn't export is a `LoadError`
//! there, rather than a crash at the first call
//! (`gems/rb_sys/docs/contributors/design.md`, "A gem that uses
//! ferro-rb_sys").

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
    }
}
