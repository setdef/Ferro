// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Gives the shared library the name that an extension which links it
//! records, and that the loader matches the library ferro-rfd loaded against
//! (`gems/rfd/docs/contributors/design.md`, "Where the library is found").
//! The library calls Ruby's C API through magnus, and leaves it for the
//! process to supply, as an extension does.
//!
//! On Linux it links with the LLD that rustup's toolchain has, so that it
//! records each shared library it imports from, where GNU ld leaves some out
//! (`gems/std/docs/contributors/design.md`, "The linker on Linux"). A
//! toolchain without one links with the C compiler's linker, as an extension
//! does there.
//!
//! With `common-controls-v6` on Windows, links the manifest rfd asks its
//! application for (rfd `src/lib.rs:88-98`) into the library, so its import
//! of `TaskDialogIndirect` binds to version 6 of `ComCtl32` when Windows
//! loads it (`gems/rfd/docs/contributors/design.md`, "`common-controls-v6`").
//! Windows reads a DLL's manifest from resource 2 and an executable's from
//! resource 1, and the `.rc` lists the manifest as both: the library is a
//! DLL, and `ferro_rfd_core`'s test harness, which links the same resources,
//! is an executable.

use std::env;
use std::path::{Path, PathBuf};
use std::process::Command;

/// The library's name, as the loader knows it once the gem carries it.
const NAME: &str = "ferro_rfd_dylib";

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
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
            #[cfg(feature = "common-controls-v6")]
            link_manifest();
        }
        _ => {
            link_arg(&format!("-Wl,-soname,lib{NAME}.so"));
            if system_lld() {
                link_arg("-fuse-ld=lld");
            } else if let Some(folder) = gcc_ld() {
                link_arg("-fuse-ld=lld");
                link_arg(&format!("-B{}", folder.display()));
            }
        }
    }
}

/// Links the manifest. A build that cannot compile the resource fails here,
/// in embed-resource's words, rather than build a library that `ruby.exe`
/// cannot load.
#[cfg(feature = "common-controls-v6")]
fn link_manifest() {
    println!("cargo:rerun-if-changed=common-controls-v6.rc");
    println!("cargo:rerun-if-changed=common-controls-v6.manifest");
    if let Err(error) =
        embed_resource::compile_for_everything("common-controls-v6.rc", embed_resource::NONE)
            .manifest_required()
    {
        panic!("{error}");
    }
}

/// Whether ferro-std's toolchain says to link with the LLD on `PATH`, not
/// the one rustc ships (`FerroStdToolchain#target_flags`).
fn system_lld() -> bool {
    env::var_os("CARGO_CFG_FERRO_SYSTEM_LLD").is_some()
}

/// The folder of the toolchain's `ld.lld`, which `-fuse-ld=lld` finds, or
/// `None` where the toolchain has none, as a distribution's may not.
fn gcc_ld() -> Option<PathBuf> {
    let rustc = env_var("RUSTC");
    let output = Command::new(&rustc)
        .args(["--print", "sysroot"])
        .output()
        .unwrap_or_else(|error| panic!("{rustc} --print sysroot did not run: {error}"));
    assert!(output.status.success(), "{rustc} --print sysroot failed");
    let sysroot = String::from_utf8(output.stdout).expect("a sysroot prints as UTF-8");
    let folder = Path::new(sysroot.trim())
        .join("lib/rustlib")
        .join(env_var("HOST"))
        .join("bin/gcc-ld");
    folder.join("ld.lld").is_file().then_some(folder)
}

fn env_var(name: &str) -> String {
    println!("cargo:rerun-if-env-changed={name}");
    env::var(name).unwrap_or_else(|_| panic!("Cargo sets {name} for a build script"))
}

fn link_arg(argument: &str) {
    println!("cargo:rustc-link-arg={argument}");
}
