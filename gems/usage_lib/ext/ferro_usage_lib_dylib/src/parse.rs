// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! What a parse answers (usage-lib 7.6.0 `src/parse.rs`), and usage's
//! `Warning` (`src/warn.rs`), as Ruby holds them.
//!
//! usage's `ParseOutput` is held whole by a Ruby `ParseOutput`, and its
//! `ParseValue`, `ValueOrigin`, `TokenRole`, and `Warning` are Ruby values.

use std::sync::{Arc, MutexGuard};

use ferro_usage_lib_core::parse::Output;
use magnus::{prelude::*, Error, RArray, Ruby, TryConvert, Value};
use usage::parse::{ParseOutput, ParseValue, TokenRole, ValueOrigin};
use usage::{SpecArg, SpecFlag, Warning, WarningKind};

use crate::from_ruby::{gem_class_name, instance, wrong_type, FromRuby};
use crate::native::{RArg, RFlag};
use crate::raise::on;
use crate::to_ruby::{at, ToRuby};

/// `Ferro::UsageLib::ParseOutput`, holding usage's output of a parse.
///
/// It is the caller's own, with a writer per field. usage's `ParseOutput` is not `Clone`, so the class has no
/// allocator, and `dup` and another Ractor's copy raise, as for `Parser`.
#[magnus::wrap(
    class = "Ferro::UsageLib::Parse::ParseOutput",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct ROutput(pub Output);

impl ROutput {
    /// The output (`ferro_usage_lib_core::parse::Output`).
    pub fn lock(&self) -> MutexGuard<'_, ParseOutput> {
        self.0.lock()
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

impl FromRuby for WarningKind {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let name: String = instance(ruby, value, "WarningKind")?.funcall("name", ())?;
        Ok(warning_kind(&name))
    }
}

/// The `WarningKind` variant named `name`.
fn warning_kind(name: &str) -> WarningKind {
    match name {
        "DeprecatedFlag" => WarningKind::DeprecatedFlag,
        "DeprecatedCommand" => WarningKind::DeprecatedCommand,
        "DeprecatedEnv" => WarningKind::DeprecatedEnv,
        _ => WarningKind::Other,
    }
}

impl FromRuby for Warning {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Warning")?;
        warning(value.funcall("native_members", ())?)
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

/// The `ParseValue` a Ruby variant's parts stand for: `[variant, value]`.
///
/// # Errors
///
/// The error magnus raises for a part that is not what its variant holds.
pub fn parse_value(variant: &str, value: Value) -> Result<Option<ParseValue>, Error> {
    Ok(Some(match variant {
        "Bool" => ParseValue::Bool(bool::try_convert(value)?),
        "String" => ParseValue::String(String::try_convert(value)?),
        "MultiBool" => ParseValue::MultiBool(Vec::<bool>::try_convert(value)?),
        "MultiString" => ParseValue::MultiString(Vec::<String>::try_convert(value)?),
        _ => return Ok(None),
    }))
}

/// The `ValueOrigin` a variant's parts stand for, or `None`.
///
/// # Errors
///
/// The error magnus raises for a part that is not what its variant holds.
pub fn value_origin_of(parts: RArray) -> Result<Option<ValueOrigin>, Error> {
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

/// The `TokenRole` a variant's parts stand for, or `None`; its flags and
/// arguments are those Ruby holds, by their `Arc`.
///
/// # Errors
///
/// The error magnus raises for a part that is not what its variant holds.
pub fn token_role_of(ruby: &Ruby, parts: RArray) -> Result<Option<TokenRole>, Error> {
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
///
/// # Errors
///
/// The error magnus raises for a part that is not what its variant holds.
pub fn warning(members: RArray) -> Result<Warning, Error> {
    Ok(Warning {
        kind: warning_kind(&members.entry::<String>(0)?),
        name: members.entry(1)?,
        message: members.entry(2)?,
        warn_at: members.entry(3)?,
        remove_at: members.entry(4)?,
        replacement: members.entry(5)?,
    })
}
