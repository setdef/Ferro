// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Links the shared library so that every Ferro gem's extension can load it
//! beside ferro-rb_sys's extension and call everything rb-sys holds
//! (`gems/rb_sys/docs/contributors/design.md`, "Where the library is found",
//! "rb-sys's C fallbacks").

use std::env;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;

// The script uses none of these crates. The library's build asks for their
// features (Cargo.toml), and Cargo warns of a build dependency that no code
// names.
use libc as _;
use memchr as _;
use proc_macro2 as _;

/// The newest Ruby rb-sys 0.9.130 has a Rust implementation of its stable
/// API for (`src/stable_api/ruby_4_0.rs`). For a newer Ruby it compiles its
/// C fallbacks instead (`build/stable_api_config.rs:66-79, :114-121`), which
/// is when they need exporting.
const NEWEST_RUST_STABLE_API: &str = "DEP_RB_VERSION_GT_4_0";

/// The library's name, as the loader knows it once the gem carries it, and
/// as each extension that links it records it.
const NAME: &str = "ferro_rb_sys_dylib";

fn main() {
    println!("cargo:rerun-if-changed=fallbacks.txt");
    let fallbacks = fallbacks_compiled().then(fallback_names);
    match env_var("CARGO_CFG_TARGET_OS").as_str() {
        "macos" => link_macos(fallbacks.is_some()),
        "windows" => link_windows(fallbacks.as_deref().unwrap_or_default()),
        _ => link_linux(fallbacks.is_some()),
    }
}

fn env_var(name: &str) -> String {
    println!("cargo:rerun-if-env-changed={name}");
    env::var(name).unwrap_or_else(|_| panic!("Cargo sets {name} for a build script"))
}

/// Whether rb-sys compiled its C fallbacks into this build: for a Ruby
/// newer than its Rust implementations, and for any engine but MRI
/// (`DEP_RB_ENGINE`).
fn fallbacks_compiled() -> bool {
    let newer = env::var(NEWEST_RUST_STABLE_API).is_ok_and(|value| value == "true");
    let engine = env::var("DEP_RB_ENGINE").unwrap_or_default();
    newer || (!engine.is_empty() && engine != "mri")
}

/// The fallbacks' names, from `fallbacks.txt`.
fn fallback_names() -> Vec<String> {
    include_str!("fallbacks.txt")
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !line.starts_with('#'))
        .map(str::to_owned)
        .collect()
}

/// rustc writes a dylib's export list from its Rust symbols alone, so the
/// fallbacks stay local unless the linker is told to export them too.
/// `-undefined dynamic_lookup` leaves Ruby's C API for the process to
/// supply, as every extension on macOS does.
fn link_macos(fallbacks: bool) {
    link_arg("-Wl,-undefined,dynamic_lookup");
    link_arg(&format!("-Wl,-install_name,@rpath/lib{NAME}.dylib"));
    if fallbacks {
        link_arg("-Wl,-exported_symbol,_impl_*");
    }
}

/// The soname is what an extension that links the library records, and
/// what the loader matches the library ferro-rb_sys loaded against. A
/// second version script names the fallbacks global beside rustc's own.
/// GNU ld refuses a second version script ("anonymous version tag cannot
/// be combined with other version tags"), and LLD takes it, so the library
/// links with the LLD that ships with rustc, through rustc's `gcc-ld`
/// folder, where the target's default linker would be GNU ld, or with the
/// LLD on `PATH` where ferro-std's toolchain says so.
fn link_linux(fallbacks: bool) {
    link_arg(&format!("-Wl,-soname,lib{NAME}.so"));
    if !fallbacks {
        return;
    }
    let script = PathBuf::from(env_var("OUT_DIR")).join("fallbacks.map");
    fs::write(&script, "{ global: impl_*; };\n").expect("OUT_DIR is writable");
    link_arg(&format!("-Wl,--version-script={}", script.display()));
    link_arg("-fuse-ld=lld");
    if !system_lld() {
        link_arg(&format!(
            "-B{}",
            gcc_ld(&env_var("RUSTC"), &env_var("HOST")).display()
        ));
    }
}

/// Whether ferro-std's toolchain says to link with the LLD on `PATH`, not
/// the one rustc ships (`FerroStdToolchain#target_flags`).
fn system_lld() -> bool {
    env::var_os("CARGO_CFG_FERRO_SYSTEM_LLD").is_some()
}

/// The folder of rustc's `ld.lld` wrapper, which `-fuse-ld=lld` finds.
fn gcc_ld(rustc: &str, host: &str) -> PathBuf {
    let output = Command::new(rustc)
        .args(["--print", "sysroot"])
        .output()
        .unwrap_or_else(|error| panic!("{rustc} --print sysroot did not run: {error}"));
    assert!(output.status.success(), "{rustc} --print sysroot failed");
    let sysroot = String::from_utf8(output.stdout).expect("a sysroot prints as UTF-8");
    Path::new(sysroot.trim())
        .join("lib/rustlib")
        .join(host)
        .join("bin/gcc-ld")
}

/// The linker resolves every symbol of a DLL as it links one, so the
/// library links Ruby's DLL, which rb-sys's build script reports
/// (`DEP_RB_LIB`, `DEP_RB_LIBDIR`); `rb_sys` hands it to the extension's
/// crate alone. LLD's MinGW driver exports each fallback it is given by
/// name.
fn link_windows(fallbacks: &[String]) {
    println!(
        "cargo:rustc-link-search=native={}",
        env_var("DEP_RB_LIBDIR")
    );
    println!("cargo:rustc-link-lib=dylib={}", env_var("DEP_RB_LIB"));
    for name in fallbacks {
        link_arg(&format!("-Wl,-Xlink=-export:{name}"));
    }
}

fn link_arg(argument: &str) {
    println!("cargo:rustc-link-arg={argument}");
}
