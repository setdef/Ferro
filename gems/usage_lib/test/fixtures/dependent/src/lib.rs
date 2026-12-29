// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroUsageLibDependent` with magnus's
//! code. Its functions take and make usage's values as the Ruby objects
//! ferro-usage_lib gives its users, through the conversions of
//! ferro-usage_lib's library, and call usage's code, so the extension imports
//! both from the shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the shared
// libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;
use std::time::Duration;

use ferro_usage_lib_dylib::gvl::deep;
use ferro_usage_lib_dylib::parser::Parsing;
use ferro_usage_lib_dylib::raise::Raise;
use ferro_usage_lib_dylib::values::output_into_ruby;
use ferro_usage_lib_dylib::{Lent, RubyValue};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};
use usage::complete::CompleteOptions;
use usage::error::{EnumParseError, UsageErr};
use usage::go::{GoOptions, ValueType};
use usage::miette::{self, MietteError, NamedSource, SourceOffset, SourceSpan};
use usage::parse::{ParseOutput, ParseValue, TokenBinding, TokenRole, ValueOrigin};
use usage::sdk::{SdkFile, SdkLanguage, SdkOptions, SdkOutput};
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

/// `value` as usage's `T`, and that as a Ruby object again.
fn through<T: RubyValue>(ruby: &Ruby, value: Value) -> Result<Value, Error> {
    T::from_ruby(value)?.into_ruby(ruby)
}

/// A `pass` that takes a value of the type named `name`, and the names it
/// knows.
macro_rules! passes {
    ($($name:literal => $type:ty),+ $(,)?) => {
        /// `value`, whose type in usage is the one named `name`, taken as
        /// usage's value and made again.
        fn pass(ruby: &Ruby, name: String, value: Value) -> Result<Value, Error> {
            match name.as_str() {
                $($name => through::<$type>(ruby, value),)+
                #[cfg(feature = "cli-help")]
                "Docs::Cli::Style" => through::<usage::docs::cli::Style>(ruby, value),
                #[cfg(feature = "markdown")]
                "Docs::Markdown::MarkdownTemplate" => {
                    through::<usage::docs::markdown::MarkdownTemplate>(ruby, value)
                }
                #[cfg(feature = "markdown")]
                "Docs::Markdown::MarkdownTheme" => {
                    through::<usage::docs::markdown::MarkdownTheme>(ruby, value)
                }
                #[cfg(feature = "markdown")]
                "Docs::Markdown::MarkdownRenderer" => {
                    through::<Rendering<usage::docs::markdown::MarkdownRenderer>>(ruby, value)
                }
                #[cfg(feature = "manpage")]
                "Docs::Manpage::ManpageRenderer" => {
                    through::<Rendering<usage::docs::manpage::ManpageRenderer>>(ruby, value)
                }
                _ => Err(Error::new(ruby.exception_arg_error(), name)),
            }
        }
    };
}

#[cfg(any(feature = "markdown", feature = "manpage"))]
use ferro_usage_lib_dylib::ferro_usage_lib_core::renderer::Rendering;

passes! {
    "Spec" => Spec,
    "SpecCommand" => SpecCommand,
    "SpecFlag" => SpecFlag,
    "SpecArg" => SpecArg,
    "SpecChoices" => SpecChoices,
    "SpecClause" => SpecClause,
    "SpecComplete" => SpecComplete,
    "Spec::Cmd::SpecExample" => SpecExample,
    "Spec::Cmd::SpecHeading" => SpecHeading,
    "SpecExitCode" => SpecExitCode,
    "SpecEnv" => SpecEnv,
    "SpecGroup" => SpecGroup,
    "SpecMount" => SpecMount,
    "SpecOutput" => SpecOutput,
    "SpecUnknownEnv" => SpecUnknownEnv,
    "SpecView" => SpecView,
    "SpecFlagSet" => SpecFlagSet,
    "SpecUse" => SpecUse,
    "Spec::Config::SpecConfig" => SpecConfig,
    "Spec::Config::SpecConfigSource" => SpecConfigSource,
    "Spec::Config::SpecConfigFile" => SpecConfigFile,
    "Spec::Config::SpecConfigChoice" => SpecConfigChoice,
    "Spec::Config::SpecConfigProp" => SpecConfigProp,
    "Parse::TokenBinding" => TokenBinding,
    "SpecFlagBuilder" => SpecFlagBuilder,
    "SpecArgBuilder" => SpecArgBuilder,
    "SpecCommandBuilder" => SpecCommandBuilder,
    "SpecAdmonition" => SpecAdmonition,
    "SpecAdmonitionKind" => SpecAdmonitionKind,
    "SpecChoice" => SpecChoice,
    "SpecChoiceAlias" => SpecChoiceAlias,
    "SpecCommandEffect" => SpecCommandEffect,
    "SpecDefaultIf" => SpecDefaultIf,
    "SpecDoubleDashChoices" => SpecDoubleDashChoices,
    "SpecFlagAction" => SpecFlagAction,
    "SpecRequiredIfEq" => SpecRequiredIfEq,
    "SpecRequiresIf" => SpecRequiresIf,
    "Spec::DataTypes::SpecDataTypes" => SpecDataTypes,
    "Spec::Config::SpecConfigFileScope" => SpecConfigFileScope,
    "Spec::Config::SpecConfigMerge" => SpecConfigMerge,
    "Spec::Config::SpecConfigScope" => SpecConfigScope,
    "Spec::Config::SpecConfigValue" => SpecConfigValue,
    "Spec::ConfigType::Base" => Base,
    "Spec::ConfigType::SpecConfigType" => SpecConfigType,
    "Framing" => Framing,
    "Selector" => Selector,
    "UnknownFlags" => UnknownFlags,
    "Parse::Parser" => Parsing,
    "Parse::ParseValue" => ParseValue,
    "Parse::ValueOrigin" => ValueOrigin,
    "Parse::TokenRole" => TokenRole,
    "Warning" => Warning,
    "WarningKind" => WarningKind,
    "Miette::SourceSpan" => SourceSpan,
    "Miette::SourceOffset" => SourceOffset,
    "Miette::NamedSource" => NamedSource<String>,
    "Complete::CompleteOptions" => CompleteOptions,
    "Sdk::SdkLanguage" => SdkLanguage,
    "Sdk::SdkOptions" => SdkOptions,
    "Sdk::SdkFile" => SdkFile,
    "Sdk::SdkOutput" => SdkOutput,
    "Go::GoOptions" => GoOptions,
    "Go::ValueType" => ValueType,
    "Error::UsageErr" => UsageErr,
    "Arc<Error::UsageErr>" => Arc<UsageErr>,
    "Error::EnumParseError" => EnumParseError,
    "Miette::MietteError" => MietteError,
    "Miette::Error" => miette::Error,
}

/// The names of `spec`'s flags, by usage's code, read where Ruby holds it.
fn flags(ruby: &Ruby, spec: Value) -> Result<Vec<String>, Error> {
    Spec::read(ruby, spec, |spec: &Spec| {
        spec.cmd.flags.iter().map(|flag| flag.name.clone()).collect()
    })
}

/// `spec`'s text, by usage's `Display`, which recurses once a level.
fn text(ruby: &Ruby, spec: Value) -> Result<String, Error> {
    Spec::read(ruby, spec, Spec::to_string)
}

/// The spec usage reads from `text`, as this gem's build of usage reads it,
/// or usage's error raised.
fn spec(ruby: &Ruby, text: String) -> Result<Value, Error> {
    match deep(ruby, move || text.parse::<Spec>())? {
        Ok(spec) => spec.into_ruby(ruby),
        Err(error) => Err(error.into_error(ruby)),
    }
}

/// What a parse of `line` with the Ruby `Parser` `parser` answers, or its
/// error raised.
fn parse(ruby: &Ruby, parser: Value, line: Vec<String>) -> Result<Value, Error> {
    let parsing = Parsing::from_ruby(parser)?;
    match deep(ruby, move || parsing.parser().parse(&line))? {
        Ok(output) => Ok(output_into_ruby(ruby, output)),
        Err(error) => Err(error.into_error(ruby)),
    }
}

/// The name of the command that `output`, a Ruby `ParseOutput`, answers.
fn command(ruby: &Ruby, output: Value) -> Result<String, Error> {
    ParseOutput::read(ruby, output, |output| output.cmd.name.clone())
}

/// Whether `flag` is a flag of `output`'s, by the flag's `Arc`.
fn same_flag(ruby: &Ruby, output: Value, flag: Value) -> Result<bool, Error> {
    let flag = Arc::<SpecFlag>::from_ruby(flag)?;
    ParseOutput::read(ruby, output, move |output| {
        output.flags.keys().any(|each| Arc::ptr_eq(each, &flag))
    })
}

/// A call into usage that panics.
fn panicking(ruby: &Ruby) -> Result<(), Error> {
    deep(ruby, || panic!("boom"))
}

static GO: AtomicBool = AtomicBool::new(false);

/// A call that ends once `let_go` has run, which takes another Ruby thread.
fn wait(ruby: &Ruby) -> Result<(), Error> {
    deep(ruby, || {
        while !GO.load(Ordering::SeqCst) {
            thread::sleep(Duration::from_millis(1));
        }
    })
}

fn let_go() {
    GO.store(true, Ordering::SeqCst);
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module: RModule = ruby.define_module("FerroUsageLibDependent")?;
    module.define_singleton_method("pass", function!(pass, 2))?;
    module.define_singleton_method("flags", function!(flags, 1))?;
    module.define_singleton_method("text", function!(text, 1))?;
    module.define_singleton_method("spec", function!(spec, 1))?;
    module.define_singleton_method("parse", function!(parse, 2))?;
    module.define_singleton_method("command", function!(command, 1))?;
    module.define_singleton_method("same_flag", function!(same_flag, 2))?;
    module.define_singleton_method("panicking", function!(panicking, 0))?;
    module.define_singleton_method("wait", function!(wait, 0))?;
    module.define_singleton_method("let_go", function!(let_go, 0))?;
    Ok(())
}
