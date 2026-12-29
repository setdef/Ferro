// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! With `common-controls-v6` on Windows, links the extension's manifest into
//! the test harness, so that Windows starts it: like the extension, it
//! imports `TaskDialogIndirect`, which only version 6 of `ComCtl32` exports
//! (`ferro_rfd`'s `build.rs`).

fn main() {
    #[cfg(feature = "common-controls-v6")]
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        // The `.rc` names the manifest by its file name, which the resource
        // compiler looks for in the folder it runs in.
        let extension = std::path::Path::new("../ferro_rfd");
        for file in ["common-controls-v6.rc", "common-controls-v6.manifest"] {
            println!("cargo:rerun-if-changed={}", extension.join(file).display());
        }
        std::env::set_current_dir(extension).expect("the extension's folder is beside this one");
        if let Err(error) =
            embed_resource::compile_for_everything("common-controls-v6.rc", embed_resource::NONE)
                .manifest_required()
        {
            panic!("{error}");
        }
    }
    println!("cargo:rerun-if-changed=build.rs");
}
