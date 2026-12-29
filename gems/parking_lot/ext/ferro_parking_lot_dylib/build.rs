// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the shared library its soname on Linux, which an extension that
//! links it records, and by which the loader matches the library
//! ferro-parking_lot loaded
//! (`gems/parking_lot/docs/contributors/design.md`, "Where the library is
//! found"). Windows matches a DLL by its file name.

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("linux") {
        println!("cargo:rustc-link-arg=-Wl,-soname,libferro_parking_lot_dylib.so");
    }
}
