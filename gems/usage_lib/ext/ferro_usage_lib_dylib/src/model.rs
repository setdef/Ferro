// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The parts of usage's spec model that Ruby holds as `Data` values and as
//! the frozen constants of its fieldless enums (usage-lib 7.6.0
//! `src/spec/`). Ruby defines the classes.

use magnus::{prelude::*, Error, RClass, Ruby, TryConvert, Value};
use usage::spec::config::{SpecConfigFileScope, SpecConfigMerge, SpecConfigScope};
use usage::spec::data_types::SpecDataTypes;
use usage::{
    Framing, Selector, SpecAdmonition, SpecAdmonitionKind, SpecChoice, SpecChoiceAlias,
    SpecCommandEffect, SpecDefaultIf, SpecDoubleDashChoices, SpecFlagAction, SpecRequiredIfEq,
    SpecRequiresIf, UnknownFlags,
};

use crate::from_ruby::{instance, member, wrong_type, FromRuby};
use crate::to_ruby::{at, data, ToRuby};

// Each fieldless enum, by its class path and its variants in Rust's
// order. Ruby defines a frozen constant per variant.
macro_rules! fieldless {
    ($($enum:ident => $class:literal [$($variant:ident),+]),+ $(,)?) => {
        $(
            impl FromRuby for $enum {
                fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
                    let path = concat!($class, "::", stringify!($enum)).trim_start_matches("::");
                    let name: String = instance(ruby, value, path)?.funcall("name", ())?;
                    match name.as_str() {
                        $(stringify!($variant) => Ok($enum::$variant),)+
                        _ => Err(wrong_type(ruby, value, path)),
                    }
                }
            }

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
            /// under `Ferro::UsageLib`) and the variant named `variant`.
            #[must_use]
            pub fn of(name: &str, variant: &str) -> Option<Self> {
                match name {
                    $(n if n == concat!($class, "::", stringify!($enum)).trim_start_matches("::") => match variant {
                        $(stringify!($variant) => Some(Self::$enum($enum::$variant)),)+
                        _ => None,
                    },)+
                    _ => None,
                }
            }

            /// The variant's name.
            #[must_use]
            pub const fn variant(&self) -> &'static str {
                match self {
                    $(Self::$enum(value) => match value {
                        $($enum::$variant => stringify!($variant),)+
                        #[allow(unreachable_patterns)]
                        _ => "",
                    },)+
                }
            }

            /// The `Debug` text.
            #[must_use]
            pub fn debug(&self) -> String {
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
    SpecConfigFileScope => "Spec::Config" [Project, Global, System],
    SpecConfigMerge => "Spec::Config" [Replace, Union, Deep],
    SpecConfigScope => "Spec::Config" [Any, Global, Env],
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

impl FromRuby for SpecAdmonition {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "SpecAdmonition")?;
        let kind = member(ruby, value, "kind")?;
        let text: String = member(ruby, value, "text")?;
        Ok(match kind {
            SpecAdmonitionKind::Note => Self::note(text),
            SpecAdmonitionKind::Warning => Self::warning(text),
        })
    }
}

impl FromRuby for SpecRequiredIfEq {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "SpecRequiredIfEq")?;
        Ok(Self {
            selector: member(ruby, value, "selector")?,
            value: member(ruby, value, "value")?,
        })
    }
}

impl FromRuby for SpecRequiresIf {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "SpecRequiresIf")?;
        Ok(Self {
            value: member(ruby, value, "value")?,
            requires: member(ruby, value, "requires")?,
        })
    }
}

impl FromRuby for SpecDefaultIf {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "SpecDefaultIf")?;
        Ok(Self {
            selector: member(ruby, value, "selector")?,
            when: member(ruby, value, "when")?,
            value: member(ruby, value, "value")?,
        })
    }
}

impl FromRuby for SpecChoiceAlias {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "SpecChoiceAlias")?;
        Ok(Self {
            value: member(ruby, value, "value")?,
            hide: member(ruby, value, "hide")?,
        })
    }
}

impl FromRuby for SpecChoice {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "SpecChoice")?;
        Ok(Self {
            value: member(ruby, value, "value")?,
            help: member(ruby, value, "help")?,
            hide: member(ruby, value, "hide")?,
            aliases: member(ruby, value, "aliases")?,
        })
    }
}

impl FromRuby for Selector {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Selector")?;
        let flag = member(ruby, value, "flag")?;
        Ok(if value.is_kind_of(class_at(ruby, "Selector::Value")?) {
            Self::Value {
                flag,
                value: member(ruby, value, "value")?,
            }
        } else {
            Self::Present { flag }
        })
    }
}

/// The class at `path` under `Ferro::UsageLib`.
fn class_at(ruby: &Ruby, path: &str) -> Result<RClass, Error> {
    RClass::try_convert(at(ruby, path)?)
}
