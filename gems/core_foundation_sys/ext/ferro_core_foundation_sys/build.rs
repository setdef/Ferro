// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the extension a run-time search path of its own folder, where the
//! gem carries `core-foundation-sys`'s shared library, so dyld finds the
//! library there when Ruby loads the extension
//! (`gems/core_foundation_sys/docs/contributors/design.md`, "Where the
//! library is found"). It also binds every symbol as Ruby loads the
//! extension, so that a name one of the shared libraries it links doesn't
//! export is a `LoadError` there, rather than a crash at the first call
//! (`gems/rb_sys/docs/contributors/design.md`, "A gem that uses
//! ferro-rb_sys"). The extension builds on macOS alone, so both arguments are
//! for its linker.

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,@loader_path");
    println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
}
