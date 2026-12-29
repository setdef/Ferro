// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The Ruby classes that hold usage's values.
//!
//! Each `#[non_exhaustive]` struct is a Ruby class whose object owns its Rust
//! value (`held.rs`;
//! `gems/usage_lib/docs/contributors/design.md`, "Owned values"). `SpecFlag`
//! and `SpecArg` are held in an `Arc`, as a parse holds them, so a flag a
//! parse hands out keeps its identity. This library holds each class's type
//! record, so every gem's extension that uses it takes the objects any of
//! them makes. The classes' methods are the extension's.

use std::sync::{Arc, OnceLock};

use magnus::prelude::*;
use magnus::{
    typed_data::Obj, DataTypeFunctions, Error, Module, RClass, Ruby, TryConvert, TypedData, Value,
};
use usage::error::UsageErr;
use usage::parse::TokenBinding;
use usage::spec::cmd::{SpecExample, SpecHeading};
use usage::spec::config::{
    SpecConfig, SpecConfigChoice, SpecConfigFile, SpecConfigProp, SpecConfigSource,
};
use usage::spec::flagset::{SpecFlagSet, SpecUse};
use usage::{
    SpecArg, SpecChoices, SpecClause, SpecCommand, SpecComplete, SpecEnv, SpecExitCode, SpecFlag,
    SpecGroup, SpecMount, SpecOutput, SpecUnknownEnv, SpecView,
};

use crate::from_ruby::FromRuby;
use crate::held::{cloned, unwrap_or_clone, Held, Named};
use crate::to_ruby::{frozen, ToRuby};

/// The error that a Ruby `KdlError` or `TeraError` stands for, which only
/// usage makes, so that another gem's Rust has it back whole.
///
/// It is empty only in the copy that Marshal makes.
#[magnus::wrap(
    class = "Ferro::UsageLib::Native::UsageErr",
    free_immediately,
    size,
    frozen_shareable
)]
#[derive(Default)]
pub struct NativeUsageErr(pub OnceLock<Arc<UsageErr>>);

/// A Ruby class that holds one of usage's values.
pub trait Wraps: TypedData + DataTypeFunctions + Default + Sized {
    /// usage's type.
    type Value: Named + Clone;

    /// The value, as the object holds it.
    fn held(&self) -> &Held<Self::Value>;

    /// An object that holds `value`.
    fn wrap(value: Held<Self::Value>) -> Self;
}

/// An object of `W` holding `value`, the caller's own
/// (`gems/usage_lib/docs/contributors/design.md`, "Owned values").
pub fn owned<W: Wraps>(ruby: &Ruby, value: W::Value) -> Value {
    ruby.obj_wrap(W::wrap(Held::new(value))).as_value()
}

/// An object of `W` holding the value `value` points to, the caller's own,
/// which keeps the value's identity.
pub fn owned_shared<W: Wraps>(ruby: &Ruby, value: Arc<W::Value>) -> Value {
    ruby.obj_wrap(W::wrap(Held::shared(value))).as_value()
}

/// `value` in an object of `class`, `T`'s class or a subclass of it.
///
/// So a constructor that a subclass calls answers an instance of that
/// subclass, as `Class#new` makes one
/// (`docs/contributors/design/translation.md`, the rows for a class method on
/// a subclass). A `class` that is not one raises `TypeError`, since
/// `wrap_as` does not check.
///
/// # Errors
///
/// `TypeError` for a `class` that is neither.
pub fn wrap_in<T: TypedData>(ruby: &Ruby, value: T, class: RClass) -> Result<Obj<T>, Error> {
    let own = <T as TypedData>::class(ruby);
    if !class.is_inherited(own) {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!("wrong argument type {class} (expected a subclass of {own})"),
        ));
    }
    Ok(ruby.obj_wrap_as(value, class))
}

/// An object of `class`, `W`'s class or a subclass of it, holding `value`,
/// the caller's own.
///
/// # Errors
///
/// `TypeError` for a `class` that is neither.
pub fn owned_as<W: Wraps>(ruby: &Ruby, value: W::Value, class: RClass) -> Result<Value, Error> {
    Ok(wrap_in(ruby, W::wrap(Held::new(value)), class)?.as_value())
}

/// usage's value in a Ruby object of class `W`, copied out.
///
/// # Errors
///
/// `TypeError` for an object of another class, or one that holds no value.
pub fn value_of<W: Wraps>(ruby: &Ruby, value: Value) -> Result<W::Value, Error> {
    unwrap_or_clone(ruby, <&W>::try_convert(value)?.held().get(ruby)?)
}

macro_rules! wrapped {
    ($($wrapper:ident($rust:ident) => $class:literal),+ $(,)?) => {$(
        #[doc = concat!("`", $class, "`, holding usage's value.")]
        #[derive(Default)]
        #[magnus::wrap(class = $class, free_immediately, size, frozen_shareable)]
        pub struct $wrapper(pub Held<$rust>);

        impl Named for $rust {
            const CLASS: &'static str = $class;
        }

        impl Wraps for $wrapper {
            type Value = $rust;

            fn held(&self) -> &Held<$rust> {
                &self.0
            }

            fn wrap(value: Held<$rust>) -> Self {
                Self(value)
            }
        }

        impl ToRuby for $rust {
            fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
                Ok(frozen(ruby, $wrapper(Held::new(cloned(ruby, self)?))))
            }
        }

        impl FromRuby for $rust {
            fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
                value_of::<$wrapper>(ruby, value)
            }
        }
    )+

    /// Resolves magnus's lazy class lookup for each type `wrapped!` makes.
    fn resolve_wrapped_classes(ruby: &Ruby) {
        $(let _ = <$wrapper as TypedData>::class(ruby);)+
    }};
}

wrapped! {
    RCommand(SpecCommand) => "Ferro::UsageLib::SpecCommand",
    RChoices(SpecChoices) => "Ferro::UsageLib::SpecChoices",
    RClause(SpecClause) => "Ferro::UsageLib::SpecClause",
    RComplete(SpecComplete) => "Ferro::UsageLib::SpecComplete",
    RExample(SpecExample) => "Ferro::UsageLib::Spec::Cmd::SpecExample",
    RHeading(SpecHeading) => "Ferro::UsageLib::Spec::Cmd::SpecHeading",
    RExitCode(SpecExitCode) => "Ferro::UsageLib::SpecExitCode",
    REnv(SpecEnv) => "Ferro::UsageLib::SpecEnv",
    RGroup(SpecGroup) => "Ferro::UsageLib::SpecGroup",
    RMount(SpecMount) => "Ferro::UsageLib::SpecMount",
    ROutput(SpecOutput) => "Ferro::UsageLib::SpecOutput",
    RUnknownEnv(SpecUnknownEnv) => "Ferro::UsageLib::SpecUnknownEnv",
    RView(SpecView) => "Ferro::UsageLib::SpecView",
    RFlagSet(SpecFlagSet) => "Ferro::UsageLib::SpecFlagSet",
    RUse(SpecUse) => "Ferro::UsageLib::SpecUse",
    RConfig(SpecConfig) => "Ferro::UsageLib::Spec::Config::SpecConfig",
    RToken(TokenBinding) => "Ferro::UsageLib::Parse::TokenBinding",
    RConfigSource(SpecConfigSource) => "Ferro::UsageLib::Spec::Config::SpecConfigSource",
    RConfigFile(SpecConfigFile) => "Ferro::UsageLib::Spec::Config::SpecConfigFile",
    RConfigChoice(SpecConfigChoice) => "Ferro::UsageLib::Spec::Config::SpecConfigChoice",
    RConfigProp(SpecConfigProp) => "Ferro::UsageLib::Spec::Config::SpecConfigProp",
}

/// `Ferro::UsageLib::SpecFlag`, holding usage's flag in an `Arc`, as a parse holds
/// it.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecFlag",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RFlag(pub Held<SpecFlag>);

/// `Ferro::UsageLib::SpecArg`, holding usage's argument in an `Arc`.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecArg",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RArg(pub Held<SpecArg>);

macro_rules! counted {
    ($($wrapper:ident($rust:ident) => $class:literal),+ $(,)?) => {$(
        impl Named for $rust {
            const CLASS: &'static str = $class;
        }

        impl Wraps for $wrapper {
            type Value = $rust;

            fn held(&self) -> &Held<$rust> {
                &self.0
            }

            fn wrap(value: Held<$rust>) -> Self {
                Self(value)
            }
        }

        impl FromRuby for $rust {
            fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
                value_of::<$wrapper>(ruby, value)
            }
        }

        impl FromRuby for Arc<$rust> {
            fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
                <&$wrapper>::try_convert(value)?.0.get(ruby)
            }
        }
    )+};
}

counted! {
    RFlag(SpecFlag) => "Ferro::UsageLib::SpecFlag",
    RArg(SpecArg) => "Ferro::UsageLib::SpecArg",
}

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

/// Resolves magnus's lazy class lookup for each wrapped type this library
/// holds, on the main Ractor.
///
/// The lookup is a `OnceLock`: two Ractors wrapping their first object at once
/// would race to fill it, and the loser would block in the lock, holding its
/// Ractor's GVL, while the winner looks the class up, which allocates and may
/// wait at a GC barrier for that same Ractor. Filled as ferro-usage_lib's
/// extension initializes, it never blocks again, in that extension or in
/// another gem's. A wrapped type that is not listed here fails the test that
/// first wraps one (`tasks/class_lookups.rb`).
pub fn resolve_classes(ruby: &Ruby) {
    let _ = <NativeUsageErr as TypedData>::class(ruby);
    let _ = <crate::spec::RSpec as TypedData>::class(ruby);
    let _ = <RFlag as TypedData>::class(ruby);
    let _ = <RArg as TypedData>::class(ruby);
    resolve_wrapped_classes(ruby);
    let _ = <crate::builder::RFlagBuilder as TypedData>::class(ruby);
    let _ = <crate::builder::RArgBuilder as TypedData>::class(ruby);
    let _ = <crate::builder::RCommandBuilder as TypedData>::class(ruby);
    let _ = <crate::parse::ROutput as TypedData>::class(ruby);
    #[cfg(feature = "markdown")]
    let _ = <crate::markdown::RMarkdown as TypedData>::class(ruby);
    #[cfg(feature = "manpage")]
    let _ = <crate::manpage::RManpage as TypedData>::class(ruby);
}
