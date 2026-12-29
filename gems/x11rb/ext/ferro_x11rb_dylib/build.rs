// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the shared library its soname, which an extension that links it
//! records, and by which Linux's loader matches the library
//! ferro-x11rb loaded
//! (`gems/x11rb/docs/contributors/design.md`, "Where the library is
//! found"). The library builds on Linux alone.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rustc-link-arg=-Wl,-soname,libferro_x11rb_dylib.so");
}
