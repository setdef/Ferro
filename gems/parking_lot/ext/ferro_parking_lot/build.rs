// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Gives the extension a run-time search path of its own folder, where
//! the gem carries `parking_lot`'s shared library, so Linux's loader
//! finds the library there when Ruby loads the extension. Windows has no
//! such path; there `lib/ferro/parking_lot.rb` has ferro-std load the
//! library first (`gems/parking_lot/docs/contributors/design.md`, "Where
//! the library is found").

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_CFG_TARGET_OS");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("linux") {
        println!("cargo:rustc-link-arg-cdylib=-Wl,-rpath,$ORIGIN");
    }
}
