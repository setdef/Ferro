// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! std's `Error::description` for time's error types
//! (`docs/contributors/design/translation.md`, the row for std's `Error`).
//!
//! time implements `core::error::Error` for eleven types
//! (`src/error/*.rs`), and none of the impls writes `description`, so each
//! answers std's default text. Ruby asks for it by the Rust type its error
//! class stands for, and this asks a value of that type time itself made,
//! since most of the types' fields are `pub(crate)` or `#[non_exhaustive]`
//! and no other crate can build one, as `error_debug.rs` notes. A value
//! that time returns for a call that fails is the crate's own.

use magnus::{function, prelude::*, Error, RModule, RString, Ruby};

use crate::failure::Failure;
use crate::guarded;
use crate::memory;
pub use ferro_time_core::error_description::*;

/// `Native.error_description`: std's `Error::description` for the time
/// error type named `name`, from a value time made. An unknown name raises
/// `ArgumentError`.
fn error_description(ruby: &Ruby, name: RString) -> Result<RString, Error> {
    let name = memory::owned_text(ruby, name)?;
    let text = guarded(ruby, || {
        let value = value(&name)
            .ok_or_else(|| Failure::Argument(format!("{name} is no error type of time")))?;
        Ok(description_of(&*value))
    })?;
    memory::utf8_str(ruby, &text)
}

/// Defines the function on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_description", function!(error_description, 1))?;
    Ok(())
}
