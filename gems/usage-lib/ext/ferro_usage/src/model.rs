// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! usage's spec model as Ruby reads it (usage-lib 7.4.1 `src/spec/`; plan
//! 025, decisions 3 to 6).
//!
//! Each `#[non_exhaustive]` struct is a frozen Ruby class holding its Rust
//! value, with a reader for each public field defined here: the field's
//! value converted to Ruby (`ToRuby`), a copy, as Rust's `clone` makes one.
//! `SpecFlag` and `SpecArg` are held in an `Arc`, as a parse holds them, so
//! a flag a parse hands out keeps its identity (decision 8). Each
//! exhaustive struct becomes the Ruby `Data` class of its name, and each
//! fieldless enum the frozen constant of its variant, both defined in Ruby.

use std::collections::BTreeSet;
use std::ffi::OsStr;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::path::PathBuf;
use std::sync::Arc;

use magnus::{
    function, method, prelude::*, Error, IntoValue, RArray, RClass, RModule, RString, Ruby, Symbol,
    TryConvert, Value,
};
use usage::spec::cmd::{SpecExample, SpecHeading};
use usage::spec::data_types::SpecDataTypes;
use usage::spec::flagset::{SpecFlagSet, SpecUse};
use usage::{
    Framing, Selector, SpecAdmonition, SpecAdmonitionKind, SpecArg, SpecChoice, SpecChoiceAlias,
    SpecChoices, SpecClause, SpecCommand, SpecCommandEffect, SpecComplete, SpecDefaultIf,
    SpecDoubleDashChoices, SpecExitCode, SpecFlag, SpecFlagAction, SpecGroup, SpecMount,
    SpecOutput, SpecRequiredIfEq, SpecRequiresIf, SpecUnknownEnv, SpecView, UnknownFlags,
};

use crate::failure::{classify, enum_parse_error, Failure};
use crate::held::Held;
use crate::spec::RSpec;
use crate::{gvl, on, settle};

/// A Rust value as Ruby reads it.
pub trait ToRuby {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error>;
}

impl ToRuby for String {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(ruby.str_new(self).as_value())
    }
}

impl ToRuby for &str {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(ruby.str_new(self).as_value())
    }
}

impl ToRuby for char {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok((*self).into_value_with(ruby))
    }
}

impl ToRuby for PathBuf {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(self.clone().into_value_with(ruby))
    }
}

macro_rules! plain {
    ($($type:ty),+) => {$(
        impl ToRuby for $type {
            fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
                Ok((*self).into_value_with(ruby))
            }
        }
    )+};
}

plain!(bool, usize, i64);

impl<T: ToRuby> ToRuby for Option<T> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        self.as_ref()
            .map_or_else(|| Ok(ruby.qnil().as_value()), |value| value.to_ruby(ruby))
    }
}

impl<T: ToRuby> ToRuby for Vec<T> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        list(ruby, self.iter())
    }
}

/// An Array of `items`, frozen.
pub fn list<'a, T: ToRuby + 'a>(
    ruby: &Ruby,
    items: impl IntoIterator<Item = &'a T>,
) -> Result<Value, Error> {
    let array = ruby.ary_new();
    for item in items {
        array.push(item.to_ruby(ruby)?)?;
    }
    array.freeze();
    Ok(array.as_value())
}

/// A Hash of `entries` with String keys, in their order, frozen: an
/// `IndexMap` or `BTreeMap` of usage's.
pub fn map<'a, T: ToRuby + 'a>(
    ruby: &Ruby,
    entries: impl IntoIterator<Item = (&'a String, &'a T)>,
) -> Result<Value, Error> {
    let hash = ruby.hash_new();
    for (key, value) in entries {
        hash.aset(ruby.str_new(key), value.to_ruby(ruby)?)?;
    }
    hash.freeze();
    Ok(hash.as_value())
}

/// The class or module at `path` under `Ferro::Usage`.
pub fn at(ruby: &Ruby, path: &str) -> Result<Value, Error> {
    let root: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("Usage")?;
    path.split("::").try_fold(root, |namespace, name| {
        namespace.funcall::<_, _, Value>("const_get", (name, false))
    })
}

/// A Ruby `Data` value of the class at `path`, from its members in order.
fn data(ruby: &Ruby, path: &str, members: &[Value]) -> Result<Value, Error> {
    at(ruby, path)?.funcall("new", members)
}

/// A frozen object of a wrapped class.
pub fn frozen<T: magnus::TypedData>(ruby: &Ruby, value: T) -> Value {
    let object = ruby.obj_wrap(value);
    object.freeze();
    object.as_value()
}

macro_rules! wrapped {
    ($($wrapper:ident($rust:ty) => $class:literal),+ $(,)?) => {$(
        #[doc = concat!("`", $class, "`, holding usage's value.")]
        #[magnus::wrap(class = $class, free_immediately, size, frozen_shareable)]
        pub struct $wrapper(pub Held<$rust>);

        impl ToRuby for $rust {
            fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
                Ok(frozen(ruby, $wrapper(Held::new(self.clone()))))
            }
        }
    )+};
}

wrapped! {
    RCommand(SpecCommand) => "Ferro::Usage::SpecCommand",
    RChoices(SpecChoices) => "Ferro::Usage::SpecChoices",
    RClause(SpecClause) => "Ferro::Usage::SpecClause",
    RComplete(SpecComplete) => "Ferro::Usage::SpecComplete",
    RExample(SpecExample) => "Ferro::Usage::Spec::Cmd::SpecExample",
    RHeading(SpecHeading) => "Ferro::Usage::Spec::Cmd::SpecHeading",
    RExitCode(SpecExitCode) => "Ferro::Usage::SpecExitCode",
    RGroup(SpecGroup) => "Ferro::Usage::SpecGroup",
    RMount(SpecMount) => "Ferro::Usage::SpecMount",
    ROutput(SpecOutput) => "Ferro::Usage::SpecOutput",
    RUnknownEnv(SpecUnknownEnv) => "Ferro::Usage::SpecUnknownEnv",
    RView(SpecView) => "Ferro::Usage::SpecView",
    RFlagSet(SpecFlagSet) => "Ferro::Usage::SpecFlagSet",
    RUse(SpecUse) => "Ferro::Usage::Spec::Flagset::SpecUse",
}

/// `Ferro::Usage::SpecFlag`, holding usage's flag in an `Arc`, as a parse
/// holds it (decision 8).
#[magnus::wrap(
    class = "Ferro::Usage::SpecFlag",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RFlag(pub Held<SpecFlag>);

/// `Ferro::Usage::SpecArg`, holding usage's argument in an `Arc`.
#[magnus::wrap(
    class = "Ferro::Usage::SpecArg",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RArg(pub Held<SpecArg>);

impl ToRuby for SpecFlag {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen(ruby, RFlag(Held::new(self.clone()))))
    }
}

impl ToRuby for Arc<SpecFlag> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen(ruby, RFlag(Held::shared(Self::clone(self)))))
    }
}

impl ToRuby for SpecArg {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen(ruby, RArg(Held::new(self.clone()))))
    }
}

impl ToRuby for Arc<SpecArg> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen(ruby, RArg(Held::shared(Self::clone(self)))))
    }
}

// Each fieldless enum, by its class path and its variants in Rust's
// order. Ruby defines a frozen constant per variant.
macro_rules! fieldless {
    ($($enum:ident => $class:literal [$($variant:ident),+]),+ $(,)?) => {
        $(
            impl ToRuby for $enum {
                fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
                    let name = match self {
                        $($enum::$variant => stringify!($variant),)+
                        #[allow(unreachable_patterns)]
                        _ => "",
                    };
                    at(ruby, concat!($class, "::", stringify!($enum)).trim_start_matches("::"))
                        .and_then(|class| class.funcall("const_get", (name, false)))
                }
            }
        )+

        /// One of usage's fieldless enums' values.
        #[derive(Clone)]
        pub enum AnyEnum {
            $($enum($enum),)+
        }

        impl AnyEnum {
            /// The value of the enum named `name` (its Ruby class path
            /// under `Ferro::Usage`) and the variant named `variant`.
            fn of(name: &str, variant: &str) -> Option<Self> {
                match name {
                    $(n if n == concat!($class, "::", stringify!($enum)).trim_start_matches("::") => match variant {
                        $(stringify!($variant) => Some(Self::$enum($enum::$variant)),)+
                        _ => None,
                    },)+
                    _ => None,
                }
            }

            /// The variant's name.
            const fn variant(&self) -> &'static str {
                match self {
                    $(Self::$enum(value) => match value {
                        $($enum::$variant => stringify!($variant),)+
                        #[allow(unreachable_patterns)]
                        _ => "",
                    },)+
                }
            }

            /// The `Debug` text.
            fn debug(&self) -> String {
                match self {
                    $(Self::$enum(value) => format!("{value:?}"),)+
                }
            }
        }
    };
}

fieldless! {
    SpecAdmonitionKind => "" [Note, Warning],
    SpecDoubleDashChoices => "" [Automatic, Optional, Required, Preserve],
    SpecFlagAction => "" [Set, Help, HelpShort, HelpLong, HelpAll, Version],
    SpecCommandEffect => "" [Read, Write, Destructive],
    Framing => "" [Text, Json, Jsonl],
    UnknownFlags => "" [Value, Error],
    SpecDataTypes => "Spec::DataTypes" [Null, String, Integer, Float, Boolean],
}

impl ToRuby for SpecAdmonition {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "SpecAdmonition",
            &[self.kind.to_ruby(ruby)?, self.text.to_ruby(ruby)?],
        )
    }
}

impl ToRuby for SpecRequiredIfEq {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "SpecRequiredIfEq",
            &[self.selector.to_ruby(ruby)?, self.value.to_ruby(ruby)?],
        )
    }
}

impl ToRuby for SpecRequiresIf {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "SpecRequiresIf",
            &[self.value.to_ruby(ruby)?, self.requires.to_ruby(ruby)?],
        )
    }
}

impl ToRuby for SpecDefaultIf {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "SpecDefaultIf",
            &[
                self.selector.to_ruby(ruby)?,
                self.when.to_ruby(ruby)?,
                self.value.to_ruby(ruby)?,
            ],
        )
    }
}

impl ToRuby for SpecChoiceAlias {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "SpecChoiceAlias",
            &[self.value.to_ruby(ruby)?, self.hide.to_ruby(ruby)?],
        )
    }
}

impl ToRuby for SpecChoice {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "SpecChoice",
            &[
                self.value.to_ruby(ruby)?,
                self.help.to_ruby(ruby)?,
                self.hide.to_ruby(ruby)?,
                self.aliases.to_ruby(ruby)?,
            ],
        )
    }
}

impl ToRuby for Selector {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        match self {
            Self::Value { flag, value } => data(
                ruby,
                "Selector::Value",
                &[flag.to_ruby(ruby)?, value.to_ruby(ruby)?],
            ),
            Self::Present { flag } => data(ruby, "Selector::Present", &[flag.to_ruby(ruby)?]),
        }
    }
}

/// A reader for each public field of a wrapped class: the field, as Ruby
/// reads it. `map` fields are `IndexMap`s or `BTreeMap`s of usage's.
macro_rules! readers {
    ($class:expr, $wrapper:ty, [$($field:ident),* $(,)?] $(, map [$($map:ident),* $(,)?])?) => {{
        $({
            fn reader(ruby: &Ruby, rb_self: &$wrapper) -> Result<Value, Error> {
                on(ruby, move || rb_self.0.get().$field.to_ruby(ruby))?
            }
            $class.define_method(stringify!($field), method!(reader, 0))?;
        })*
        $($({
            fn reader(ruby: &Ruby, rb_self: &$wrapper) -> Result<Value, Error> {
                on(ruby, move || map(ruby, rb_self.0.get().$map.iter()))?
            }
            $class.define_method(stringify!($map), method!(reader, 0))?;
        })*)?
        {
            fn debug(ruby: &Ruby, rb_self: &$wrapper) -> Result<String, Error> {
                on(ruby, move || format!("{:?}", rb_self.0.get()))
            }
            $class.define_method("debug", method!(debug, 0))?;
        }
    }};
}

/// The wrapped value an argument holds, or `TypeError` in magnus's words.
fn held<T: magnus::TypedData>(value: Value) -> Result<&'static T, Error> {
    <&T>::try_convert(value)
}

/// `SpecFlag`'s `PartialEq` and `Hash`, by name (`src/spec/flag.rs:1649-1659`).
fn flag_eq(rb_self: &RFlag, other: Value) -> bool {
    <&RFlag>::try_convert(other).is_ok_and(|other| *rb_self.0.get() == *other.0.get())
}

/// A Ruby hash code from Rust's `Hash` of `value`.
fn hash_of(value: &impl Hash) -> i64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    i64::from_ne_bytes(hasher.finish().to_ne_bytes())
}

fn flag_hash(rb_self: &RFlag) -> i64 {
    hash_of(&*rb_self.0.get())
}

/// `SpecArg`'s `PartialEq` and `Hash`, by name (`src/spec/arg.rs:1172-1182`).
fn arg_eq(rb_self: &RArg, other: Value) -> bool {
    <&RArg>::try_convert(other).is_ok_and(|other| *rb_self.0.get() == *other.0.get())
}

fn arg_hash(rb_self: &RArg) -> i64 {
    hash_of(&*rb_self.0.get())
}

/// `SpecUnknownEnv`'s derived `PartialEq` (`src/spec/unknown_env.rs:35`).
fn unknown_env_eq(rb_self: &RUnknownEnv, other: Value) -> bool {
    <&RUnknownEnv>::try_convert(other).is_ok_and(|other| *rb_self.0.get() == *other.0.get())
}

/// `impl Display` for the wrapped types that have one.
fn flag_to_s(ruby: &Ruby, rb_self: &RFlag) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().to_string())
}

fn arg_to_s(ruby: &Ruby, rb_self: &RArg) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().to_string())
}

fn group_to_s(ruby: &Ruby, rb_self: &RGroup) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().to_string())
}

fn mount_to_s(ruby: &Ruby, rb_self: &RMount) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().to_string())
}

fn view_to_s(ruby: &Ruby, rb_self: &RView) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().to_string())
}

/// `SpecGroup::usage` and `SpecMount::usage`, which no field shadows
/// (`src/spec/group.rs:129`, `src/spec/mount.rs:76`).
fn group_usage(ruby: &Ruby, rb_self: &RGroup) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().usage())
}

fn mount_usage(ruby: &Ruby, rb_self: &RMount) -> Result<String, Error> {
    on(ruby, move || rb_self.0.get().usage())
}

/// `SpecFlag::env_names` and `SpecArg::env_names`, as an Array for Ruby's
/// Enumerator (`src/spec/flag.rs:340`, `src/spec/arg.rs:219`).
fn flag_env_names(ruby: &Ruby, flag: Value) -> Result<Value, Error> {
    let flag = held::<RFlag>(flag)?;
    on(ruby, move || {
        list(ruby, flag.0.get().env_names().collect::<Vec<_>>().iter())
    })?
}

fn arg_env_names(ruby: &Ruby, arg: Value) -> Result<Value, Error> {
    let arg = held::<RArg>(arg)?;
    on(ruby, move || {
        list(ruby, arg.0.get().env_names().collect::<Vec<_>>().iter())
    })?
}

/// `SpecFlag::allow_hyphen_values` (`src/spec/flag.rs:896-900`).
fn flag_allow_hyphen_values(ruby: &Ruby, rb_self: &RFlag) -> Result<bool, Error> {
    on(ruby, move || rb_self.0.get().allow_hyphen_values())
}

/// `impl FromStr for SpecFlag` and `for SpecArg`, and `From<&str> for
/// SpecArg` (`src/spec/flag.rs:1259`, `src/spec/arg.rs:804-935`).
fn flag_from_str(ruby: &Ruby, text: String) -> Result<RArray, Error> {
    let found = crate::capture(move || text.parse::<SpecFlag>().map_err(|error| classify(&error)))
        .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, flag| flag.to_ruby(ruby))
}

fn arg_from_str(ruby: &Ruby, text: String) -> Result<RArray, Error> {
    let found = crate::capture(move || text.parse::<SpecArg>().map_err(|error| classify(&error)))
        .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, arg| arg.to_ruby(ruby))
}

fn arg_from(ruby: &Ruby, text: String) -> Result<Value, Error> {
    let arg = on(ruby, move || SpecArg::from(text.as_str()))?;
    arg.to_ruby(ruby)
}

/// `SpecCommand::all_subcommands` and `find_subcommand`
/// (`src/spec/cmd.rs:1123-1140`).
fn command_all_subcommands(ruby: &Ruby, rb_self: &RCommand) -> Result<Value, Error> {
    let all = on(ruby, move || {
        rb_self
            .0
            .get()
            .all_subcommands()
            .into_iter()
            .cloned()
            .collect::<Vec<_>>()
    })?;
    all.to_ruby(ruby)
}

fn command_find_subcommand(ruby: &Ruby, command: Value, name: String) -> Result<Value, Error> {
    let command = held::<RCommand>(command)?;
    let found = on(ruby, move || {
        command.0.get().find_subcommand(&name).cloned()
    })?;
    found.to_ruby(ruby)
}

/// `SpecCommand::effect_of` and `max_effect` (`src/spec/effect.rs:72-107`).
fn command_effect_of(
    ruby: &Ruby,
    command: Value,
    flags: RArray,
    args: RArray,
) -> Result<Value, Error> {
    let command = held::<RCommand>(command)?;
    let flags = flags
        .into_iter()
        .map(|flag| held::<RFlag>(flag).map(|flag| flag.0.get()))
        .collect::<Result<Vec<_>, _>>()?;
    let args = args
        .into_iter()
        .map(|arg| held::<RArg>(arg).map(|arg| arg.0.get()))
        .collect::<Result<Vec<_>, _>>()?;
    let effect = on(ruby, move || {
        command.0.get().effect_of(
            flags.iter().map(|flag| &**flag),
            args.iter().map(|arg| &**arg),
        )
    })?;
    effect.to_ruby(ruby)
}

fn command_max_effect(ruby: &Ruby, rb_self: &RCommand) -> Result<Value, Error> {
    on(ruby, move || rb_self.0.get().max_effect())?.to_ruby(ruby)
}

/// `SpecChoices::env`, `run`, `values`, and `matches`
/// (`src/spec/choices.rs:85-260`). Without `unstable_choices_env`, `env`
/// answers `None`.
fn choices_env(ruby: &Ruby, rb_self: &RChoices) -> Result<Value, Error> {
    on(ruby, move || rb_self.0.get().env().map(str::to_owned))?.to_ruby(ruby)
}

fn choices_values(ruby: &Ruby, rb_self: &RChoices) -> Result<Value, Error> {
    on(ruby, move || rb_self.0.get().values())?.to_ruby(ruby)
}

fn choices_matches(ruby: &Ruby, choices: Value, value: String) -> Result<bool, Error> {
    let choices = held::<RChoices>(choices)?;
    on(ruby, move || choices.0.get().matches(&value))
}

/// `SpecChoices::values_from_run` and `resolved_values`, which run the
/// choices' command, so without the GVL (decision 12).
fn choices_run_values(
    ruby: &Ruby,
    choices: Value,
    env: Option<std::collections::HashMap<String, String>>,
    resolved: bool,
) -> Result<RArray, Error> {
    let choices = held::<RChoices>(choices)?.0.get();
    let outcome = gvl::released(ruby, move || {
        let values = if resolved {
            choices.resolved_values(env.as_ref())
        } else {
            choices.values_from_run(env.as_ref())
        };
        values.map_err(|error| classify(&error))
    })?;
    settle(ruby, outcome, |ruby, values| values.to_ruby(ruby))
}

/// `SpecOutput::select_argv` (`src/spec/output.rs:220-232`).
fn output_select_argv(ruby: &Ruby, output: Value, command: Value) -> Result<Value, Error> {
    let output = held::<ROutput>(output)?;
    let command = held::<RCommand>(command)?;
    on(ruby, move || output.0.get().select_argv(&command.0.get()))?.to_ruby(ruby)
}

/// The `Selector` a Ruby `Selector::Value` or `Selector::Present` stands
/// for: `[flag, value]`, or `[flag]`.
fn selector(parts: Vec<String>) -> Option<Selector> {
    let mut parts = parts.into_iter();
    match (parts.next(), parts.next(), parts.next()) {
        (Some(flag), Some(value), None) => Some(Selector::Value { flag, value }),
        (Some(flag), None, None) => Some(Selector::Present { flag }),
        _ => None,
    }
}

/// `Selector::argv` and its derived `Debug`; Ruby's `flag` member is
/// `Selector::flag`
/// (`src/spec/output.rs:118-143`).
fn selector_argv(ruby: &Ruby, parts: Vec<String>) -> Result<Value, Error> {
    let Some(selector) = selector(parts) else {
        return Ok(ruby.qnil().as_value());
    };
    on(ruby, move || selector.argv())?.to_ruby(ruby)
}

fn selector_debug(ruby: &Ruby, parts: Vec<String>) -> Result<Value, Error> {
    let Some(selector) = selector(parts) else {
        return Ok(ruby.qnil().as_value());
    };
    on(ruby, move || format!("{selector:?}"))?.to_ruby(ruby)
}

/// `SpecUnknownEnv::unknown` (`src/spec/unknown_env.rs:100-115`) and
/// `usage::spec::unknown_env::declared_env_names` (`:195-200`).
fn unknown_env_unknown(
    ruby: &Ruby,
    unknown_env: Value,
    spec: Value,
    names: Vec<String>,
) -> Result<Value, Error> {
    let unknown_env = held::<RUnknownEnv>(unknown_env)?;
    let spec = held::<RSpec>(spec)?;
    on(ruby, move || {
        unknown_env.0.get().unknown(
            &spec.0.get(),
            names.iter().map(|name| OsStr::new(name.as_str())),
        )
    })?
    .to_ruby(ruby)
}

fn declared_env_names(ruby: &Ruby, spec: Value) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?;
    let names = on(ruby, move || {
        usage::spec::unknown_env::declared_env_names(&spec.0.get())
            .into_iter()
            .map(str::to_owned)
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect::<Vec<_>>()
    })?;
    names.to_ruby(ruby)
}

/// A chain of commands Ruby gave, cloned: Rust takes `&[SpecCommand]`.
fn path(commands: RArray) -> Result<Vec<SpecCommand>, Error> {
    commands
        .into_iter()
        .map(|command| held::<RCommand>(command).map(|held| (*held.0.get()).clone()))
        .collect()
}

/// `effective_exit_codes`, `effective_outputs`, `effective_select`, and
/// `spec::output::has_outputs` (`src/spec/exit_code.rs:95-115`,
/// `src/spec/output.rs:360-410`, `:658-660`).
fn effective(ruby: &Ruby, which: Symbol, spec: Value, commands: RArray) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?;
    let commands = path(commands)?;
    match which.name()?.as_ref() {
        "exit_codes" => on(ruby, move || {
            usage::effective_exit_codes(&spec.0.get(), &commands)
        })?
        .to_ruby(ruby),
        "outputs" => on(ruby, move || {
            usage::effective_outputs(&spec.0.get(), &commands)
        })?
        .to_ruby(ruby),
        "select" => on(ruby, move || {
            usage::effective_select(&spec.0.get(), &commands)
        })?
        .to_ruby(ruby),
        _ => on(ruby, move || {
            usage::spec::output::has_outputs(&spec.0.get(), &commands)
        })?
        .to_ruby(ruby),
    }
}

/// `Spec`'s readers' companions: `is_empty`, `completer`, `for_view`, and
/// `view_for_program` (`src/spec/mod.rs:376-604`).
fn spec_is_empty(ruby: &Ruby, rb_self: &RSpec) -> Result<bool, Error> {
    on(ruby, move || rb_self.0.get().is_empty())
}

fn spec_completer(ruby: &Ruby, spec: Value, command: Value, arg: Value) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?;
    let command = held::<RCommand>(command)?;
    let arg = held::<RArg>(arg)?;
    on(ruby, move || {
        spec.0
            .get()
            .completer(&command.0.get(), &arg.0.get())
            .cloned()
    })?
    .to_ruby(ruby)
}

fn spec_for_view(ruby: &Ruby, spec: Value, id: String) -> Result<RArray, Error> {
    let spec = held::<RSpec>(spec)?;
    let found =
        crate::capture(move || spec.0.get().for_view(&id).map_err(|error| classify(&error)))
            .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, spec| {
        Ok(crate::spec::wrap_spec(ruby, spec))
    })
}

fn spec_view_for_program(ruby: &Ruby, spec: Value, program: String) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?;
    on(ruby, move || {
        spec.0.get().view_for_program(&program).map(str::to_owned)
    })?
    .to_ruby(ruby)
}

/// The fieldless enum value of class `name`, variant `variant`, or
/// `ArgumentError`.
fn any_enum(ruby: &Ruby, name: &str, variant: &str) -> Result<AnyEnum, Error> {
    AnyEnum::of(name, variant).ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            format!("{name} has no variant {variant}"),
        )
    })
}

/// A fieldless enum's `Debug`, `Display`, and the methods some have: the
/// `as_str` of `SpecFlagAction`, `SpecCommandEffect`, `Framing`, and
/// `UnknownFlags`, `SpecCommandEffect::label`, `Framing::is_streaming`.
fn enum_call(ruby: &Ruby, name: RString, variant: RString, call: Symbol) -> Result<Value, Error> {
    let name = name.to_string()?;
    let value = any_enum(ruby, &name, &variant.to_string()?)?;
    let call = call.name()?.into_owned();
    let answer: Option<Value> = on(ruby, || -> Result<Option<Value>, Error> {
        Ok(Some(match (call.as_str(), value) {
            ("debug", value) => value.debug().to_ruby(ruby)?,
            ("to_s", AnyEnum::SpecDoubleDashChoices(value)) => value.to_string().to_ruby(ruby)?,
            ("to_s", AnyEnum::SpecCommandEffect(value)) => value.to_string().to_ruby(ruby)?,
            ("to_s", AnyEnum::Framing(value)) => value.to_string().to_ruby(ruby)?,
            ("to_s", AnyEnum::UnknownFlags(value)) => value.to_string().to_ruby(ruby)?,
            ("to_s", AnyEnum::SpecDataTypes(value)) => value.to_string().to_ruby(ruby)?,
            ("as_str", AnyEnum::SpecFlagAction(value)) => value.as_str().to_ruby(ruby)?,
            ("as_str", AnyEnum::SpecCommandEffect(value)) => value.as_str().to_ruby(ruby)?,
            ("as_str", AnyEnum::Framing(value)) => value.as_str().to_ruby(ruby)?,
            ("as_str", AnyEnum::UnknownFlags(value)) => value.as_str().to_ruby(ruby)?,
            ("label", AnyEnum::SpecCommandEffect(value)) => value.label().to_ruby(ruby)?,
            ("is_streaming", AnyEnum::Framing(value)) => value.is_streaming().to_ruby(ruby)?,
            _ => return Ok(None),
        }))
    })??;
    answer.ok_or_else(|| {
        Error::new(
            ruby.exception_arg_error(),
            format!("{name} has no method {call}"),
        )
    })
}

/// A string enum's `FromStr`, raising `Error::EnumParseError` for a word
/// none of its variants has (`src/enum_value.rs:18-27`), and `Default`.
fn enum_from_str(ruby: &Ruby, name: RString, text: RString) -> Result<RArray, Error> {
    use std::str::FromStr;
    let (name, text) = (name.to_string()?, text.to_string()?);
    let parsed = on(ruby, || {
        Ok(match name.as_str() {
            "SpecDoubleDashChoices" => {
                SpecDoubleDashChoices::from_str(&text).map(AnyEnum::SpecDoubleDashChoices)
            }
            "SpecCommandEffect" => {
                SpecCommandEffect::from_str(&text).map(AnyEnum::SpecCommandEffect)
            }
            "Framing" => Framing::from_str(&text).map(AnyEnum::Framing),
            "UnknownFlags" => UnknownFlags::from_str(&text).map(AnyEnum::UnknownFlags),
            "Spec::DataTypes::SpecDataTypes" => {
                SpecDataTypes::from_str(&text).map(AnyEnum::SpecDataTypes)
            }
            _ => return Err(()),
        })
    })?
    .map_err(|()| {
        Error::new(
            ruby.exception_arg_error(),
            format!("{name} has no from_str"),
        )
    })?;
    settle(
        ruby,
        parsed.map_err(|error| enum_parse_error(&error)),
        |ruby, value| value.variant().to_ruby(ruby),
    )
}

fn enum_default(ruby: &Ruby, name: RString) -> Result<Value, Error> {
    let name = name.to_string()?;
    let value = on(ruby, || match name.as_str() {
        "SpecDoubleDashChoices" => Some(AnyEnum::SpecDoubleDashChoices(
            SpecDoubleDashChoices::default(),
        )),
        "SpecFlagAction" => Some(AnyEnum::SpecFlagAction(SpecFlagAction::default())),
        "Framing" => Some(AnyEnum::Framing(Framing::default())),
        "UnknownFlags" => Some(AnyEnum::UnknownFlags(UnknownFlags::default())),
        "Spec::DataTypes::SpecDataTypes" => Some(AnyEnum::SpecDataTypes(SpecDataTypes::default())),
        _ => None,
    })?;
    value.map_or_else(
        || {
            Err(Error::new(
                ruby.exception_arg_error(),
                format!("{name} has no default"),
            ))
        },
        |value| value.variant().to_ruby(ruby),
    )
}

/// The `Data` structs' derived `Debug` texts, rebuilt from their members.
fn data_debug(ruby: &Ruby, name: RString, members: RArray) -> Result<Value, Error> {
    let name = name.to_string()?;
    let text = |at: isize| members.entry::<String>(at);
    let debug = match name.as_str() {
        "SpecRequiredIfEq" => format!(
            "{:?}",
            SpecRequiredIfEq {
                selector: text(0)?,
                value: text(1)?
            }
        ),
        "SpecRequiresIf" => format!(
            "{:?}",
            SpecRequiresIf {
                value: text(0)?,
                requires: text(1)?
            }
        ),
        "SpecDefaultIf" => format!(
            "{:?}",
            SpecDefaultIf {
                selector: text(0)?,
                when: members.entry(1)?,
                value: text(2)?
            }
        ),
        "SpecChoiceAlias" => format!(
            "{:?}",
            SpecChoiceAlias {
                value: text(0)?,
                hide: members.entry(1)?
            }
        ),
        "SpecAdmonition" => format!(
            "{:?}",
            SpecAdmonition {
                kind: match text(0)?.as_str() {
                    "Note" => SpecAdmonitionKind::Note,
                    _ => SpecAdmonitionKind::Warning,
                },
                text: text(1)?
            }
        ),
        "SpecChoice" => format!(
            "{:?}",
            SpecChoice {
                value: text(0)?,
                help: members.entry(1)?,
                hide: members.entry(2)?,
                aliases: members
                    .entry::<Vec<(String, bool)>>(3)?
                    .into_iter()
                    .map(|(value, hide)| SpecChoiceAlias { value, hide })
                    .collect(),
            }
        ),
        _ => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("no Debug for {name}"),
            ))
        }
    };
    Ok(ruby.str_new(&debug).as_value())
}

/// Defines the wrapped class `name` under `namespace`, with no allocator:
/// only usage makes one.
fn class(ruby: &Ruby, namespace: RModule, name: &str) -> Result<RClass, Error> {
    let class = namespace.define_class(name, ruby.class_object())?;
    class.undef_default_alloc_func();
    Ok(class)
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    init_spec_and_command(ruby, usage)?;
    init_flag(ruby, usage)?;
    init_arg(ruby, usage)?;
    init_the_rest(ruby, usage)?;
    init_native(native)
}

/// `Spec`'s and `SpecCommand`'s readers.
fn init_spec_and_command(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let spec: RClass = usage.const_get("Spec")?;
    readers!(
        spec,
        RSpec,
        [
            name, bin, cmd, version, long_version, usage, sources, source_code_link_template,
            repository, author, about, about_long, about_md, license, logo, logo_style,
            before_help, after_help, before_help_long, after_help_long, help_template,
            disable_help, min_usage_version, examples, outputs, select, exit_codes,
            default_subcommand, default_subcommand_flags, default_subcommand_flags_set,
            default_subcommand_on_empty, default_subcommand_on_empty_set,
            default_subcommand_help, default_subcommand_help_set, multicall, multicall_set,
            unknown_flags, unknown_env
        ],
        map[complete, views, flagsets]
    );
    spec.define_method("is_empty", method!(spec_is_empty, 0))?;

    let command = class(ruby, usage, "SpecCommand")?;
    readers!(
        command,
        RCommand,
        [
            full_cmd, usage, args, clause, flags, mounts, groups, deprecated,
            deprecated_warn_at, deprecated_remove_at, effect, unknown_flags, hide, help_heading,
            surface, available_if, display_order, mounted, flags_from_mount,
            subcommand_required, subcommand_help_heading, subcommand_value_name, next_line_help,
            flatten_help, term_width, max_term_width, external_subcommand,
            arg_required_else_help, disable_help_flag, disable_help_subcommand,
            disable_version_flag, dont_delimit_trailing_values, args_override_self,
            subcommand_negates_reqs, args_conflicts_with_subcommands,
            subcommand_precedence_over_arg, allow_missing_positional, restart_token, help,
            help_long, help_md, name, aliases, hidden_aliases, before_help, before_help_long,
            before_help_md, after_help, after_help_long, after_help_md, examples, headings,
            outputs, select, exit_codes
        ],
        map[subcommands, complete]
    );
    command.define_method("all_subcommands", method!(command_all_subcommands, 0))?;
    command.define_method("max_effect", method!(command_max_effect, 0))?;

    Ok(())
}

/// `SpecFlag`'s readers and methods.
fn init_flag(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let flag = class(ruby, usage, "SpecFlag")?;
    readers!(
        flag,
        RFlag,
        [
            name,
            usage,
            help,
            help_long,
            help_md,
            admonitions,
            help_first_line,
            short,
            hidden_short_aliases,
            long,
            hidden_aliases,
            required,
            required_if,
            required_if_eq,
            required_if_eq_all,
            required_unless,
            required_unless_all,
            deprecated,
            deprecated_warn_at,
            deprecated_remove_at,
            var,
            var_min,
            var_max,
            hide,
            hide_default_value,
            hide_env,
            hide_env_values,
            hide_possible_values,
            hide_short_help,
            hide_long_help,
            global,
            count,
            arg,
            default,
            negate,
            overrides,
            conflicts,
            requires,
            requires_if,
            default_if,
            exclusive,
            require_equals,
            value_optional,
            bool_value,
            default_missing,
            effect,
            env,
            env_fallback,
            deprecated_env,
            help_heading,
            surface,
            available_if,
            display_order,
            action,
            builtin
        ]
    );
    flag.define_method("allow_hyphen_values", method!(flag_allow_hyphen_values, 0))?;
    flag.define_method("to_s", method!(flag_to_s, 0))?;
    flag.define_method("==", method!(flag_eq, 1))?;
    flag.define_method("eql?", method!(flag_eq, 1))?;
    flag.define_method("hash", method!(flag_hash, 0))?;

    Ok(())
}

/// `SpecArg`'s readers and methods.
fn init_arg(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let arg = class(ruby, usage, "SpecArg")?;
    readers!(
        arg,
        RArg,
        [
            name,
            sigil,
            value_names,
            usage,
            help,
            help_long,
            help_md,
            admonitions,
            help_first_line,
            required,
            double_dash,
            var,
            var_min,
            var_max,
            delimiter,
            allow_negative_numbers,
            value_terminator,
            hide,
            hide_default_value,
            hide_env,
            hide_env_values,
            hide_possible_values,
            hide_short_help,
            hide_long_help,
            conflicts,
            requires,
            required_if,
            required_if_eq,
            required_if_eq_all,
            required_unless,
            required_unless_all,
            default,
            choices,
            validate,
            validate_error,
            effect,
            env,
            env_fallback,
            deprecated_env,
            help_heading,
            surface,
            available_if,
            display_order,
            complete
        ]
    );
    arg.define_method("to_s", method!(arg_to_s, 0))?;
    arg.define_method("==", method!(arg_eq, 1))?;
    arg.define_method("eql?", method!(arg_eq, 1))?;
    arg.define_method("hash", method!(arg_hash, 0))?;

    Ok(())
}

/// The smaller structs' readers.
fn init_the_rest(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let spec: RClass = usage.const_get("Spec")?;
    let cmd_module = spec.define_module("Cmd")?;
    let flagset_module = spec.define_module("Flagset")?;
    let choices = class(ruby, usage, "SpecChoices")?;
    readers!(
        choices,
        RChoices,
        [choices, details, ignore_case, strict, run]
    );
    choices.define_method("env", method!(choices_env, 0))?;
    choices.define_method("values", method!(choices_values, 0))?;

    let clause = class(ruby, usage, "SpecClause")?;
    readers!(
        clause,
        RClause,
        [name, separator, flags, args, help, help_long, usage]
    );

    let complete = class(ruby, usage, "SpecComplete")?;
    readers!(
        complete,
        RComplete,
        [name, run, descriptions, type_, delegate]
    );

    let example = class(ruby, cmd_module, "SpecExample")?;
    readers!(example, RExample, [code, header, help, lang]);
    let heading = class(ruby, cmd_module, "SpecHeading")?;
    readers!(heading, RHeading, [title, help]);

    let exit_code = class(ruby, usage, "SpecExitCode")?;
    readers!(exit_code, RExitCode, [code, help]);

    let group = class(ruby, usage, "SpecGroup")?;
    readers!(group, RGroup, [name, members, required, multiple]);
    group.define_method("usage", method!(group_usage, 0))?;
    group.define_method("to_s", method!(group_to_s, 0))?;

    let mount = class(ruby, usage, "SpecMount")?;
    readers!(mount, RMount, [run, synopsis, overrides_default]);
    mount.define_method("usage", method!(mount_usage, 0))?;
    mount.define_method("to_s", method!(mount_to_s, 0))?;

    let output = class(ruby, usage, "SpecOutput")?;
    readers!(
        output,
        ROutput,
        [name, media_type, framing, help, schema, default, hide, select]
    );

    let unknown_env = class(ruby, usage, "SpecUnknownEnv")?;
    readers!(unknown_env, RUnknownEnv, [prefix, allow]);
    unknown_env.define_method("==", method!(unknown_env_eq, 1))?;

    let view = class(ruby, usage, "SpecView")?;
    readers!(view, RView, [id, name, bin, root, all_globals, globals]);
    view.define_method("to_s", method!(view_to_s, 0))?;

    let flag_set = class(ruby, usage, "SpecFlagSet")?;
    readers!(flag_set, RFlagSet, [name, flags, uses]);
    let flag_use = class(ruby, flagset_module, "SpecUse")?;
    readers!(flag_use, RUse, [names, at]);

    Ok(())
}

/// The functions on `Native` that Ruby's methods call.
fn init_native(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("flag_env_names", function!(flag_env_names, 1))?;
    native.define_singleton_method("arg_env_names", function!(arg_env_names, 1))?;
    native.define_singleton_method("flag_from_str", function!(flag_from_str, 1))?;
    native.define_singleton_method("arg_from_str", function!(arg_from_str, 1))?;
    native.define_singleton_method("arg_from", function!(arg_from, 1))?;
    native.define_singleton_method(
        "command_find_subcommand",
        function!(command_find_subcommand, 2),
    )?;
    native.define_singleton_method("command_effect_of", function!(command_effect_of, 3))?;
    native.define_singleton_method("choices_matches", function!(choices_matches, 2))?;
    native.define_singleton_method("choices_run_values", function!(choices_run_values, 3))?;
    native.define_singleton_method("output_select_argv", function!(output_select_argv, 2))?;
    native.define_singleton_method("selector_argv", function!(selector_argv, 1))?;
    native.define_singleton_method("selector_debug", function!(selector_debug, 1))?;
    native.define_singleton_method("unknown_env_unknown", function!(unknown_env_unknown, 3))?;
    native.define_singleton_method("declared_env_names", function!(declared_env_names, 1))?;
    native.define_singleton_method("effective", function!(effective, 3))?;
    native.define_singleton_method("spec_completer", function!(spec_completer, 3))?;
    native.define_singleton_method("spec_for_view", function!(spec_for_view, 2))?;
    native.define_singleton_method("spec_view_for_program", function!(spec_view_for_program, 2))?;
    native.define_singleton_method("enum_call", function!(enum_call, 3))?;
    native.define_singleton_method("enum_from_str", function!(enum_from_str, 2))?;
    native.define_singleton_method("enum_default", function!(enum_default, 1))?;
    native.define_singleton_method("data_debug", function!(data_debug, 2))?;
    Ok(())
}
