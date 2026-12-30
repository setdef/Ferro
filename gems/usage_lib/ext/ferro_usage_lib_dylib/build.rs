// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Gives the shared library the name that an extension which links it
//! records, and that the loader matches the library ferro-usage_lib
//! loaded against (`gems/usage_lib/docs/contributors/design.md`, "Where
//! the library is found"). The library calls Ruby's C API through magnus,
//! and leaves it for the process to supply, as an extension does.
//!
//! On Linux it links with the LLD that rustc ships. rustc puts the shared
//! libraries of regex and the other crates usage-lib shares ahead of
//! usage-lib on the linker's command line, and GNU ld, told `--as-needed`,
//! records a library only for a symbol that something before it needs. So it
//! left them out, and their symbols were found only because Ruby opens every
//! extension with `RTLD_GLOBAL`, which it doesn't where `Ruby::Box` is on
//! (Ruby's `dln.c`, `dln_open`). LLD records a library wherever it stands.

use std::env;
use std::path::Path;
use std::process::Command;

/// The library's name, as the loader knows it once the gem carries it.
const NAME: &str = "ferro_usage_lib_dylib";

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
        _ => {
            link_arg(&format!("-Wl,-soname,lib{NAME}.so"));
            link_arg("-fuse-ld=lld");
            if !system_lld() {
                link_arg(&format!("-B{}", gcc_ld()));
            }
        }
    }
}

/// Whether ferro-std's toolchain says to link with the LLD on `PATH`, not
/// the one rustc ships (`FerroStdToolchain#target_flags`).
fn system_lld() -> bool {
    env::var_os("CARGO_CFG_FERRO_SYSTEM_LLD").is_some()
}

/// The folder of rustc's `ld.lld` wrapper, which `-fuse-ld=lld` finds.
fn gcc_ld() -> String {
    let rustc = env_var("RUSTC");
    let output = Command::new(&rustc)
        .args(["--print", "sysroot"])
        .output()
        .unwrap_or_else(|error| panic!("{rustc} --print sysroot did not run: {error}"));
    assert!(output.status.success(), "{rustc} --print sysroot failed");
    let sysroot = String::from_utf8(output.stdout).expect("a sysroot prints as UTF-8");
    Path::new(sysroot.trim())
        .join("lib/rustlib")
        .join(env_var("HOST"))
        .join("bin/gcc-ld")
        .display()
        .to_string()
}

fn env_var(name: &str) -> String {
    println!("cargo:rerun-if-env-changed={name}");
    env::var(name).unwrap_or_else(|_| panic!("Cargo sets {name} for a build script"))
}

fn link_arg(argument: &str) {
    println!("cargo:rustc-link-arg={argument}");
}
