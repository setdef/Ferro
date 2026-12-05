// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::sh` (usage-lib 7.5.0 `src/sh.rs:85-158`): running a `run=` script. A
//! script may run for as long as it likes, so the call releases the GVL
//! (`docs/contributors/design/gems/usage_lib.md`, "sh"; `gvl.rs`).

use std::collections::HashMap;

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby};
use usage::sh;

use crate::failure::classify;
use crate::{gvl, settle};

/// `sh_with_env` (`src/sh.rs:95-130`), and `sh` (`:85-87`) for a `None`
/// environment.
fn sh_with_env(
    ruby: &Ruby,
    script: String,
    env: Option<HashMap<String, String>>,
) -> Result<RArray, Error> {
    let outcome = gvl::released(ruby, 0, move || {
        env.as_ref()
            .map_or_else(
                || sh::sh(&script),
                |env| sh::sh_with_env(&script, Some(env)),
            )
            .map_err(|error| classify(&error))
    })?;
    settle(ruby, outcome, |ruby, output| {
        Ok(ruby.str_new(&output).as_value())
    })
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("sh_with_env", function!(sh_with_env, 2))?;
    Ok(())
}
