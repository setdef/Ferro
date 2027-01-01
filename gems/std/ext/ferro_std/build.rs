// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the extension a run-time search path of its own folder, where the
//! gem carries Rust's standard library, so the system's loader finds the
//! library there when Ruby loads the extension. Windows has no such path;
//! there `lib/ferro/std.rb` loads the library from the folder first
//! (gems/std/docs/contributors/design.md, "Where the library is found").

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,@loader_path"),
        Ok("windows") => {}
        _ => println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,$ORIGIN"),
    }
}
