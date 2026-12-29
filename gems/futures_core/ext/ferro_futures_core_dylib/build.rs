// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the shared library the name that an extension which links it
//! records, and that the loader matches the library ferro-futures_core loaded
//! against (`gems/futures_core/docs/contributors/design.md`, "Where the library
//! is found").

/// The library's name, as the loader knows it once the gem carries it.
const NAME: &str = "ferro_futures_core_dylib";

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg=-Wl,-install_name,@rpath/lib{NAME}.dylib");
    } else {
        println!("cargo:rustc-link-arg=-Wl,-soname,lib{NAME}.so");
    }
}
