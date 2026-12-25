// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the shared library the name that an extension which links it
//! records, and that the loader matches the library
//! ferro-percent_encoding loaded against
//! (`gems/percent_encoding/docs/contributors/design.md`, "Where the
//! library is found"). The library calls Ruby's C API through magnus to
//! wrap a set, and leaves it for the process to supply, as an extension
//! does.

use std::env;

/// The library's name, as the loader knows it once the gem carries it.
const NAME: &str = "ferro_percent_encoding_dylib";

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
