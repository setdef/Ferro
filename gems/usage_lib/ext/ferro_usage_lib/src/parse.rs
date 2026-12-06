// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::parse` (usage-lib 7.5.0 `src/parse.rs`): `Parser`, its
//! `ParseOutput`, the values and roles that output holds, and the free
//! functions, with `usage::warn`'s `Warning` (`src/warn.rs`).
//!
//! A parse runs without the GVL, since it can run a `choices run=` or a mount's
//! command. Its output is held whole by a `ParseOutput` object that is the
//! caller's own, not frozen, whose readers convert each field when read and
//! hand out the parse's own `Arc`s of flags and arguments, since
//! `is_mounted_flag` compares a flag by its `Arc`'s address
//! (`src/parse.rs:469-473`).

use std::collections::HashMap;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RModule, RString, Ruby, Symbol,
    TryConvert, Value,
};
use usage::parse::{ParseOutput, ParseValue, TokenBinding, TokenRole, ValueOrigin};
use usage::{Spec, SpecArg, SpecFlag, Warning, WarningKind};

use crate::failure::{classify, classify_miette, Failure};
use crate::from_ruby::{field_value, gem_class_name, instance, wrong_type, FromRuby};
use crate::model::{at, list, map, RArg, RCommand, RFlag, ToRuby};
use crate::spec::RSpec;
use crate::stack::{dismantle_output, Nested};
use crate::{gvl, on, settle};

/// `Ferro::UsageLib::ParseOutput`, holding usage's output of a parse: the caller's
/// own, with a writer per field. usage's `ParseOutput` is not `Clone`, so the class has no
/// allocator, and `dup` and another Ractor's copy raise, as for `Parser`.
#[magnus::wrap(
    class = "Ferro::UsageLib::Parse::ParseOutput",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct ROutput(Mutex<ParseOutput>);

impl Drop for ROutput {
    /// Takes the commands apart without recursion, as `Held` does for a
    /// spec (`stack.rs`).
    fn drop(&mut self) {
        dismantle_output(self.0.get_mut().unwrap_or_else(PoisonError::into_inner));
    }
}

impl ROutput {
    /// The output. No code panics while holding the lock (a writer
    /// converts first, then assigns), so a poisoned lock holds a whole
    /// output.
    fn lock(&self) -> MutexGuard<'_, ParseOutput> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

impl FromRuby for ParseValue {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Parse::ParseValue")?;
        let class = gem_class_name(ruby, value)?;
        let variant = class.rsplit("::").next().unwrap_or_default().to_owned();
        let parts: RArray = value.funcall("deconstruct", ())?;
        parse_value(&variant, parts.entry(0)?)?
            .ok_or_else(|| wrong_type(ruby, value, "Ferro::UsageLib::Parse::ParseValue"))
    }
}

impl FromRuby for ValueOrigin {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Parse::ValueOrigin")?;
        let parts: RArray = at(ruby, "Parse::ValueOrigin")?.funcall("parts", (value,))?;
        value_origin_of(parts)?
            .ok_or_else(|| wrong_type(ruby, value, "Ferro::UsageLib::Parse::ValueOrigin"))
    }
}

impl FromRuby for TokenRole {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Parse::TokenRole")?;
        let parts: RArray = at(ruby, "Parse::TokenRole")?.funcall("parts", (value,))?;
        token_role_of(ruby, parts)?
            .ok_or_else(|| wrong_type(ruby, value, "Ferro::UsageLib::Parse::TokenRole"))
    }
}

impl FromRuby for Warning {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Warning")?;
        warning(value.funcall("native_members", ())?)
    }
}

impl FromRuby for usage::error::UsageErr {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Error::UsageErr")?;
        let class = gem_class_name(ruby, value)?;
        let path = class.trim_start_matches("Ferro::UsageLib::").to_owned();
        let fields = crate::failure::fields_from(value.funcall("native_fields", ())?)?;
        crate::failure::usage_err_of(&path, &fields).ok_or_else(|| {
            Error::new(
                ruby.exception_type_error(),
                format!("{class} has no Rust value for these fields"),
            )
        })
    }
}

/// A Ruby value of the class at `path`, built with `new` from `args`.
fn build(ruby: &Ruby, path: &str, args: &[Value]) -> Result<Value, Error> {
    at(ruby, path)?.funcall("new", args)
}

/// The constant at `path`.
fn constant(ruby: &Ruby, path: &str) -> Result<Value, Error> {
    at(ruby, path)
}

/// A variant of a `#[non_exhaustive]` enum that a later usage adds, which this
/// gem does not bind: a value of the enum's module whose `debug` is usage's
/// text for it, as `UsageErr`'s falls back to its base class.
fn unrecognized(ruby: &Ruby, path: &str, value: &impl std::fmt::Debug) -> Result<Value, Error> {
    let text = on(ruby, || format!("{value:?}"))?;
    build(ruby, path, &[text.to_ruby(ruby)?])
}

impl ToRuby for ParseValue {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        match self {
            Self::Bool(value) => build(ruby, "Parse::ParseValue::Bool", &[value.to_ruby(ruby)?]),
            Self::String(value) => {
                build(ruby, "Parse::ParseValue::String", &[value.to_ruby(ruby)?])
            }
            Self::MultiBool(value) => build(
                ruby,
                "Parse::ParseValue::MultiBool",
                &[value.to_ruby(ruby)?],
            ),
            Self::MultiString(value) => build(
                ruby,
                "Parse::ParseValue::MultiString",
                &[value.to_ruby(ruby)?],
            ),
        }
    }
}

impl ToRuby for ValueOrigin {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        match self {
            Self::DefaultMissing => constant(ruby, "Parse::ValueOrigin::DefaultMissing"),
            Self::Env(name) => build(ruby, "Parse::ValueOrigin::Env", &[name.to_ruby(ruby)?]),
            Self::Default => constant(ruby, "Parse::ValueOrigin::Default"),
            Self::DefaultIf { selector, when } => build(
                ruby,
                "Parse::ValueOrigin::DefaultIf",
                &[selector.to_ruby(ruby)?, when.to_ruby(ruby)?],
            ),
            _ => unrecognized(ruby, "Parse::ValueOrigin::Unrecognized", self),
        }
    }
}

impl ToRuby for TokenRole {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let data =
            |name: &str, args: &[Value]| build(ruby, &format!("Parse::TokenRole::{name}"), args);
        match self {
            Self::Program => constant(ruby, "Parse::TokenRole::Program"),
            Self::Command { name } => data("Command", &[name.to_ruby(ruby)?]),
            Self::Flag {
                flag,
                spelling,
                negated,
            } => data(
                "Flag",
                &[
                    flag.to_ruby(ruby)?,
                    spelling.to_ruby(ruby)?,
                    negated.to_ruby(ruby)?,
                ],
            ),
            Self::Value {
                flag,
                values,
                attached,
            } => data(
                "Value",
                &[
                    flag.to_ruby(ruby)?,
                    values.to_ruby(ruby)?,
                    attached.to_ruby(ruby)?,
                ],
            ),
            Self::Arg { arg, values } => data("Arg", &[arg.to_ruby(ruby)?, values.to_ruby(ruby)?]),
            Self::Separator => constant(ruby, "Parse::TokenRole::Separator"),
            Self::Builtin { spelling } => data("Builtin", &[spelling.to_ruby(ruby)?]),
            Self::ValueTerminator { ends } => data("ValueTerminator", &[ends.to_ruby(ruby)?]),
            Self::Restart => constant(ruby, "Parse::TokenRole::Restart"),
            Self::UnknownFlag { bound_as } => data("UnknownFlag", &[bound_as.to_ruby(ruby)?]),
            Self::Refused { reason } => data("Refused", &[reason.to_ruby(ruby)?]),
            Self::External => constant(ruby, "Parse::TokenRole::External"),
            Self::Unread => constant(ruby, "Parse::TokenRole::Unread"),
            Self::Sigil { arg, sigil, values } => data(
                "Sigil",
                &[
                    arg.to_ruby(ruby)?,
                    sigil.to_ruby(ruby)?,
                    values.to_ruby(ruby)?,
                ],
            ),
            Self::ClauseSeparator { name } => data("ClauseSeparator", &[name.to_ruby(ruby)?]),
            _ => unrecognized(ruby, "Parse::TokenRole::Unrecognized", self),
        }
    }
}

impl ToRuby for WarningKind {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let name = match self {
            Self::DeprecatedFlag => "DeprecatedFlag",
            Self::DeprecatedCommand => "DeprecatedCommand",
            Self::DeprecatedEnv => "DeprecatedEnv",
            _ => "Other",
        };
        constant(ruby, &format!("WarningKind::{name}"))
    }
}

impl ToRuby for Warning {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        build(
            ruby,
            "Warning",
            &[
                self.kind.to_ruby(ruby)?,
                self.name.to_ruby(ruby)?,
                self.message.to_ruby(ruby)?,
                self.warn_at.to_ruby(ruby)?,
                self.remove_at.to_ruby(ruby)?,
                self.replacement.to_ruby(ruby)?,
            ],
        )
    }
}

/// A Hash of usage's values keyed by flag or argument, in their order.
fn keyed<'a, K: ToRuby + 'a, V: ToRuby + 'a>(
    ruby: &Ruby,
    entries: impl IntoIterator<Item = (&'a K, &'a V)>,
) -> Result<Value, Error> {
    let hash = ruby.hash_new();
    for (key, value) in entries {
        hash.aset(key.to_ruby(ruby)?, value.to_ruby(ruby)?)?;
    }
    hash.freeze();
    Ok(hash.as_value())
}

/// A reader for each of `ParseOutput`'s public fields.
fn output_cmd(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().cmd.to_ruby(ruby)
}

fn output_cmds(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().cmds.to_ruby(ruby)
}

fn output_args(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    keyed(ruby, rb_self.lock().args.iter())
}

fn output_flags(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    keyed(ruby, rb_self.lock().flags.iter())
}

fn output_clauses(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    let hash = ruby.hash_new();
    for (name, instances) in &rb_self.lock().clauses {
        let array = ruby.ary_new();
        for instance in instances {
            array.push(keyed(ruby, instance.iter())?)?;
        }
        array.freeze();
        hash.aset(ruby.str_new(name), array)?;
    }
    hash.freeze();
    Ok(hash.as_value())
}

fn output_clause_flags(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    let hash = ruby.hash_new();
    for (name, instances) in &rb_self.lock().clause_flags {
        let array = ruby.ary_new();
        for instance in instances {
            array.push(keyed(ruby, instance.iter())?)?;
        }
        array.freeze();
        hash.aset(ruby.str_new(name), array)?;
    }
    hash.freeze();
    Ok(hash.as_value())
}

fn output_tokens(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().tokens.to_ruby(ruby)
}

fn output_flag_origins(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    keyed(ruby, rb_self.lock().flag_origins.iter())
}

fn output_arg_origins(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    keyed(ruby, rb_self.lock().arg_origins.iter())
}

fn output_overridden_flags(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    map(ruby, rb_self.lock().overridden_flags.iter())
}

fn output_available_flags(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    map(ruby, rb_self.lock().available_flags.iter())
}

fn output_flag_awaiting_value(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().flag_awaiting_value.to_ruby(ruby)
}

fn output_warnings(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().warnings.to_ruby(ruby)
}

fn output_next_arg(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().next_arg.to_ruby(ruby)
}

fn output_double_dash_seen(rb_self: &ROutput) -> bool {
    rb_self.lock().double_dash_seen
}

fn output_external(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    rb_self.lock().external.to_ruby(ruby)
}

/// `ParseOutput::errors`, each as a failure Ruby raises or holds.
fn output_errors(ruby: &Ruby, output: Value) -> Result<RArray, Error> {
    let output = <&ROutput>::try_convert(output)?;
    let array = ruby.ary_new();
    for error in &output.lock().errors {
        array.push(classify(error).to_ruby(ruby)?)?;
    }
    Ok(array)
}

/// `ParseOutput::is_mounted_flag`, by the flag's `Arc` (`src/parse.rs:469-473`).
fn output_is_mounted_flag(ruby: &Ruby, output: Value, flag: Value) -> Result<bool, Error> {
    let output = <&ROutput>::try_convert(output)?;
    let flag = <&RFlag>::try_convert(flag)?;
    let flag = flag.0.get(ruby)?;
    on(ruby, move || output.lock().is_mounted_flag(&flag))
}

/// `ParseOutput::completion_flags` (`src/parse.rs:503-523`).
fn output_completion_flags(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    let flags = on(ruby, move || rb_self.lock().completion_flags())?;
    map(ruby, flags.iter())
}

/// `ParseOutput::as_env` (`src/parse.rs:5663-5703`).
fn output_as_env(ruby: &Ruby, rb_self: &ROutput) -> Result<Value, Error> {
    let env = on(ruby, move || rb_self.lock().as_env())?;
    map(ruby, env.iter())
}

/// `impl Debug for ParseOutput` (`src/parse.rs:5762-5817`).
fn output_debug(ruby: &Ruby, rb_self: &ROutput) -> Result<String, Error> {
    let levels = rb_self.lock().levels();
    crate::over(ruby, levels, move || format!("{:?}", *rb_self.lock()))
}

/// What a parse does: `Parser::parse`, `explain`, or `explain_refused`
/// (`src/parse.rs:781-845`), or the free `parse_partial` and
/// `parse_partial_for_completion` (`:1259-1283`).
#[derive(Clone, Copy)]
enum Mode {
    Parse,
    Explain,
    ExplainRefused,
    Partial,
    PartialForCompletion,
}

/// What a parse ended with: its output, the `miette::Error` it raised, or
/// the tokens `explain_refused` gives back.
enum Outcome {
    Output(Box<ParseOutput>),
    Refused(Vec<TokenBinding>),
}

/// The parser's options, as Ruby's `Parser` keeps them.
struct Options {
    env: Option<HashMap<String, String>>,
    mount_outputs: Option<HashMap<String, String>>,
    run_commands: bool,
}

/// The panic usage raises for a mount whose `run` is not valid shell
/// words, once a global flag precedes the mounted command: `expect`'s
/// message and the `Debug` text of usage's `shell_words::ParseError`
/// (`src/spec/cmd.rs:1184-1185`, `src/shell_words.rs:9`). No other code in
/// usage writes it, so the gem tells the panic apart by this whole message
/// and raises `ArgumentError` with it, as the error rule has it for a panic
/// no check before the call can find. No check can: the `run` may come from
/// a mount command's output, which usage reads only after it runs that
/// command, and whether a global flag lands before a given command is what
/// the parse works out as it walks the line. A check of the spec alone would
/// refuse too much, since without a global flag the same `run` goes to
/// `sh -c`, which accepts some strings `shell_words` refuses. A usage-lib
/// release that rewords this panic changes what the gem must match.
pub const MOUNT_PANIC: &str = "mount command should be valid shell syntax: ParseError";

/// Runs a parse of `input` by `spec` in `mode`, raising `ArgumentError`
/// with the panic's text for a mount whose `run` is not valid shell words
/// (`MOUNT_PANIC`), and the gem's base `Error` for any other panic.
fn run(spec: &Spec, options: Options, input: &[String], mode: Mode) -> Result<Outcome, Failure> {
    crate::capture(|| parse_in(spec, options, input, mode)).unwrap_or_else(|panic| {
        Err(if panic.0 == MOUNT_PANIC {
            Failure::refused(&panic)
        } else {
            Failure::panicked(&panic)
        })
    })
}

/// Runs a parse of `input` by `spec` in `mode`.
fn parse_in(
    spec: &Spec,
    options: Options,
    input: &[String],
    mode: Mode,
) -> Result<Outcome, Failure> {
    let mut parser = usage::Parser::new(spec);
    if let Some(env) = options.env {
        parser = parser.with_env(env);
    }
    if let Some(outputs) = options.mount_outputs {
        parser = parser.with_mount_outputs(outputs);
    }
    if !options.run_commands {
        parser = parser.without_running_commands();
    }
    let miette = |error: usage::miette::Error| classify_miette(&error);
    match mode {
        Mode::Parse => parser
            .parse(input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
        Mode::Explain => parser
            .explain(input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
        Mode::ExplainRefused => Ok(parser
            .explain_refused(input)
            .map_or_else(Outcome::Refused, |output| Outcome::Output(Box::new(output)))),
        Mode::Partial => usage::parse::parse_partial(spec, input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
        Mode::PartialForCompletion => usage::parse::parse_partial_for_completion(spec, input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
    }
}

/// `Native.parse(spec, env, mount_outputs, run_commands, input, mode)`:
/// `[:ok, output]`, `[:refused, tokens]`, or the failure of the
/// `miette::Error` the parse raised.
fn parse(
    ruby: &Ruby,
    spec: Value,
    env: Option<HashMap<String, String>>,
    mount_outputs: Option<HashMap<String, String>>,
    run_commands: bool,
    input: Vec<String>,
    mode: Symbol,
) -> Result<RArray, Error> {
    let spec = <&RSpec>::try_convert(spec)?.0.get(ruby)?;
    let mode = match mode.name()?.as_ref() {
        "parse" => Mode::Parse,
        "explain" => Mode::Explain,
        "explain_refused" => Mode::ExplainRefused,
        "parse_partial" => Mode::Partial,
        _ => Mode::PartialForCompletion,
    };
    let options = Options {
        env,
        mount_outputs,
        run_commands,
    };
    let levels = spec.levels();
    let outcome = gvl::released(ruby, levels, move || run(&spec, options, &input, mode))?;
    match outcome {
        Ok(Outcome::Refused(tokens)) => Ok(ruby.ary_new_from_values(&[
            ruby.to_symbol("refused").as_value(),
            list(ruby, tokens.iter())?,
        ])),
        other => settle(ruby, other, |ruby, outcome| match outcome {
            Outcome::Output(output) => Ok(ruby.obj_wrap(ROutput(Mutex::new(*output))).as_value()),
            Outcome::Refused(tokens) => list(ruby, tokens.iter()),
        }),
    }
}

/// `multicall_basename` and `multicall_applet` (`src/parse.rs:1284-1317`).
fn multicall_basename(ruby: &Ruby, argv0: RString) -> Result<String, Error> {
    let argv0 = argv0.to_string()?;
    on(ruby, move || {
        usage::parse::multicall_basename(&argv0).to_owned()
    })
}

fn multicall_applet(
    ruby: &Ruby,
    argv0: RString,
    name: RString,
    bin: Option<RString>,
) -> Result<Option<String>, Error> {
    let (argv0, name) = (argv0.to_string()?, name.to_string()?);
    let bin = bin.map(RString::to_string).transpose()?;
    on(ruby, move || {
        usage::parse::multicall_applet(&argv0, &name, bin.as_deref()).map(str::to_owned)
    })
}

/// `available_flags(chain)` (`src/parse.rs:217-264`).
fn available_flags(ruby: &Ruby, chain: RArray) -> Result<Value, Error> {
    let chain = chain
        .into_iter()
        .map(|command| <&RCommand>::try_convert(command).and_then(|held| held.0.get(ruby)))
        .collect::<Result<Vec<_>, _>>()?;
    let flags = on(ruby, move || {
        usage::available_flags(&chain.iter().map(|command| &**command).collect::<Vec<_>>())
    })?;
    flags.to_ruby(ruby)
}

/// The `ParseValue` a Ruby variant's parts stand for: `[variant, value]`.
fn parse_value(variant: &str, value: Value) -> Result<Option<ParseValue>, Error> {
    Ok(Some(match variant {
        "Bool" => ParseValue::Bool(bool::try_convert(value)?),
        "String" => ParseValue::String(String::try_convert(value)?),
        "MultiBool" => ParseValue::MultiBool(Vec::<bool>::try_convert(value)?),
        "MultiString" => ParseValue::MultiString(Vec::<String>::try_convert(value)?),
        _ => return Ok(None),
    }))
}

/// `ParseValue`'s `Display` and derived `Debug` (`src/parse.rs:524-531`,
/// `:5705-5714`).
fn parse_value_text(
    ruby: &Ruby,
    variant: RString,
    value: Value,
    debug: bool,
) -> Result<Value, Error> {
    let variant = variant.to_string()?;
    let Some(value) = parse_value(&variant, value)? else {
        return Ok(ruby.qnil().as_value());
    };
    let text = on(ruby, move || {
        if debug {
            format!("{value:?}")
        } else {
            value.to_string()
        }
    })?;
    Ok(ruby.str_new(&text).as_value())
}

/// `ValueOrigin`'s derived `Debug` (`src/parse.rs:276-309`), from a
/// variant's parts.
fn value_origin_debug(ruby: &Ruby, parts: RArray) -> Result<Value, Error> {
    let Some(origin) = value_origin_of(parts)? else {
        return Ok(ruby.qnil().as_value());
    };
    let text = on(ruby, move || format!("{origin:?}"))?;
    Ok(ruby.str_new(&text).as_value())
}

/// The `ValueOrigin` a variant's parts stand for, or `None`.
fn value_origin_of(parts: RArray) -> Result<Option<ValueOrigin>, Error> {
    let variant: String = parts.entry(0)?;
    Ok(Some(match variant.as_str() {
        "DefaultMissing" => ValueOrigin::DefaultMissing,
        "Default" => ValueOrigin::Default,
        "Env" => ValueOrigin::Env(parts.entry(1)?),
        "DefaultIf" => ValueOrigin::DefaultIf {
            selector: parts.entry(1)?,
            when: parts.entry(2)?,
        },
        _ => return Ok(None),
    }))
}

/// `TokenRole`'s derived `Debug` (`src/parse.rs:310-374`), from a
/// variant's parts, the flags and arguments being those Ruby holds.
fn token_role_debug(ruby: &Ruby, parts: RArray) -> Result<Value, Error> {
    let Some(role) = token_role_of(ruby, parts)? else {
        return Ok(ruby.qnil().as_value());
    };
    let text = on(ruby, move || format!("{role:?}"))?;
    Ok(ruby.str_new(&text).as_value())
}

/// The `TokenRole` a variant's parts stand for, or `None`; its flags and
/// arguments are those Ruby holds, by their `Arc`.
fn token_role_of(ruby: &Ruby, parts: RArray) -> Result<Option<TokenRole>, Error> {
    let variant: String = parts.entry(0)?;
    let flag = |at: isize| -> Result<Arc<SpecFlag>, Error> {
        <&RFlag>::try_convert(parts.entry(at)?)?.0.get(ruby)
    };
    let arg = |at: isize| -> Result<Arc<SpecArg>, Error> {
        <&RArg>::try_convert(parts.entry(at)?)?.0.get(ruby)
    };
    Ok(Some(match variant.as_str() {
        "Program" => TokenRole::Program,
        "Command" => TokenRole::Command {
            name: parts.entry(1)?,
        },
        "Flag" => TokenRole::Flag {
            flag: flag(1)?,
            spelling: parts.entry(2)?,
            negated: parts.entry(3)?,
        },
        "Value" => TokenRole::Value {
            flag: flag(1)?,
            values: parts.entry(2)?,
            attached: parts.entry(3)?,
        },
        "Arg" => TokenRole::Arg {
            arg: arg(1)?,
            values: parts.entry(2)?,
        },
        "Separator" => TokenRole::Separator,
        "Builtin" => TokenRole::Builtin {
            spelling: parts.entry(1)?,
        },
        "ValueTerminator" => TokenRole::ValueTerminator {
            ends: parts.entry(1)?,
        },
        "Restart" => TokenRole::Restart,
        "UnknownFlag" => TokenRole::UnknownFlag {
            bound_as: match parts.entry::<Option<Value>>(1)? {
                Some(value) => Some(<&RArg>::try_convert(value)?.0.get(ruby)?),
                None => None,
            },
        },
        "Refused" => TokenRole::Refused {
            reason: parts.entry(1)?,
        },
        "External" => TokenRole::External,
        "Unread" => TokenRole::Unread,
        "Sigil" => TokenRole::Sigil {
            arg: arg(1)?,
            sigil: parts.entry(2)?,
            values: parts.entry(3)?,
        },
        "ClauseSeparator" => TokenRole::ClauseSeparator {
            name: parts.entry(1)?,
        },
        _ => return Ok(None),
    }))
}

/// The `Warning` a Ruby `Warning`'s members stand for.
fn warning(members: RArray) -> Result<Warning, Error> {
    let kind = match members.entry::<String>(0)?.as_str() {
        "DeprecatedFlag" => WarningKind::DeprecatedFlag,
        "DeprecatedCommand" => WarningKind::DeprecatedCommand,
        "DeprecatedEnv" => WarningKind::DeprecatedEnv,
        _ => WarningKind::Other,
    };
    Ok(Warning {
        kind,
        name: members.entry(1)?,
        message: members.entry(2)?,
        warn_at: members.entry(3)?,
        remove_at: members.entry(4)?,
        replacement: members.entry(5)?,
    })
}

/// `Warning::render` and the derived `Debug` (`src/warn.rs:13-110`), and
/// `warn::render` (`:175-177`), from Ruby warnings' members.
fn warning_text(ruby: &Ruby, members: RArray, debug: bool) -> Result<String, Error> {
    let warning = warning(members)?;
    on(ruby, move || {
        if debug {
            format!("{warning:?}")
        } else {
            warning.render()
        }
    })
}

fn warnings_render(ruby: &Ruby, warnings: RArray) -> Result<String, Error> {
    let warnings = warnings
        .into_iter()
        .map(|members| warning(RArray::try_convert(members)?))
        .collect::<Result<Vec<_>, _>>()?;
    on(ruby, move || usage::warn::render(&warnings))
}

/// `Warning::flag`, `command`, and `env` (`src/warn.rs:46-93`).
fn warning_new(
    ruby: &Ruby,
    kind: Symbol,
    name: RString,
    message: Option<String>,
    warn_at: Option<String>,
    remove_at: Option<String>,
) -> Result<Value, Error> {
    let name = name.to_string()?;
    let kind = kind.name()?.into_owned();
    // `env` takes the name and the replacement, which Ruby passes as the
    // message.
    let warning = on(ruby, move || match kind.as_str() {
        "flag" => Warning::flag(name, message, warn_at, remove_at),
        "command" => Warning::command(name, message, warn_at, remove_at),
        _ => Warning::env(name, message),
    })?;
    warning.to_ruby(ruby)
}

/// `warn::version_reaches`, `compare`, and `retain_reached`'s test
/// (`src/warn.rs:112-172`).
fn version_reaches(
    ruby: &Ruby,
    current: Option<String>,
    warn_at: Option<String>,
) -> Result<bool, Error> {
    on(ruby, move || {
        usage::warn::version_reaches(current.as_deref(), warn_at.as_deref())
    })
}

fn version_compare(ruby: &Ruby, a: RString, b: RString) -> Result<Option<i8>, Error> {
    let (a, b) = (a.to_string()?, b.to_string()?);
    on(ruby, move || {
        usage::warn::compare(&a, &b).map(|order| order as i8)
    })
}

/// `WarningKind`'s `Default`.
fn warning_kind_default(ruby: &Ruby) -> Result<Value, Error> {
    WarningKind::default().to_ruby(ruby)
}

/// A writer for each of `ParseOutput`'s public fields: the Ruby value converted
/// as a model writer converts it, then stored. A frozen output raises `FrozenError`.
macro_rules! output_writers {
    ($class:expr, [$($field:ident),* $(,)?]) => {{
        $({
            fn writer(ruby: &Ruby, rb_self: Obj<ROutput>, value: Value) -> Result<Value, Error> {
                rb_self.check_frozen()?;
                let converted = field_value(ruby, value, |output: &ParseOutput| &output.$field)?;
                rb_self.lock().$field = converted;
                Ok(value)
            }
            $class.define_method(concat!(stringify!($field), "="), method!(writer, 1))?;
        })*
    }};
}

fn readers(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let parse = usage.define_module("Parse")?;
    let output = parse.define_class("ParseOutput", ruby.class_object())?;
    output.undef_default_alloc_func();
    output.define_method("cmd", method!(output_cmd, 0))?;
    output.define_method("cmds", method!(output_cmds, 0))?;
    output.define_method("args", method!(output_args, 0))?;
    output.define_method("clauses", method!(output_clauses, 0))?;
    output.define_method("clause_flags", method!(output_clause_flags, 0))?;
    output.define_method("flags", method!(output_flags, 0))?;
    output.define_method("tokens", method!(output_tokens, 0))?;
    output.define_method("flag_origins", method!(output_flag_origins, 0))?;
    output.define_method("arg_origins", method!(output_arg_origins, 0))?;
    output.define_method("overridden_flags", method!(output_overridden_flags, 0))?;
    output.define_method("available_flags", method!(output_available_flags, 0))?;
    output.define_method(
        "flag_awaiting_value",
        method!(output_flag_awaiting_value, 0),
    )?;
    output.define_method("warnings", method!(output_warnings, 0))?;
    output.define_method("next_arg", method!(output_next_arg, 0))?;
    output.define_method("double_dash_seen", method!(output_double_dash_seen, 0))?;
    output.define_method("external", method!(output_external, 0))?;
    output.define_method("completion_flags", method!(output_completion_flags, 0))?;
    output.define_method("as_env", method!(output_as_env, 0))?;
    output.define_method("debug", method!(output_debug, 0))?;

    output_writers!(
        output,
        [
            cmd,
            cmds,
            args,
            clauses,
            clause_flags,
            flags,
            tokens,
            flag_origins,
            arg_origins,
            overridden_flags,
            available_flags,
            flag_awaiting_value,
            errors,
            warnings,
            next_arg,
            double_dash_seen,
            external
        ]
    );
    Ok(())
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    readers(ruby, usage)?;
    native.define_singleton_method("parse", function!(parse, 6))?;
    native.define_singleton_method("output_errors", function!(output_errors, 1))?;
    native.define_singleton_method(
        "output_is_mounted_flag",
        function!(output_is_mounted_flag, 2),
    )?;
    native.define_singleton_method("multicall_basename", function!(multicall_basename, 1))?;
    native.define_singleton_method("multicall_applet", function!(multicall_applet, 3))?;
    native.define_singleton_method("available_flags", function!(available_flags, 1))?;
    native.define_singleton_method("parse_value_text", function!(parse_value_text, 3))?;
    native.define_singleton_method("value_origin_debug", function!(value_origin_debug, 1))?;
    native.define_singleton_method("token_role_debug", function!(token_role_debug, 1))?;
    native.define_singleton_method("warning_text", function!(warning_text, 2))?;
    native.define_singleton_method("warnings_render", function!(warnings_render, 1))?;
    native.define_singleton_method("warning_new", function!(warning_new, 5))?;
    native.define_singleton_method("version_reaches", function!(version_reaches, 2))?;
    native.define_singleton_method("version_compare", function!(version_compare, 2))?;
    native.define_singleton_method("warning_kind_default", function!(warning_kind_default, 0))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;

    use usage::Spec;

    use std::sync::Mutex;

    use super::{run, Failure, Mode, Options, ROutput, MOUNT_PANIC};
    use crate::stack::nested_command;
    use crate::{capture, Panic};

    /// usage-lib's `Drop` recurses once per level of the commands a parse
    /// answers, so a thread with a 1 MiB stack could not drop output that
    /// holds a command 100,000 levels deep (a level takes over a kilobyte
    /// of the stack, so that is over 100 MiB). The stack is not smaller
    /// because a debug build on Windows needs over 64 KiB to drop output
    /// of any depth, even one command deep.
    #[test]
    fn parse_output_drops_its_commands_without_recursion() {
        let mut output = usage::parse::parse_partial(&Spec::default(), &[]).unwrap();
        output.cmds = vec![nested_command(100_000)];
        output.cmd = nested_command(100_000);
        let output = ROutput(Mutex::new(output));
        let dropped = std::thread::Builder::new()
            .stack_size(1 << 20)
            .spawn(move || drop(output))
            .unwrap()
            .join();
        assert!(dropped.is_ok());
    }

    /// A spec with a global flag and a mount whose `run` is not valid shell
    /// words, the case of usage's `src/spec/cmd.rs:1184-1185`.
    fn unsplittable() -> Spec {
        "bin \"ex\"\nflag \"--g\" global=#true\ncmd \"m\" { mount run=\"echo 'unterminated\" }\n"
            .parse()
            .unwrap()
    }

    /// Options that hand the mount no output, so no command runs: usage
    /// splits the `run` before it looks the output up.
    fn options() -> Options {
        Options {
            env: Some(HashMap::new()),
            mount_outputs: Some(HashMap::new()),
            run_commands: false,
        }
    }

    fn line(words: &[&str]) -> Vec<String> {
        words.iter().map(|word| (*word).to_owned()).collect()
    }

    /// The refusal's text is the real panic's, so a usage release that
    /// rewords it, or stops panicking, fails here.
    #[test]
    fn the_mount_panic_is_usages() {
        let spec = unsplittable();
        let real = capture(|| {
            usage::Parser::new(&spec)
                .with_env(HashMap::new())
                .with_mount_outputs(HashMap::new())
                .parse(&line(&["ex", "--g", "m"]))
                .is_ok()
        });

        assert_eq!(real, Err(Panic(MOUNT_PANIC.to_owned())));
    }

    #[test]
    fn a_parse_that_reaches_it_is_refused_with_its_text() {
        for mode in [Mode::Parse, Mode::Explain, Mode::ExplainRefused] {
            let failure = run(&unsplittable(), options(), &line(&["ex", "--g", "m"]), mode).err();

            assert_eq!(
                failure,
                Some(Failure::refused(&Panic(MOUNT_PANIC.to_owned())))
            );
        }
    }

    /// Without a global flag usage hands the `run` to `sh` whole, and with
    /// no output given it says so: nothing is refused.
    #[test]
    fn without_a_global_flag_nothing_is_refused() {
        let failure = run(&unsplittable(), options(), &line(&["ex", "m"]), Mode::Parse).err();

        assert_eq!(
            failure.map(|failure| failure.path),
            Some("Miette::Error".to_owned())
        );
    }
}
