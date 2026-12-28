// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 OR MIT

//! On macOS, binds every symbol as Ruby loads the extension, so that a
//! name one of the shared libraries it links doesn't export is a
//! `LoadError` there, rather than a crash at the first call
//! (`gems/rb_sys/docs/contributors/design.md`, "A gem that uses
//! ferro-rb_sys"). The libraries are the other gems', which
//! `ferro/global_hotkey` loads before the extension, so the extension needs
//! no run-time search path of its own.

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
    }
}
