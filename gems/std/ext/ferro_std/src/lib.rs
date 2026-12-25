// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The native half of ferro-std.
//!
//! rustc links this extension with Rust's standard library as a shared
//! library (`-C prefer-dynamic`, which `extconf.rb` passes), so the
//! system's loader loads that library when Ruby loads the extension. Every
//! other Ferro gem whose extension rustc linked the same way then finds
//! the library already loaded, by its name, and uses this copy
//! (`gems/std/docs/contributors/design.md`).
//!
//! The extension defines `Ferro::Std::Native`, a private module, and
//! nothing in it yet: the gem binds std's items as other gems come to
//! need them.

use magnus::{prelude::*, Error, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    ruby.define_module("Ferro")?
        .define_module("Std")?
        .define_module("Native")?;
    Ok(())
}
