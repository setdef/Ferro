// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! With `common-controls-v6` on Windows, links the library's manifest into the
//! test harness, so that Windows starts it: like the library, it imports
//! `TaskDialogIndirect`, which only version 6 of `ComCtl32` exports
//! (`ferro_rfd_dylib`'s `build.rs`).

fn main() {
    #[cfg(feature = "common-controls-v6")]
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        // The `.rc` names the manifest by its file name, which the resource
        // compiler looks for in the folder it runs in.
        let library = std::path::Path::new("../ferro_rfd_dylib");
        for file in ["common-controls-v6.rc", "common-controls-v6.manifest"] {
            println!("cargo:rerun-if-changed={}", library.join(file).display());
        }
        std::env::set_current_dir(library).expect("the library's folder is beside this one");
        if let Err(error) =
            embed_resource::compile_for_everything("common-controls-v6.rc", embed_resource::NONE)
                .manifest_required()
        {
            panic!("{error}");
        }
    }
    println!("cargo:rerun-if-changed=build.rs");
}
