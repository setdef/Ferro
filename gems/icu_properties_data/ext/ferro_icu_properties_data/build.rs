// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Unicode-3.0

//! On macOS, gives the extension a run-time search path of its own folder,
//! where the gem carries `icu_properties_data`'s shared library, which the
//! extension records there and on no other system
//! (`gems/icu_properties_data/docs/contributors/design.md`, "Where the
//! library is found"). It also binds every symbol as Ruby loads the
//! extension, so that a name one of the shared libraries it links doesn't
//! export is a `LoadError` there, rather than a crash at the first call
//! (`gems/rb_sys/docs/contributors/design.md`, "A gem that uses
//! ferro-rb_sys").

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,@loader_path");
        println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
    }
}
