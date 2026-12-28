// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The two expressions of usage-lib 7.6.0's `spec_flag!` that can panic
//! (`src/macros.rs:57-58`). The rest of each macro is the builder calls
//! Ruby makes. An input on which either panics is refused first, as the
//! error rule of `translation.md` has it, with `ArgumentError` and the
//! text of the panic, which a test drives for each refusal.

use ferro_usage_lib_core::macros::{long_of, short_of};
use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

/// The `ArgumentError` that refuses an input with the panic's text.
fn refusal(ruby: &Ruby, text: String) -> Error {
    Error::new(ruby.exception_arg_error(), text)
}

/// `Native.macro_short`.
fn macro_short(ruby: &Ruby, text: RString) -> Result<String, Error> {
    short_of(&text.to_string()?)
        .map(String::from)
        .map_err(|panic| refusal(ruby, panic))
}

/// `Native.macro_long`.
fn macro_long(ruby: &Ruby, text: RString) -> Result<String, Error> {
    long_of(&text.to_string()?)
        .map(str::to_owned)
        .map_err(|panic| refusal(ruby, panic))
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("macro_short", function!(macro_short, 1))?;
    native.define_singleton_method("macro_long", function!(macro_long, 1))?;
    Ok(())
}
