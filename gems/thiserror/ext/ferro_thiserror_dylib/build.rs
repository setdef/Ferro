// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! On macOS, gives the shared library the name that each extension linked
//! against it records, and that the loader matches the library
//! ferro-thiserror loaded against. The linkers of Linux and Windows record no
//! dependency on a library with no code to import
//! (`gems/thiserror/docs/contributors/design.md`, "Where the library is
//! found").

/// The library's name, as the loader knows it once the gem carries it.
const NAME: &str = "ferro_thiserror_dylib";

// The script doesn't use syn. The library's build asks for its features
// (Cargo.toml), and Cargo warns of a build dependency that no code names.
use syn as _;

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        println!("cargo:rustc-link-arg=-Wl,-install_name,@rpath/lib{NAME}.dylib");
    }
}
