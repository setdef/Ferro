// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Links the extension as every extension that links ferro-runtime's shared
//! library is linked: extconf.rb builds it with `cargo build`, so `rb_sys`
//! passes it none of the arguments of Ruby's own C compiler
//! (gems/runtime/docs/contributors/design.md, "How Cargo is run"). The
//! library and Rust's standard library are already loaded when the
//! extension loads, since `lib/ferro/url.rb` requires ferro-runtime first,
//! and each system's loader answers the extension's request for them with
//! the loaded ones.

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("macos") {
        // Ruby's C API comes from the process, as for every extension on
        // macOS.
        println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
    }
}
