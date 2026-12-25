// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The extension `test/test_sharing.rb` builds. Ruby calls
//! `Init_dependent` when it loads it, which defines `FerroMagnusDependent`
//! with magnus's code, so the extension imports that code from magnus's
//! shared library by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use magnus::{Error, Module, Ruby};

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroMagnusDependent")?;
    module.const_set("GREETING", ruby.str_new("shared"))?;
    Ok(())
}
