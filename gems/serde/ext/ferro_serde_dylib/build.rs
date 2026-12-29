// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the shared library the name that an extension which links it
//! records, and that the loader matches the library
//! ferro-`serde` loaded against
//! (`gems/serde/docs/contributors/design.md`, "Where the
//! library is found").

/// The library's name, as the loader knows it once the gem carries it.
const NAME: &str = "ferro_serde_dylib";

// The script doesn't use syn. The library's build asks for its features
// (Cargo.toml), and Cargo warns of a build dependency that no code names.
use syn as _;

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => println!("cargo:rustc-link-arg=-Wl,-install_name,@rpath/lib{NAME}.dylib"),
        Ok("windows") => {}
        _ => println!("cargo:rustc-link-arg=-Wl,-soname,lib{NAME}.so"),
    }
}
