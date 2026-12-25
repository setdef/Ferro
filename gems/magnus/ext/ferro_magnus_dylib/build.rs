// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Links the shared library so that every Ferro gem's extension can load it
//! beside ferro-magnus's extension (`gems/magnus/docs/contributors/design.md`,
//! "Where the library is found"). magnus calls Ruby's C API, which the
//! library leaves for the process to supply, as an extension does.

use std::env;

/// The library's name, as the loader knows it once the gem carries it, and
/// as each extension that links it records it.
const NAME: &str = "ferro_magnus_dylib";

fn main() {
    match env_var("CARGO_CFG_TARGET_OS").as_str() {
        "macos" => {
            link_arg("-Wl,-undefined,dynamic_lookup");
            link_arg(&format!("-Wl,-install_name,@rpath/lib{NAME}.dylib"));
        }
        // The linker resolves every symbol of a DLL as it links one, so the
        // library links Ruby's DLL, which rb-sys's build script reports to
        // the build script of each crate that depends on rb-sys
        // (`DEP_RB_LIB`, `DEP_RB_LIBDIR`).
        "windows" => {
            println!(
                "cargo:rustc-link-search=native={}",
                env_var("DEP_RB_LIBDIR")
            );
            println!("cargo:rustc-link-lib=dylib={}", env_var("DEP_RB_LIB"));
        }
        _ => link_arg(&format!("-Wl,-soname,lib{NAME}.so")),
    }
}

fn env_var(name: &str) -> String {
    println!("cargo:rerun-if-env-changed={name}");
    env::var(name).unwrap_or_else(|_| panic!("Cargo sets {name} for a build script"))
}

fn link_arg(argument: &str) {
    println!("cargo:rustc-link-arg={argument}");
}
