// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Gives the shared library its install name, which an extension that links
//! it records, and by which dyld matches the library ferro-block2 loaded
//! (`gems/block2/docs/contributors/design.md`, "Where the library is
//! found"). The library builds on macOS alone.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rustc-link-arg=-Wl,-install_name,@rpath/libferro_block2_dylib.dylib");
}
