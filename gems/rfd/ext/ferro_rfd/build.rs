// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! On macOS, binds every symbol as Ruby loads the extension, so that a name
//! one of the shared libraries it links doesn't export is a `LoadError`
//! there, rather than a crash at the first call
//! (`gems/rb_sys/docs/contributors/design.md`, "A gem that uses
//! ferro-rb_sys").
//!
//! With `common-controls-v6` on Windows, links the manifest rfd asks its
//! application for (rfd `src/lib.rs:88-98`) into the extension, so its
//! import of `TaskDialogIndirect` binds to version 6 of `ComCtl32` when
//! Ruby loads it (`gems/rfd/docs/contributors/design.md`,
//! "`common-controls-v6`"). Windows reads a DLL's manifest
//! from resource 2 and an executable's from resource 1, and the `.rc`
//! lists the manifest as both: the extension is a DLL, and
//! `ferro_rfd_core`'s test harness, which links the same resources, is an
//! executable.

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    match std::env::var("CARGO_CFG_TARGET_OS").as_deref() {
        Ok("macos") => {
            println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,@loader_path");
            println!("cargo:rustc-link-arg-cdylib=-Wl,-bind_at_load");
        }
        Ok("windows") => {}
        _ => println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,$ORIGIN"),
    }
    #[cfg(feature = "common-controls-v6")]
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        // Naming any file stops Cargo from rescanning the package, and
        // embed-resource names none, so each file the resource is made
        // from is named here.
        println!("cargo:rerun-if-changed=common-controls-v6.rc");
        println!("cargo:rerun-if-changed=common-controls-v6.manifest");
        // A build that cannot compile the resource fails here, in
        // embed-resource's words, rather than build an extension that
        // ruby.exe cannot load.
        if let Err(error) =
            embed_resource::compile_for_everything("common-controls-v6.rc", embed_resource::NONE)
                .manifest_required()
        {
            panic!("{error}");
        }
    }
}
