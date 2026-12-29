// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Links the extension so that it records each shared library it uses.
//!
//! On macOS it also binds every symbol as Ruby loads the extension, so that a
//! name one of those libraries doesn't export is a `LoadError` there, rather
//! than a crash at the first call (`gems/rb_sys/docs/contributors/design.md`,
//! "A gem that uses ferro-rb_sys").
//!
//! On Linux it links with the LLD that rustc ships. rustc puts the shared
//! libraries of the crates notify-rust uses ahead of notify-rust on the linker's
//! command line, and GNU ld, told `--as-needed`, records a library only for a
//! symbol that something before it needs. So it would leave them out, and the
//! extension would find their symbols only because Ruby opens every extension
//! with `RTLD_GLOBAL`, which it doesn't where `Ruby::Box` is on (Ruby's
//! `dln.c`, `dln_open`). LLD records a library wherever it stands.

use std::env;
use std::path::Path;
use std::process::Command;

fn main() {
    match env_var("CARGO_CFG_TARGET_OS").as_str() {
        "macos" => link_arg("-Wl,-bind_at_load"),
        "windows" => {}
        _ => {
            link_arg("-fuse-ld=lld");
            link_arg(&format!("-B{}", gcc_ld()));
        }
    }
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
    println!("cargo:rustc-link-arg-cdylib={argument}");
}
