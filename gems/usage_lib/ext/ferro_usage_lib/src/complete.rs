// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::complete` (usage-lib 7.5.0 `src/complete/mod.rs:9-90`): shell
//! completion scripts (`docs/contributors/design/gems/usage_lib.md`,
//! "Completions, SDKs, and Go"). They are text usage writes from the options it
//! is given; nothing runs, so the GVL stays held.

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};
use usage::complete::{self, CompleteOptions};

use crate::failure::classify;
use crate::read::spec_of;
use crate::stack::Nested;
use crate::{on, settle};

/// `CompleteOptions`' members, in Rust's order, as Ruby's `Data` gives
/// them.
type Members = (
    String,
    String,
    String,
    Option<String>,
    Option<Value>,
    Option<String>,
    Option<String>,
);

/// `complete` (`src/complete/mod.rs:41-71`), from `CompleteOptions`'
/// members, the spec copied as Rust's field owns it.
fn complete(ruby: &Ruby, members: Members) -> Result<RArray, Error> {
    let (usage_bin, shell, bin, cache_key, spec, usage_cmd, source_file) = members;
    let spec = spec.map(|spec| spec_of(ruby, spec)).transpose()?;
    let levels = spec.as_ref().map_or(0, |spec| spec.levels());
    let script = crate::over(ruby, levels, move || {
        let options = CompleteOptions {
            usage_bin,
            shell,
            bin,
            cache_key,
            spec: spec.map(|spec| (*spec).clone()),
            usage_cmd,
            source_file,
        };
        complete::complete(&options).map_err(|error| classify(&error))
    })?;
    settle(ruby, script, |ruby, script| {
        Ok(ruby.str_new(&script).as_value())
    })
}

/// `complete_init` (`src/complete/mod.rs:73-90`).
fn complete_init(ruby: &Ruby, shell: String, usage_bin: String) -> Result<RArray, Error> {
    let script = on(ruby, move || {
        complete::complete_init(&shell, &usage_bin).map_err(|error| classify(&error))
    })?;
    settle(ruby, script, |ruby, script| {
        Ok(ruby.str_new(&script).as_value())
    })
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("complete", function!(complete, 1))?;
    native.define_singleton_method("complete_init", function!(complete_init, 2))?;
    Ok(())
}
