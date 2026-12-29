// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Zlib OR Apache-2.0 OR MIT

//! Gives the shared library its install name, which an extension that links
//! it records, and by which dyld matches the library
//! ferro-objc2_uniform_type_identifiers loaded
//! (`gems/objc2_uniform_type_identifiers/docs/contributors/design.md`, "Where
//! the library is found"). The library builds on macOS alone.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rustc-link-arg=-Wl,-install_name,@rpath/libferro_objc2_uniform_type_identifiers_dylib.dylib");
}
