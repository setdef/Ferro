// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The conversions, both ways, between usage's values and the Ruby objects
//! that stand for them, for another gem's Rust
//! (`gems/usage_lib/docs/contributors/design.md`, "Values in another gem").
//!
//! ferro-usage_lib's extension reads a field and writes one with the same
//! conversions (`FromRuby`, `ToRuby`), so the gem's tests are tests of these
//! too. A field that a Ruby reader answers is frozen, since Rust's `&` lets a
//! caller read it and not write it. What `into_ruby` answers is the caller's.

use std::hint::black_box;
use std::sync::Arc;

use ferro_usage_lib_core::parse::Output;
use ferro_usage_lib_core::stack::Nested;
use magnus::{prelude::*, Error, Ruby, TryConvert, Value};
use usage::error::{EnumParseError, UsageErr};
use usage::miette::{self, MietteError, NamedSource, SourceOffset, SourceSpan};
use usage::parse::{ParseOutput, ParseValue, TokenBinding, TokenRole, ValueOrigin};
use usage::spec::cmd::{SpecExample, SpecHeading};
use usage::spec::config::{
    SpecConfig, SpecConfigChoice, SpecConfigFile, SpecConfigFileScope, SpecConfigMerge,
    SpecConfigProp, SpecConfigScope, SpecConfigSource, SpecConfigValue,
};
use usage::spec::config_type::{Base, SpecConfigType};
use usage::spec::data_types::SpecDataTypes;
use usage::spec::flagset::{SpecFlagSet, SpecUse};
use usage::{
    Framing, Selector, Spec, SpecAdmonition, SpecAdmonitionKind, SpecArg, SpecArgBuilder,
    SpecChoice, SpecChoiceAlias, SpecChoices, SpecClause, SpecCommand, SpecCommandBuilder,
    SpecCommandEffect, SpecComplete, SpecDefaultIf, SpecDoubleDashChoices, SpecEnv, SpecExitCode,
    SpecFlag, SpecFlagAction, SpecFlagBuilder, SpecGroup, SpecMount, SpecOutput, SpecRequiredIfEq,
    SpecRequiresIf, SpecUnknownEnv, SpecView, UnknownFlags, Warning, WarningKind,
};

use crate::builder::{Builder, RArgBuilder, RCommandBuilder, RFlagBuilder};
use crate::from_ruby::FromRuby;
use crate::gvl::released;
use crate::native::{
    owned, owned_shared, RArg, RChoices, RClause, RCommand, RComplete, RConfig, RConfigChoice,
    RConfigFile, RConfigProp, RConfigSource, REnv, RExample, RExitCode, RFlag, RFlagSet, RGroup,
    RHeading, RMount, ROutput as RSpecOutput, RToken, RUnknownEnv, RUse, RView, Wraps,
};
use crate::parse::ROutput;
use crate::parser::Parsing;
use crate::raise::{exception, Raise};
use crate::spec::RSpec;
use crate::to_ruby::ToRuby;

/// A type of usage's that a Ruby object of ferro-usage_lib's stands for.
pub trait RubyValue: Sized {
    /// The crate's value that `value` stands for, with every field `value`
    /// has. An instance of a subclass stands for what its class does.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, worded as Ruby words a
    /// wrong argument's.
    fn from_ruby(value: Value) -> Result<Self, Error>;

    /// The Ruby object that stands for `self`, with every field `self` has,
    /// as the caller's own: unfrozen, unless its class freezes each instance.
    ///
    /// # Errors
    ///
    /// An exception raised as Ruby makes the object, such as one that an
    /// interrupt raises.
    fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error>;
}

/// A type whose Ruby object holds usage's value, which `read` lends.
pub trait Lent: Sized {
    /// Runs `work` on the value `value` holds, where it is, with the GVL
    /// released, on a large stack when its commands nest deeply.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object of another class, `Ferro::UsageLib::Error`
    /// for a panic in `work`, or the exception of an interrupt that raised,
    /// which takes effect once `work` ends.
    fn read<R: Send>(
        ruby: &Ruby,
        value: Value,
        work: impl FnOnce(&Self) -> R + Send,
    ) -> Result<R, Error>;
}

/// The types whose Ruby object holds the value in an `Arc`. A copy is made on
/// a large stack where it nests deeply, since usage's `Clone` recurses.
/// usage's `Drop` recurses too, so a caller that needs only to read a deep
/// spec uses `Lent::read`.
macro_rules! held {
    ($($type:ty => $wrapper:ty),+ $(,)?) => {$(
        impl RubyValue for $type {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                <Self as FromRuby>::from_ruby(&Ruby::get_with(value), value)
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                Ok(owned::<$wrapper>(ruby, self))
            }
        }

        /// The value as the object holds it now, which a later write to the
        /// object never changes, so nothing is copied.
        impl RubyValue for Arc<$type> {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                <&$wrapper>::try_convert(value)?.held().get(&Ruby::get_with(value))
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                Ok(owned_shared::<$wrapper>(ruby, self))
            }
        }

        impl Lent for $type {
            fn read<R: Send>(
                ruby: &Ruby,
                value: Value,
                work: impl FnOnce(&Self) -> R + Send,
            ) -> Result<R, Error> {
                let held = <Arc<Self> as RubyValue>::from_ruby(value)?;
                released(ruby, held.levels(), || work(&held))?
                    .map_err(|panic| panic.into_error(ruby))
            }
        }
    )+};
}

held! {
    Spec => RSpec,
    SpecCommand => RCommand,
    SpecFlag => RFlag,
    SpecArg => RArg,
    SpecChoices => RChoices,
    SpecClause => RClause,
    SpecComplete => RComplete,
    SpecExample => RExample,
    SpecHeading => RHeading,
    SpecExitCode => RExitCode,
    SpecEnv => REnv,
    SpecGroup => RGroup,
    SpecMount => RMount,
    SpecOutput => RSpecOutput,
    SpecUnknownEnv => RUnknownEnv,
    SpecView => RView,
    SpecFlagSet => RFlagSet,
    SpecUse => RUse,
    SpecConfig => RConfig,
    SpecConfigSource => RConfigSource,
    SpecConfigFile => RConfigFile,
    SpecConfigChoice => RConfigChoice,
    SpecConfigProp => RConfigProp,
    TokenBinding => RToken,
}

/// The types that a Ruby value of their own stands for, by the conversions
/// that a field of the type has.
macro_rules! plain {
    ($($type:ty),+ $(,)?) => {$(
        impl RubyValue for $type {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                <Self as FromRuby>::from_ruby(&Ruby::get_with(value), value)
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                self.to_ruby(ruby)
            }
        }
    )+};
}

plain! {
    SpecAdmonition, SpecAdmonitionKind, SpecChoice, SpecChoiceAlias, SpecCommandEffect,
    SpecDefaultIf, SpecDoubleDashChoices, SpecFlagAction, SpecRequiredIfEq, SpecRequiresIf,
    SpecDataTypes, SpecConfigFileScope, SpecConfigMerge, SpecConfigScope, SpecConfigValue, Base,
    SpecConfigType, Framing, Selector, UnknownFlags, ParseValue, ValueOrigin, TokenRole, Warning,
    WarningKind, Parsing, SourceSpan, SourceOffset, NamedSource<String>,
    usage::complete::CompleteOptions, usage::sdk::SdkLanguage, usage::sdk::SdkOptions,
    usage::sdk::SdkFile, usage::sdk::SdkOutput, usage::go::GoOptions, usage::go::ValueType,
}

#[cfg(feature = "cli-help")]
plain!(usage::docs::cli::Style);

#[cfg(feature = "markdown")]
plain!(
    usage::docs::markdown::MarkdownTemplate,
    usage::docs::markdown::MarkdownTheme
);

/// usage's errors, each a Ruby exception. `UsageErr` has no `Clone`, and one
/// that holds tera's error can't be rebuilt, so take such an exception as an
/// `Arc<UsageErr>`, which every one can be.
macro_rules! errors {
    ($($type:ty),+ $(,)?) => {$(
        impl RubyValue for $type {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                <Self as FromRuby>::from_ruby(&Ruby::get_with(value), value)
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                exception(ruby, &self.failure())
            }
        }
    )+};
}

errors!(
    UsageErr,
    Arc<UsageErr>,
    EnumParseError,
    MietteError,
    miette::Error
);

/// usage's builders, each by a copy. One that `build` used up raises
/// `IOError`, as Rust's move out of it would not compile.
macro_rules! builders {
    ($($type:ty => $wrapper:ident),+ $(,)?) => {$(
        impl RubyValue for $type {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                <&$wrapper>::try_convert(value)?.0.copy(&Ruby::get_with(value), $wrapper::CLASS)
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                Ok(ruby.obj_wrap($wrapper(Builder::ready(self))).as_value())
            }
        }
    )+};
}

builders! {
    SpecFlagBuilder => RFlagBuilder,
    SpecArgBuilder => RArgBuilder,
    SpecCommandBuilder => RCommandBuilder,
}

/// usage's renderers, each by a copy, made and dropped on a large stack where
/// the spec it holds nests deeply.
#[cfg(any(feature = "markdown", feature = "manpage"))]
macro_rules! renderers {
    ($type:ty => $wrapper:path) => {
        impl RubyValue for ferro_usage_lib_core::renderer::Rendering<$type> {
            fn from_ruby(value: Value) -> Result<Self, Error> {
                let held = <&$wrapper>::try_convert(value)?;
                let levels = held.0.levels();
                let copy =
                    crate::raise::over(&Ruby::get_with(value), levels, || held.0.lock().clone())?;
                Ok(Self::new(copy, levels))
            }

            fn into_ruby(self, ruby: &Ruby) -> Result<Value, Error> {
                Ok(ruby.obj_wrap($wrapper(self)).as_value())
            }
        }
    };
}

#[cfg(feature = "markdown")]
renderers!(usage::docs::markdown::MarkdownRenderer => crate::markdown::RMarkdown);

#[cfg(feature = "manpage")]
renderers!(usage::docs::manpage::ManpageRenderer => crate::manpage::RManpage);

/// A Ruby `ParseOutput` that holds `output`. usage's has no `Clone`, so no
/// function gives one back from Ruby whole; `Lent::read` lends it.
#[must_use]
pub fn output_into_ruby(ruby: &Ruby, output: ParseOutput) -> Value {
    ruby.obj_wrap(ROutput(Output::new(output))).as_value()
}

impl Lent for ParseOutput {
    fn read<R: Send>(
        ruby: &Ruby,
        value: Value,
        work: impl FnOnce(&Self) -> R + Send,
    ) -> Result<R, Error> {
        let held = <&ROutput>::try_convert(value)?;
        let levels = held.lock().levels();
        let read = released(ruby, levels, || work(&held.lock()))?;
        // The object stays on this stack, where Ruby's garbage collector
        // finds it, until the work that borrows from it has ended.
        black_box(value);
        read.map_err(|panic| panic.into_error(ruby))
    }
}
