// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `usage::parse` (usage-lib 7.6.0 `src/parse.rs`): `Parser`, its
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

use ferro_usage_lib_core::parse::{run, Mode, Options, Outcome, Output};
use ferro_usage_lib_dylib::from_ruby::field_value;
use ferro_usage_lib_dylib::native::{RCommand, RFlag};
use ferro_usage_lib_dylib::parse::{parse_value, token_role_of, value_origin_of, warning, ROutput};
use ferro_usage_lib_dylib::spec::RSpec;
use ferro_usage_lib_dylib::to_ruby::{list, map, ToRuby};
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RModule, RString, Ruby, Symbol,
    TryConvert, Value,
};
use usage::parse::ParseOutput;
use usage::{Warning, WarningKind};

use crate::failure::{classify, Tagged};
use crate::stack::Nested;
use crate::{gvl, on, settle};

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
            Outcome::Output(output) => Ok(ruby.obj_wrap(ROutput(Output::new(*output))).as_value()),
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

/// `TokenRole`'s derived `Debug` (`src/parse.rs:310-374`), from a
/// variant's parts, the flags and arguments being those Ruby holds.
fn token_role_debug(ruby: &Ruby, parts: RArray) -> Result<Value, Error> {
    let Some(role) = token_role_of(ruby, parts)? else {
        return Ok(ruby.qnil().as_value());
    };
    let text = on(ruby, move || format!("{role:?}"))?;
    Ok(ruby.str_new(&text).as_value())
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
