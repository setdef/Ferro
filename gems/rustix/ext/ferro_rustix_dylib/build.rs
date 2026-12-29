// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT

//! Gives the shared library its soname, which an extension that links it
//! records, and by which Linux's loader matches the library
//! ferro-rustix loaded
//! (`gems/rustix/docs/contributors/design.md`, "Where the library is
//! found"). The library builds on Linux alone.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rustc-link-arg=-Wl,-soname,libferro_rustix_dylib.so");
}
