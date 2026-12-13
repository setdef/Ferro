// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! ferro-runtime's extension: loading it loads the shared library, and it
//! names the rustc that built the library.

use magnus::{prelude::*, Error, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let runtime = ruby.define_module("Ferro")?.define_module("Runtime")?;
    let rustc = ruby.str_new(ferro_runtime_core::RUSTC);
    rustc.freeze();
    runtime.const_set("RUSTC", rustc)
}
