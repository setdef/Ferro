// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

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
