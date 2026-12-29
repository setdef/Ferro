// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the shared library its install name, which an extension that links
//! it records, and by which dyld matches the library
//! ferro-core_foundation_sys loaded
//! (`gems/core_foundation_sys/docs/contributors/design.md`, "Where the
//! library is found"). The library builds on macOS alone.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!(
        "cargo:rustc-link-arg=-Wl,-install_name,@rpath/libferro_core_foundation_sys_dylib.dylib"
    );
}
