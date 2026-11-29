// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::Spec` (usage-lib 7.4.1 `src/spec/mod.rs:48-1717`): reading a
//! spec, and writing it back as KDL.

use std::collections::HashMap;
use std::path::PathBuf;
use std::str::FromStr;

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};
use usage::Spec;

use crate::failure::classify;
use crate::held::{Held, Named};
use crate::model::{owned, Wraps};
use crate::{gvl, on, settle};

/// `Ferro::Usage::Spec`, holding a `usage::Spec` (plan 026, decision 1;
/// `held.rs`). A frozen one is shareable: no method changes it.
#[derive(Default)]
#[magnus::wrap(class = "Ferro::Usage::Spec", free_immediately, size, frozen_shareable)]
pub struct RSpec(pub Held<Spec>);

impl Named for Spec {
    const CLASS: &'static str = "Ferro::Usage::Spec";
}

impl Wraps for RSpec {
    type Value = Spec;

    fn held(&self) -> &Held<Spec> {
        &self.0
    }

    fn wrap(value: Held<Spec>) -> Self {
        Self(value)
    }
}

/// A `Spec` object holding `spec`, the caller's own.
pub fn wrap_spec(ruby: &Ruby, spec: Spec) -> Value {
    owned::<RSpec>(ruby, spec)
}

/// Reads a spec with the GVL released, since a read may read files and run
/// a `mount`'s command (plan 025, decision 12).
fn read(
    ruby: &Ruby,
    work: impl FnOnce() -> Result<Spec, usage::error::UsageErr>,
) -> Result<RArray, Error> {
    let outcome = gvl::released(ruby, || work().map_err(|error| classify(&error)))?;
    settle(ruby, outcome, |ruby, spec| Ok(wrap_spec(ruby, spec)))
}

/// `impl FromStr for Spec` (`src/spec/mod.rs:1645-1656`).
fn spec_from_str(ruby: &Ruby, text: String) -> Result<RArray, Error> {
    read(ruby, move || Spec::from_str(&text))
}

/// `Spec::parse_file` (`src/spec/mod.rs:262-265`).
fn spec_parse_file(ruby: &Ruby, path: PathBuf) -> Result<RArray, Error> {
    read(ruby, move || Spec::parse_file(&path))
}

/// `Spec::parse_script` (`src/spec/mod.rs:309-324`).
fn spec_parse_script(ruby: &Ruby, path: PathBuf) -> Result<RArray, Error> {
    read(ruby, move || Spec::parse_script(&path))
}

/// `Spec::parse_script_str` (`src/spec/mod.rs:326-329`).
fn spec_parse_script_str(ruby: &Ruby, text: String) -> Result<RArray, Error> {
    read(ruby, move || Spec::parse_script_str(&text))
}

/// `Spec::parse_str_with_path` (`src/spec/mod.rs:331-334`).
fn spec_parse_str_with_path(ruby: &Ruby, text: String, path: PathBuf) -> Result<RArray, Error> {
    read(ruby, move || Spec::parse_str_with_path(&text, &path))
}

/// `Spec::parse_str_with_path_and_env` (`src/spec/mod.rs:336-344`).
fn spec_parse_str_with_path_and_env(
    ruby: &Ruby,
    text: String,
    path: PathBuf,
    env: HashMap<String, String>,
) -> Result<RArray, Error> {
    read(ruby, move || {
        Spec::parse_str_with_path_and_env(&text, &path, &env)
    })
}

/// `impl Display for Spec`, the spec as KDL (`src/spec/mod.rs:1281-1643`).
fn spec_to_s(ruby: &Ruby, spec: &RSpec) -> Result<String, Error> {
    let spec = spec.0.get(ruby)?;
    on(ruby, move || spec.to_string())
}

/// `usage::spec::is_true` and `is_false` (`src/spec/mod.rs:1709-1717`).
fn spec_is_true(value: bool) -> bool {
    usage::spec::is_true(&value)
}

fn spec_is_false(value: bool) -> bool {
    usage::spec::is_false(&value)
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    usage.define_class("Spec", ruby.class_object())?;
    native.define_singleton_method("spec_from_str", function!(spec_from_str, 1))?;
    native.define_singleton_method("spec_parse_file", function!(spec_parse_file, 1))?;
    native.define_singleton_method("spec_parse_script", function!(spec_parse_script, 1))?;
    native.define_singleton_method("spec_parse_script_str", function!(spec_parse_script_str, 1))?;
    native.define_singleton_method(
        "spec_parse_str_with_path",
        function!(spec_parse_str_with_path, 2),
    )?;
    native.define_singleton_method(
        "spec_parse_str_with_path_and_env",
        function!(spec_parse_str_with_path_and_env, 3),
    )?;
    native.define_singleton_method("spec_to_s", function!(spec_to_s, 1))?;
    native.define_singleton_method("spec_is_true", function!(spec_is_true, 1))?;
    native.define_singleton_method("spec_is_false", function!(spec_is_false, 1))?;
    Ok(())
}
