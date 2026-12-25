// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Links the fixture as rb_sys's Makefile links a gem's extension: on macOS
//! Ruby's C API comes from the process, and on Windows from Ruby's DLL,
//! which rb-sys's build script reports (`DEP_RB_LIB`, `DEP_RB_LIBDIR`). On macOS it also
//! binds every symbol when Ruby loads it, so that a name rb-sys's shared
//! library doesn't export is a `LoadError` there, rather than a crash at
//! the first call: `-undefined dynamic_lookup` has the linker bind the
//! rest lazily (gems/rb_sys/docs/contributors/design.md, "A gem that uses
//! ferro-rb_sys").

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            println!("cargo:rustc-link-arg-cdylib=-Wl,-undefined,dynamic_lookup");
            println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
        }
        Ok("windows") => {
            let var = |name: &str| std::env::var(name).unwrap_or_else(|_| panic!("rb-sys sets {name}"));
            println!("cargo:rustc-link-search=native={}", var("DEP_RB_LIBDIR"));
            println!("cargo:rustc-link-lib=dylib={}", var("DEP_RB_LIB"));
        }
        _ => {}
    }
}
