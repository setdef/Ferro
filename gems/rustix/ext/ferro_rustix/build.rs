// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT

//! Gives the extension a run-time search path of its own folder, where the
//! gem carries rustix's shared library, so Linux's loader finds the
//! library there when Ruby loads the extension
//! (`gems/rustix/docs/contributors/design.md`, "Where the library is
//! found"). The extension builds on Linux alone.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,$ORIGIN");
}
