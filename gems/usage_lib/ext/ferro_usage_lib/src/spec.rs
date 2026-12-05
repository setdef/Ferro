// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::Spec` (usage-lib 7.5.0 `src/spec/mod.rs:49-1722`): reading a
//! spec, and writing it back as KDL.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::str::FromStr;
use std::sync::Arc;

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby, Value,
};
use usage::Spec;

use crate::failure::{classify, Failure};
use crate::from_ruby::FromRuby;
use crate::held::{unwrap_or_clone, Held, Named};
use crate::include_cycle::{self, Root};
use crate::model::{owned, owned_as, value_of, Wraps};
use crate::stack::{self, Nested};
use crate::Panic;
use crate::{gvl, settle};

/// `Ferro::UsageLib::Spec`, holding a `usage::Spec`
/// (`gems/usage_lib/docs/contributors/design.md`, "Owned values"; `held.rs`). A
/// frozen one is shareable, and its writers raise `FrozenError`.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::Spec",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RSpec(pub Held<Spec>);

impl Named for Spec {
    const CLASS: &'static str = "Ferro::UsageLib::Spec";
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

/// An object of `class`, a subclass of `Spec` or `Spec` itself, holding `spec`,
/// the caller's own.
fn wrap_spec_as(ruby: &Ruby, spec: Spec, class: RClass) -> Result<Value, Error> {
    owned_as::<RSpec>(ruby, spec, class)
}

/// Reads a spec with the GVL released, since a read may read files and run a
/// `mount`'s command (`gems/usage_lib/docs/contributors/design.md`, "The GVL").
fn read(
    ruby: &Ruby,
    class: RClass,
    work: impl FnOnce() -> Result<Spec, Failure> + Send,
) -> Result<RArray, Error> {
    let outcome = gvl::released(ruby, stack::UNKNOWN, work)?;
    settle(ruby, outcome, |ruby, spec| wrap_spec_as(ruby, spec, class))
}

/// What a read does: refuses a spec whose includes lead back to a file being
/// read, since usage-lib reads such a spec without end
/// (`include_cycle.rs`), and then runs `work`. `env` is what an include path
/// is expanded with, as `root`'s entry point has it.
fn checked(
    root: &Root<'_>,
    env: Option<&HashMap<String, String>>,
    work: impl FnOnce() -> Result<Spec, usage::error::UsageErr>,
) -> Result<Spec, Failure> {
    include_cycle::refuse(root, env)?;
    work().map_err(|error| classify(&error))
}

/// `impl FromStr for Spec` (`src/spec/mod.rs:1650-1661`).
fn spec_from_str(ruby: &Ruby, class: RClass, text: String) -> Result<RArray, Error> {
    read(ruby, class, move || {
        let root = Root::Text {
            text: &text,
            file: Path::new(""),
        };
        checked(&root, None, || Spec::from_str(&text))
    })
}

/// `Spec::parse_file` (`src/spec/mod.rs:263-266`).
fn spec_parse_file(ruby: &Ruby, class: RClass, path: PathBuf) -> Result<RArray, Error> {
    read(ruby, class, move || {
        checked(&Root::File(&path), None, || Spec::parse_file(&path))
    })
}

/// `Spec::parse_script` (`src/spec/mod.rs:310-325`).
fn spec_parse_script(ruby: &Ruby, class: RClass, path: PathBuf) -> Result<RArray, Error> {
    read(ruby, class, move || {
        checked(&Root::Script(&path), None, || Spec::parse_script(&path))
    })
}

/// `Spec::parse_script_str` (`src/spec/mod.rs:334-336`).
fn spec_parse_script_str(ruby: &Ruby, class: RClass, text: String) -> Result<RArray, Error> {
    read(ruby, class, move || {
        checked(&Root::ScriptText(&text), None, || {
            Spec::parse_script_str(&text)
        })
    })
}

/// `Spec::parse_str_with_path` (`src/spec/mod.rs:346-348`).
fn spec_parse_str_with_path(
    ruby: &Ruby,
    class: RClass,
    text: String,
    path: PathBuf,
) -> Result<RArray, Error> {
    read(ruby, class, move || {
        let root = Root::Text {
            text: &text,
            file: &path,
        };
        checked(&root, None, || Spec::parse_str_with_path(&text, &path))
    })
}

/// `Spec::parse_str_with_path_and_env` (`src/spec/mod.rs:357-365`).
fn spec_parse_str_with_path_and_env(
    ruby: &Ruby,
    class: RClass,
    text: String,
    path: PathBuf,
    env: HashMap<String, String>,
) -> Result<RArray, Error> {
    read(ruby, class, move || {
        let root = Root::Text {
            text: &text,
            file: &path,
        };
        checked(&root, Some(&env), || {
            Spec::parse_str_with_path_and_env(&text, &path, &env)
        })
    })
}

/// `impl Display for Spec`, the spec as KDL (`src/spec/mod.rs:1283-1648`).
fn spec_to_s(ruby: &Ruby, spec: &RSpec) -> Result<String, Error> {
    let spec = spec.0.get(ruby)?;
    crate::over(ruby, spec.levels(), move || spec.to_string())
}

/// `Spec::parse_spec` (`src/spec/mod.rs:372-375`), deprecated in usage with no
/// note, and bound as every deprecated item is
/// (`gems/usage_lib/docs/contributors/design.md`, "The deprecated
/// `parse_spec`"); Ruby warns.
fn spec_parse_spec(ruby: &Ruby, class: RClass, text: String) -> Result<RArray, Error> {
    read(ruby, class, move || {
        let root = Root::Text {
            text: &text,
            file: Path::new(""),
        };
        #[allow(deprecated)]
        checked(&root, None, || Spec::parse_spec(&text))
    })
}

impl FromRuby for Spec {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        value_of::<RSpec>(ruby, value)
    }
}

/// Runs `change` on a copy of the spec `rb_self` holds, under
/// `catch_unwind`, and stores the copy as Rust's `&mut self` leaves it,
/// unless usage panicked, which leaves the spec as it was. A frozen spec
/// raises `FrozenError`. `argument_levels` is how deeply the values `change`
/// takes in nest.
fn change<R: Send>(
    ruby: &Ruby,
    rb_self: Obj<RSpec>,
    argument_levels: usize,
    change: impl FnOnce(&mut Spec) -> R + Send,
) -> Result<Result<R, Panic>, Error> {
    rb_self.check_frozen()?;
    let mut spec = unwrap_or_clone(ruby, rb_self.0.get(ruby)?)?;
    let outcome = stack::over(spec.levels().max(argument_levels), move || {
        let answer = change(&mut spec);
        (spec, answer)
    });
    Ok(outcome.map(|(spec, answer)| {
        rb_self.0.set(Arc::new(spec));
        answer
    }))
}

/// `Spec::restamp` (`src/spec/mod.rs:210-212`).
fn spec_restamp(ruby: &Ruby, rb_self: Obj<RSpec>) -> Result<(), Error> {
    change(ruby, rb_self, 0, Spec::restamp)?.map_err(|panic| crate::panic_error(ruby, &panic))
}

/// `Spec::merge` (`src/spec/mod.rs:1038-1102`), which moves `other` in;
/// Ruby's `other` keeps its own value.
fn spec_merge(ruby: &Ruby, rb_self: Obj<RSpec>, other: Value) -> Result<(), Error> {
    let other = Spec::from_ruby(ruby, other)?;
    let levels = other.levels();
    change(ruby, rb_self, levels, move |spec| spec.merge(other))?
        .map_err(|panic| crate::panic_error(ruby, &panic))
}

/// `Spec::resolve_mount_outputs` (`src/spec/mod.rs:219-262`): runs
/// nothing, so with the GVL held. On an error the spec is left as Rust's
/// `&mut self` leaves it.
fn spec_resolve_mount_outputs(
    ruby: &Ruby,
    rb_self: Obj<RSpec>,
    outputs: HashMap<String, String>,
) -> Result<RArray, Error> {
    let outcome = change(ruby, rb_self, 0, move |spec| {
        spec.resolve_mount_outputs(&outputs)
            .map_err(|error| classify(&error))
    })?
    .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, outcome, |ruby, ()| Ok(ruby.qnil().as_value()))
}

/// `From<SpecCommand> for Spec` (`src/spec/mod.rs:1696-1712`).
fn spec_from_command(ruby: &Ruby, class: RClass, cmd: Value) -> Result<Value, Error> {
    let cmd = usage::SpecCommand::from_ruby(ruby, cmd)?;
    let spec = crate::over(ruby, cmd.levels(), move || Spec::from(cmd))?;
    wrap_spec_as(ruby, spec, class)
}

/// `usage::spec::is_true` and `is_false` (`src/spec/mod.rs:1714-1722`).
fn spec_is_true(value: bool) -> bool {
    usage::spec::is_true(&value)
}

fn spec_is_false(value: bool) -> bool {
    usage::spec::is_false(&value)
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    usage.define_class("Spec", ruby.class_object())?;
    native.define_singleton_method("spec_from_str", function!(spec_from_str, 2))?;
    native.define_singleton_method("spec_parse_file", function!(spec_parse_file, 2))?;
    native.define_singleton_method("spec_parse_script", function!(spec_parse_script, 2))?;
    native.define_singleton_method("spec_parse_script_str", function!(spec_parse_script_str, 2))?;
    native.define_singleton_method(
        "spec_parse_str_with_path",
        function!(spec_parse_str_with_path, 3),
    )?;
    native.define_singleton_method(
        "spec_parse_str_with_path_and_env",
        function!(spec_parse_str_with_path_and_env, 4),
    )?;
    native.define_singleton_method("spec_to_s", function!(spec_to_s, 1))?;
    native.define_singleton_method("spec_parse_spec", function!(spec_parse_spec, 2))?;
    native.define_singleton_method("spec_from_command", function!(spec_from_command, 2))?;
    let spec: RClass = usage.const_get("Spec")?;
    spec.define_method("restamp", method!(spec_restamp, 0))?;
    spec.define_method("merge", method!(spec_merge, 1))?;
    native.define_singleton_method(
        "spec_resolve_mount_outputs",
        function!(spec_resolve_mount_outputs, 2),
    )?;
    native.define_singleton_method("spec_is_true", function!(spec_is_true, 1))?;
    native.define_singleton_method("spec_is_false", function!(spec_is_false, 1))?;
    Ok(())
}
