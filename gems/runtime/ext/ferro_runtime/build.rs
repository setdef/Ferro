// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Links the extension so that the loader finds the shared libraries the
//! gem carries in the extension's own folder. On Windows the gem's Ruby
//! adds the folder to the DLL search instead (lib/ferro/runtime.rb).

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            // Ruby's C API comes from the process, as for every extension
            // on macOS.
            println!("cargo:rustc-link-arg=-Wl,-undefined,dynamic_lookup");
            println!("cargo:rustc-link-arg=-Wl,-rpath,@loader_path");
        }
        Ok("windows") => {}
        _ => println!("cargo:rustc-link-arg=-Wl,-rpath,$ORIGIN"),
    }
}
