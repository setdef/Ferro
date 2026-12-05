// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! usage's spec model as Ruby reads it (usage-lib 7.5.0 `src/spec/`;
//! `gems/usage_lib/docs/contributors/design.md`, "The spec model").
//!
//! Each `#[non_exhaustive]` struct is a Ruby class whose object owns its Rust
//! value (`held.rs`), with a reader and a writer for each public field defined
//! here. A reader converts the field's value to Ruby (`ToRuby`) as a frozen
//! copy, since Rust's `&` borrow can be read and not written. A writer stores a
//! copy of its argument, and raises `FrozenError` on a frozen object
//! (`gems/usage_lib/docs/contributors/design.md`, "Owned values").
//! `SpecFlag` and `SpecArg` are held in an `Arc`, as a parse holds them, so a
//! flag a parse hands out keeps its identity
//! (`gems/usage_lib/docs/contributors/design.md`, "`ParseOutput`"). Each
//! exhaustive struct becomes the Ruby `Data` class of its name, and each
//! fieldless enum the frozen constant of its variant, both defined in Ruby.

use std::collections::BTreeSet;
use std::ffi::OsStr;
use std::hash::{DefaultHasher, Hash, Hasher};
use std::path::PathBuf;
use std::sync::Arc;

use magnus::{
    function, method, prelude::*, typed_data::Obj, DataTypeFunctions, Error, IntoValue, RArray,
    RClass, RModule, RString, Ruby, Symbol, TryConvert, TypedData, Value,
};
use usage::parse::TokenBinding;
use usage::spec::cmd::{SpecExample, SpecHeading};
use usage::spec::config::{
    SpecConfig, SpecConfigChoice, SpecConfigFile, SpecConfigFileScope, SpecConfigMerge,
    SpecConfigProp, SpecConfigScope, SpecConfigSource,
};
use usage::spec::data_types::SpecDataTypes;
use usage::spec::flagset::{SpecFlagSet, SpecUse};
use usage::{
    Framing, Selector, SpecAdmonition, SpecAdmonitionKind, SpecArg, SpecChoice, SpecChoiceAlias,
    SpecChoices, SpecClause, SpecCommand, SpecCommandEffect, SpecComplete, SpecDefaultIf,
    SpecDoubleDashChoices, SpecEnv, SpecExitCode, SpecFlag, SpecFlagAction, SpecGroup, SpecMount,
    SpecOutput, SpecRequiredIfEq, SpecRequiresIf, SpecUnknownEnv, SpecView, UnknownFlags,
};

use crate::failure::{classify, enum_parse_error, Failure};
use crate::from_ruby::{field_value, instance, member, wrong_type, FromRuby};
use crate::held::{cloned, unwrap_or_clone, Held, Named};
use crate::spec::RSpec;
use crate::stack::Nested;
use crate::{gvl, on, settle};

/// A Rust value as Ruby reads it (`gems/usage_lib/docs/contributors/design.md`,
/// "Owned values").
pub trait ToRuby {
    /// A frozen copy, deeply: what a reader answers, as Rust's `&` lets a
    /// caller read a field and not write through it.
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error>;
}

/// A frozen String of `text`.
fn frozen_str(ruby: &Ruby, text: &str) -> Value {
    let string = ruby.str_new(text);
    string.freeze();
    string.as_value()
}

impl ToRuby for String {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen_str(ruby, self))
    }
}

impl ToRuby for &str {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen_str(ruby, self))
    }
}

impl ToRuby for char {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let mut buffer = [0; 4];
        Ok(frozen_str(ruby, self.encode_utf8(&mut buffer)))
    }
}

/// A path as Ruby text: UTF-8, as every String this gem answers is
/// (`gems/usage_lib/docs/contributors/design.md`, "Text and paths"), where the
/// path is valid UTF-8, and otherwise its bytes, as magnus converts a path,
/// since no UTF-8 String holds them. magnus alone tags a Windows path with the
/// filesystem's encoding.
fn path_text(ruby: &Ruby, path: &std::path::Path) -> Value {
    path.to_str().map_or_else(
        || path.to_path_buf().into_value_with(ruby),
        |text| ruby.str_new(text).as_value(),
    )
}

impl ToRuby for PathBuf {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let path = path_text(ruby, self);
        path.freeze();
        Ok(path)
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

impl<A: ToRuby, B: ToRuby> ToRuby for (A, B) {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let pair = ruby.ary_new_from_values(&[self.0.to_ruby(ruby)?, self.1.to_ruby(ruby)?]);
        pair.freeze();
        Ok(pair.as_value())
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

/// The class or module at `path` under `Ferro::UsageLib`.
pub fn at(ruby: &Ruby, path: &str) -> Result<Value, Error> {
    let root: Value = ruby
        .class_object()
        .const_get::<_, RModule>("Ferro")?
        .const_get("UsageLib")?;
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

/// A Ruby class that holds one of usage's values.
pub trait Wraps: TypedData + DataTypeFunctions + Default + Sized {
    /// usage's type.
    type Value: Named + Clone;

    fn held(&self) -> &Held<Self::Value>;

    fn wrap(value: Held<Self::Value>) -> Self;
}

/// An object of `W` holding `value`, the caller's own
/// (`gems/usage_lib/docs/contributors/design.md`, "Owned values").
pub fn owned<W: Wraps>(ruby: &Ruby, value: W::Value) -> Value {
    ruby.obj_wrap(W::wrap(Held::new(value))).as_value()
}

/// `value` in an object of `class`, which is `T`'s class or a subclass of
/// it, so that a constructor a subclass calls answers an instance of that
/// subclass, as `Class#new` makes one
/// (`docs/contributors/design/translation.md`, the rows for a class method on
/// a subclass). A `class` that is not one raises `TypeError`, since
/// `wrap_as` does not check.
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
pub fn owned_as<W: Wraps>(ruby: &Ruby, value: W::Value, class: RClass) -> Result<Value, Error> {
    Ok(wrap_in(ruby, W::wrap(Held::new(value)), class)?.as_value())
}

/// usage's value in a Ruby object of class `W`, copied out.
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

        crate::stack::plain_nested!($rust);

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

    /// Resolves magnus's lazy class lookup for each type `wrapped!` makes
    /// (`gems/usage_lib/docs/contributors/design.md`, "Ractors").
    pub fn resolve_wrapped_classes(ruby: &Ruby) {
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
/// it (`gems/usage_lib/docs/contributors/design.md`, "`ParseOutput`").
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

        crate::stack::plain_nested!($rust);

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

/// A reader for each public field of a wrapped class: the field, as Ruby
/// reads it. `map` fields are `IndexMap`s or `BTreeMap`s of usage's.
macro_rules! readers {
    ($class:expr, $wrapper:ty, [$($field:ident),* $(,)?] $(, map [$($map:ident),* $(,)?])?) => {{
        $({
            fn reader(ruby: &Ruby, rb_self: &$wrapper) -> Result<Value, Error> {
                let value = rb_self.0.get(ruby)?;
                on(ruby, move || value.$field.to_ruby(ruby))?
            }
            $class.define_method(stringify!($field), method!(reader, 0))?;
        })*
        $($({
            fn reader(ruby: &Ruby, rb_self: &$wrapper) -> Result<Value, Error> {
                let value = rb_self.0.get(ruby)?;
                on(ruby, move || map(ruby, value.$map.iter()))?
            }
            $class.define_method(stringify!($map), method!(reader, 0))?;
        })*)?
        {
            fn debug(ruby: &Ruby, rb_self: &$wrapper) -> Result<String, Error> {
                let value = rb_self.0.get(ruby)?;
                crate::over(ruby, value.levels(), move || format!("{value:?}"))
            }
            $class.define_method("debug", method!(debug, 0))?;
        }
    }};
}

/// A writer for each public field of a wrapped class
/// (`gems/usage_lib/docs/contributors/design.md`, "Readers and writers"): the
/// Ruby value converted to the field's type, then stored, a copy of what the
/// caller gave. A frozen object raises `FrozenError`.
macro_rules! writers {
    ($class:expr, $wrapper:ty, [$($field:ident),* $(,)?]) => {{
        $({
            fn writer(ruby: &Ruby, rb_self: Obj<$wrapper>, value: Value) -> Result<Value, Error> {
                rb_self.check_frozen()?;
                let converted = field_value(ruby, value, |field: &<$wrapper as Wraps>::Value| {
                    &field.$field
                })?;
                rb_self.held().change(ruby, |held| held.$field = converted)?;
                Ok(value)
            }
            $class.define_method(concat!(stringify!($field), "="), method!(writer, 1))?;
        })*
    }};
}

/// `initialize_copy`: Ruby's `dup` and `clone` copy the value, as usage's
/// `Clone` does, sharing it until either side is written (`held.rs`).
pub fn initialize_copy<W: Wraps>(ruby: &Ruby, rb_self: Obj<W>, other: Value) -> Result<(), Error> {
    rb_self.check_frozen()?;
    let other = <&W>::try_convert(other)?;
    rb_self.held().set(other.held().get(ruby)?);
    Ok(())
}

/// `Default::default()`, as `Klass.default`
/// (`gems/usage_lib/docs/contributors/design.md`, "Default, new, and
/// constructors").
pub fn default<W: Wraps>(ruby: &Ruby, class: RClass) -> Result<Value, Error>
where
    W::Value: Default,
{
    let value = on(ruby, W::Value::default)?;
    owned_as::<W>(ruby, value, class)
}

/// A builder method of usage's that takes `mut self` and one argument, and
/// shares its name with a field (`gems/usage_lib/docs/contributors/design.md`,
/// "A field and a method of one name"): with no argument, the field's reader;
/// with one, the builder, changing the receiver and answering it.
macro_rules! builder_or_reader {
    ($class:expr, $wrapper:ty, $name:ident: $argument:ty) => {{
        fn either(
            ruby: &Ruby,
            rb_self: Obj<$wrapper>,
            arguments: &[Value],
        ) -> Result<Value, Error> {
            match arguments {
                [] => {
                    let value = rb_self.held().get(ruby)?;
                    on(ruby, move || value.$name.to_ruby(ruby))?
                }
                [argument] => {
                    rb_self.check_frozen()?;
                    let argument = <$argument as FromRuby>::from_ruby(ruby, *argument)?;
                    let value = Arc::unwrap_or_clone(rb_self.held().get(ruby)?);
                    let built = on(ruby, move || value.$name(argument))?;
                    rb_self.held().set(Arc::new(built));
                    Ok(rb_self.as_value())
                }
                _ => Err(Error::new(
                    ruby.exception_arg_error(),
                    format!(
                        "wrong number of arguments (given {}, expected 0..1)",
                        arguments.len()
                    ),
                )),
            }
        }
        $class.define_method(stringify!($name), method!(either, -1))?;
    }};
}

/// The wrapped value an argument holds, or `TypeError` in magnus's words.
fn held<T: magnus::TypedData>(value: Value) -> Result<&'static T, Error> {
    <&T>::try_convert(value)
}

/// `SpecFlag`'s `PartialEq` and `Hash`, by name (`src/spec/flag.rs:1649-1659`).
fn flag_eq(ruby: &Ruby, rb_self: &RFlag, other: Value) -> Result<bool, Error> {
    let Ok(other) = <&RFlag>::try_convert(other) else {
        return Ok(false);
    };
    Ok(*rb_self.0.get(ruby)? == *other.0.get(ruby)?)
}

/// A Ruby hash code from Rust's `Hash` of `value`.
fn hash_of(value: &impl Hash) -> i64 {
    let mut hasher = DefaultHasher::new();
    value.hash(&mut hasher);
    i64::from_ne_bytes(hasher.finish().to_ne_bytes())
}

fn flag_hash(ruby: &Ruby, rb_self: &RFlag) -> Result<i64, Error> {
    Ok(hash_of(&*rb_self.0.get(ruby)?))
}

/// `SpecArg`'s `PartialEq` and `Hash`, by name (`src/spec/arg.rs:1172-1182`).
fn arg_eq(ruby: &Ruby, rb_self: &RArg, other: Value) -> Result<bool, Error> {
    let Ok(other) = <&RArg>::try_convert(other) else {
        return Ok(false);
    };
    Ok(*rb_self.0.get(ruby)? == *other.0.get(ruby)?)
}

fn arg_hash(ruby: &Ruby, rb_self: &RArg) -> Result<i64, Error> {
    Ok(hash_of(&*rb_self.0.get(ruby)?))
}

/// `SpecUnknownEnv`'s derived `PartialEq` (`src/spec/unknown_env.rs:35`).
fn unknown_env_eq(ruby: &Ruby, rb_self: &RUnknownEnv, other: Value) -> Result<bool, Error> {
    let Ok(other) = <&RUnknownEnv>::try_convert(other) else {
        return Ok(false);
    };
    Ok(*rb_self.0.get(ruby)? == *other.0.get(ruby)?)
}

/// `SpecEnv`'s derived `PartialEq` (`src/spec/env.rs:27`).
fn env_eq(ruby: &Ruby, rb_self: &REnv, other: Value) -> Result<bool, Error> {
    let Ok(other) = <&REnv>::try_convert(other) else {
        return Ok(false);
    };
    Ok(*rb_self.0.get(ruby)? == *other.0.get(ruby)?)
}

/// `impl Display` for the wrapped types that have one.
fn flag_to_s(ruby: &Ruby, rb_self: &RFlag) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.to_string())
}

fn arg_to_s(ruby: &Ruby, rb_self: &RArg) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.to_string())
}

fn group_to_s(ruby: &Ruby, rb_self: &RGroup) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.to_string())
}

fn mount_to_s(ruby: &Ruby, rb_self: &RMount) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.to_string())
}

fn view_to_s(ruby: &Ruby, rb_self: &RView) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.to_string())
}

/// `SpecGroup::usage` and `SpecMount::usage`, which no field shadows
/// (`src/spec/group.rs:129`, `src/spec/mount.rs:76`).
fn group_usage(ruby: &Ruby, rb_self: &RGroup) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.usage())
}

fn mount_usage(ruby: &Ruby, rb_self: &RMount) -> Result<String, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.usage())
}

/// `SpecCommand::usage`, `SpecFlag::usage`, `SpecArg::usage` and
/// `SpecClause::usage`, each computing the usage string from the value's
/// other fields (`src/spec/cmd.rs:825`, `flag.rs:924`, `arg.rs:538`,
/// `clause.rs:108`). A field of the same name takes the instance method's
/// place, so each is a class method taking the receiver, as Rust's
/// `SpecFlag::usage(&flag)` spells the call.
fn command_usage(ruby: &Ruby, command: Value) -> Result<String, Error> {
    let value = held::<RCommand>(command)?.0.get(ruby)?;
    crate::over(ruby, value.levels(), move || value.usage())
}

fn flag_usage(ruby: &Ruby, flag: Value) -> Result<String, Error> {
    let value = held::<RFlag>(flag)?.0.get(ruby)?;
    on(ruby, move || value.usage())
}

fn arg_usage(ruby: &Ruby, arg: Value) -> Result<String, Error> {
    let value = held::<RArg>(arg)?.0.get(ruby)?;
    on(ruby, move || value.usage())
}

fn clause_usage(ruby: &Ruby, clause: Value) -> Result<String, Error> {
    let value = held::<RClause>(clause)?.0.get(ruby)?;
    on(ruby, move || value.usage())
}

/// `SpecFlag::env_names` and `SpecArg::env_names`, as an Array for Ruby's
/// Enumerator (`src/spec/flag.rs:340`, `src/spec/arg.rs:219`).
fn flag_env_names(ruby: &Ruby, flag: Value) -> Result<Value, Error> {
    let flag = held::<RFlag>(flag)?.0.get(ruby)?;
    on(ruby, move || {
        list(ruby, flag.env_names().collect::<Vec<_>>().iter())
    })?
}

fn arg_env_names(ruby: &Ruby, arg: Value) -> Result<Value, Error> {
    let arg = held::<RArg>(arg)?.0.get(ruby)?;
    on(ruby, move || {
        list(ruby, arg.env_names().collect::<Vec<_>>().iter())
    })?
}

/// `SpecFlag::allow_hyphen_values` (`src/spec/flag.rs:896-900`).
fn flag_allow_hyphen_values(ruby: &Ruby, rb_self: &RFlag) -> Result<bool, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.allow_hyphen_values())
}

/// `impl FromStr for SpecFlag` and `for SpecArg`, and `From<&str> for
/// SpecArg` (`src/spec/flag.rs:1259`, `src/spec/arg.rs:804-935`).
fn flag_from_str(ruby: &Ruby, class: RClass, text: String) -> Result<RArray, Error> {
    let found = crate::capture(move || text.parse::<SpecFlag>().map_err(|error| classify(&error)))
        .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, flag| {
        owned_as::<RFlag>(ruby, flag, class)
    })
}

fn arg_from_str(ruby: &Ruby, class: RClass, text: String) -> Result<RArray, Error> {
    let found = crate::capture(move || text.parse::<SpecArg>().map_err(|error| classify(&error)))
        .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, arg| owned_as::<RArg>(ruby, arg, class))
}

fn arg_from(ruby: &Ruby, class: RClass, text: String) -> Result<Value, Error> {
    let arg = on(ruby, move || SpecArg::from(text.as_str()))?;
    owned_as::<RArg>(ruby, arg, class)
}

/// `SpecCommand::all_subcommands` and `find_subcommand`
/// (`src/spec/cmd.rs:1139-1156`).
fn command_all_subcommands(ruby: &Ruby, rb_self: &RCommand) -> Result<Value, Error> {
    let command = rb_self.0.get(ruby)?;
    let all = crate::over(ruby, command.levels(), move || {
        command
            .all_subcommands()
            .into_iter()
            .cloned()
            .collect::<Vec<_>>()
    })?;
    // Each copy moves into its object, so none drops here
    // (`gems/usage_lib/docs/contributors/design.md`, "Stack overflow").
    let array = ruby.ary_new();
    for command in all {
        array.push(frozen(ruby, RCommand(Held::new(command))))?;
    }
    array.freeze();
    Ok(array.as_value())
}

fn command_find_subcommand(ruby: &Ruby, command: Value, name: String) -> Result<Value, Error> {
    let command = held::<RCommand>(command)?.0.get(ruby)?;
    let found = crate::over(ruby, command.levels(), move || {
        command.find_subcommand(&name).cloned()
    })?;
    Ok(found.map_or_else(
        || ruby.qnil().as_value(),
        |command| frozen(ruby, RCommand(Held::new(command))),
    ))
}

/// `SpecCommand::effect_of` and `max_effect` (`src/spec/effect.rs:72-107`).
fn command_effect_of(
    ruby: &Ruby,
    command: Value,
    flags: RArray,
    args: RArray,
) -> Result<Value, Error> {
    let command = held::<RCommand>(command)?.0.get(ruby)?;
    let flags = flags
        .into_iter()
        .map(|flag| held::<RFlag>(flag).and_then(|flag| flag.0.get(ruby)))
        .collect::<Result<Vec<_>, _>>()?;
    let args = args
        .into_iter()
        .map(|arg| held::<RArg>(arg).and_then(|arg| arg.0.get(ruby)))
        .collect::<Result<Vec<_>, _>>()?;
    let effect = on(ruby, move || {
        command.effect_of(
            flags.iter().map(|flag| &**flag),
            args.iter().map(|arg| &**arg),
        )
    })?;
    effect.to_ruby(ruby)
}

fn command_max_effect(ruby: &Ruby, rb_self: &RCommand) -> Result<Value, Error> {
    let value = rb_self.0.get(ruby)?;
    crate::over(ruby, value.levels(), move || value.max_effect())?.to_ruby(ruby)
}

/// `SpecChoices::env`, `run`, `values`, and `matches`
/// (`src/spec/choices.rs:85-260`). Without `unstable_choices_env`, `env`
/// answers `None`.
fn choices_env(ruby: &Ruby, rb_self: &RChoices) -> Result<Value, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.env().map(str::to_owned))?.to_ruby(ruby)
}

/// `SpecChoices::run` (`src/spec/choices.rs:105`), a class method that takes
/// the choices, since the field `run` keeps the instance's name
/// (`gems/usage_lib/docs/contributors/design.md`, "A field and a method of
/// one name").
fn choices_run(ruby: &Ruby, choices: Value) -> Result<Value, Error> {
    let choices = held::<RChoices>(choices)?.0.get(ruby)?;
    on(ruby, move || choices.run().map(str::to_owned))?.to_ruby(ruby)
}

fn choices_values(ruby: &Ruby, rb_self: &RChoices) -> Result<Value, Error> {
    let value = rb_self.0.get(ruby)?;
    on(ruby, move || value.values())?.to_ruby(ruby)
}

fn choices_matches(ruby: &Ruby, choices: Value, value: String) -> Result<bool, Error> {
    let choices = held::<RChoices>(choices)?.0.get(ruby)?;
    on(ruby, move || choices.matches(&value))
}

/// `SpecChoices::values_from_run` and `resolved_values`, which run the choices'
/// command, so without the GVL (`gems/usage_lib/docs/contributors/design.md`,
/// "The GVL").
fn choices_run_values(
    ruby: &Ruby,
    choices: Value,
    env: Option<std::collections::HashMap<String, String>>,
    resolved: bool,
) -> Result<RArray, Error> {
    let choices = held::<RChoices>(choices)?.0.get(ruby)?;
    let outcome = gvl::released(ruby, 0, move || {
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
    let output = held::<ROutput>(output)?.0.get(ruby)?;
    let command = held::<RCommand>(command)?.0.get(ruby)?;
    crate::over(ruby, command.levels(), move || output.select_argv(&command))?.to_ruby(ruby)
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
    let unknown_env = held::<RUnknownEnv>(unknown_env)?.0.get(ruby)?;
    let spec = held::<RSpec>(spec)?.0.get(ruby)?;
    crate::over(ruby, spec.levels(), move || {
        unknown_env.unknown(&spec, names.iter().map(|name| OsStr::new(name.as_str())))
    })?
    .to_ruby(ruby)
}

fn declared_env_names(ruby: &Ruby, spec: Value) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?.0.get(ruby)?;
    let names = crate::over(ruby, spec.levels(), move || {
        usage::spec::unknown_env::declared_env_names(&spec)
            .into_iter()
            .map(str::to_owned)
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect::<Vec<_>>()
    })?;
    names.to_ruby(ruby)
}

/// A chain of commands Ruby gave, cloned: Rust takes `&[SpecCommand]`.
fn path(ruby: &Ruby, commands: RArray) -> Result<Vec<SpecCommand>, Error> {
    commands
        .into_iter()
        .map(|command| {
            held::<RCommand>(command)
                .and_then(|held| held.0.get(ruby))
                .and_then(|command| unwrap_or_clone(ruby, command))
        })
        .collect()
}

/// `effective_exit_codes`, `effective_outputs`, `effective_select`, and
/// `spec::output::has_outputs` (`src/spec/exit_code.rs:95-115`,
/// `src/spec/output.rs:360-410`, `:658-660`).
fn effective(ruby: &Ruby, which: Symbol, spec: Value, commands: RArray) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?.0.get(ruby)?;
    let commands = path(ruby, commands)?;
    let levels = commands
        .iter()
        .map(Nested::levels)
        .fold(spec.levels(), usize::max);
    match which.name()?.as_ref() {
        "exit_codes" => crate::over(ruby, levels, move || {
            usage::effective_exit_codes(&spec, &commands)
        })?
        .to_ruby(ruby),
        "outputs" => crate::over(ruby, levels, move || {
            usage::effective_outputs(&spec, &commands)
        })?
        .to_ruby(ruby),
        "select" => crate::over(ruby, levels, move || {
            usage::effective_select(&spec, &commands)
        })?
        .to_ruby(ruby),
        _ => crate::over(ruby, levels, move || {
            usage::spec::output::has_outputs(&spec, &commands)
        })?
        .to_ruby(ruby),
    }
}

/// `Spec`'s readers' companions: `is_empty`, `completer`, `for_view`, and
/// `view_for_program` (`src/spec/mod.rs:377-605`).
fn spec_is_empty(ruby: &Ruby, rb_self: &RSpec) -> Result<bool, Error> {
    let value = rb_self.0.get(ruby)?;
    crate::over(ruby, value.levels(), move || value.is_empty())
}

fn spec_completer(ruby: &Ruby, spec: Value, command: Value, arg: Value) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?.0.get(ruby)?;
    let command = held::<RCommand>(command)?.0.get(ruby)?;
    let arg = held::<RArg>(arg)?.0.get(ruby)?;
    crate::over(ruby, spec.levels().max(command.levels()), move || {
        spec.completer(&command, &arg).cloned()
    })?
    .to_ruby(ruby)
}

fn spec_for_view(ruby: &Ruby, spec: Value, id: String) -> Result<RArray, Error> {
    let spec = held::<RSpec>(spec)?.0.get(ruby)?;
    let found = crate::stack::over(spec.levels(), move || {
        spec.for_view(&id).map_err(|error| classify(&error))
    })
    .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, spec| {
        Ok(crate::spec::wrap_spec(ruby, spec))
    })
}

fn spec_view_for_program(ruby: &Ruby, spec: Value, program: String) -> Result<Value, Error> {
    let spec = held::<RSpec>(spec)?.0.get(ruby)?;
    crate::over(ruby, spec.levels(), move || {
        spec.view_for_program(&program).map(str::to_owned)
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
            ("to_s", AnyEnum::SpecConfigFileScope(value)) => value.to_string().to_ruby(ruby)?,
            ("to_s", AnyEnum::SpecConfigMerge(value)) => value.to_string().to_ruby(ruby)?,
            ("to_s", AnyEnum::SpecConfigScope(value)) => value.to_string().to_ruby(ruby)?,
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
            "Spec::Config::SpecConfigFileScope" => {
                SpecConfigFileScope::from_str(&text).map(AnyEnum::SpecConfigFileScope)
            }
            "Spec::Config::SpecConfigMerge" => {
                SpecConfigMerge::from_str(&text).map(AnyEnum::SpecConfigMerge)
            }
            "Spec::Config::SpecConfigScope" => {
                SpecConfigScope::from_str(&text).map(AnyEnum::SpecConfigScope)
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
        "Spec::Config::SpecConfigFileScope" => {
            Some(AnyEnum::SpecConfigFileScope(SpecConfigFileScope::default()))
        }
        "Spec::Config::SpecConfigMerge" => {
            Some(AnyEnum::SpecConfigMerge(SpecConfigMerge::default()))
        }
        "Spec::Config::SpecConfigScope" => {
            Some(AnyEnum::SpecConfigScope(SpecConfigScope::default()))
        }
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

/// Defines the wrapped class named `$name` under `$namespace`, holding
/// a `$wrapper`, with an allocator for `dup`, `clone`, and a Ractor's copy,
/// and `initialize_copy`. An allocated object holds no value until it is
/// copied into (`held.rs`). With `default`, `Klass.default` too.
macro_rules! class {
    ($ruby:expr, $namespace:expr, $name:literal, $wrapper:ty) => {{
        let class = $namespace.define_class($name, $ruby.class_object())?;
        class.define_alloc_func::<$wrapper>();
        class.define_private_method("initialize_copy", method!(initialize_copy::<$wrapper>, 1))?;
        class
    }};
    ($ruby:expr, $namespace:expr, $name:literal, $wrapper:ty, default) => {{
        let class = class!($ruby, $namespace, $name, $wrapper);
        class.define_singleton_method("default", method!(default::<$wrapper>, 0))?;
        class
    }};
}

/// usage's constructors, each answering a value that is the caller's own
/// (`gems/usage_lib/docs/contributors/design.md`, "Default, new, and
/// constructors"): `SpecExample::new`, `SpecHeading::new`, `SpecExitCode::new`,
/// `SpecEnv::new`, `SpecChoices::new`, `SpecOutput::new`, `SpecUnknownEnv::new`,
/// `SpecComplete::new`, `SpecMount::new` and `overriding_default`, and
/// `SpecGroup::new`.
fn example_new(ruby: &Ruby, class: RClass, code: Value) -> Result<Value, Error> {
    let code = String::from_ruby(ruby, code)?;
    let value = on(ruby, move || SpecExample::new(code))?;
    owned_as::<RExample>(ruby, value, class)
}

fn heading_new(ruby: &Ruby, class: RClass, title: Value, help: Value) -> Result<Value, Error> {
    let (title, help) = (
        String::from_ruby(ruby, title)?,
        String::from_ruby(ruby, help)?,
    );
    let value = on(ruby, move || SpecHeading::new(title, help))?;
    owned_as::<RHeading>(ruby, value, class)
}

fn exit_code_new(ruby: &Ruby, class: RClass, code: Value, help: Value) -> Result<Value, Error> {
    let (code, help) = (i64::from_ruby(ruby, code)?, String::from_ruby(ruby, help)?);
    let value = on(ruby, move || SpecExitCode::new(code, help))?;
    owned_as::<RExitCode>(ruby, value, class)
}

fn env_new(ruby: &Ruby, class: RClass, name: Value) -> Result<Value, Error> {
    let name = String::from_ruby(ruby, name)?;
    let value = on(ruby, move || SpecEnv::new(name))?;
    owned_as::<REnv>(ruby, value, class)
}

fn choices_new(ruby: &Ruby, class: RClass, choices: Value) -> Result<Value, Error> {
    let choices = Vec::<String>::from_ruby(ruby, choices)?;
    let value = on(ruby, move || SpecChoices::new(choices))?;
    owned_as::<RChoices>(ruby, value, class)
}

fn output_new(ruby: &Ruby, class: RClass, name: Value) -> Result<Value, Error> {
    let name = String::from_ruby(ruby, name)?;
    let value = on(ruby, move || SpecOutput::new(name))?;
    owned_as::<ROutput>(ruby, value, class)
}

fn unknown_env_new(ruby: &Ruby, class: RClass, prefix: Value) -> Result<Value, Error> {
    let prefix = String::from_ruby(ruby, prefix)?;
    let value = on(ruby, move || SpecUnknownEnv::new(prefix))?;
    owned_as::<RUnknownEnv>(ruby, value, class)
}

fn complete_new(ruby: &Ruby, class: RClass, name: Value) -> Result<Value, Error> {
    let name = String::from_ruby(ruby, name)?;
    let value = on(ruby, move || SpecComplete::new(name))?;
    owned_as::<RComplete>(ruby, value, class)
}

fn mount_new(ruby: &Ruby, class: RClass, run: Value) -> Result<Value, Error> {
    let run = String::from_ruby(ruby, run)?;
    let value = on(ruby, move || SpecMount::new(run))?;
    owned_as::<RMount>(ruby, value, class)
}

fn mount_overriding_default(ruby: &Ruby, class: RClass, run: Value) -> Result<Value, Error> {
    let run = String::from_ruby(ruby, run)?;
    let value = on(ruby, move || SpecMount::overriding_default(run))?;
    owned_as::<RMount>(ruby, value, class)
}

fn group_new(ruby: &Ruby, class: RClass, name: Value, members: Value) -> Result<Value, Error> {
    let name = String::from_ruby(ruby, name)?;
    let members = Vec::<String>::from_ruby(ruby, members)?;
    let value = on(ruby, move || SpecGroup::new(name, members))?;
    owned_as::<RGroup>(ruby, value, class)
}

/// `SpecOutput::default_output` (`src/spec/output.rs:211-214`), a builder
/// taking no argument, which no field shares its name with.
fn output_default_output(ruby: &Ruby, rb_self: Obj<ROutput>) -> Result<Obj<ROutput>, Error> {
    rb_self.check_frozen()?;
    let value = Arc::unwrap_or_clone(rb_self.held().get(ruby)?);
    let built = on(ruby, move || value.default_output())?;
    rb_self.held().set(Arc::new(built));
    Ok(rb_self)
}

pub fn init(ruby: &Ruby, usage: RModule, native: RModule) -> Result<(), Error> {
    init_spec_and_command(ruby, usage)?;
    init_flag(ruby, usage)?;
    init_arg(ruby, usage)?;
    init_the_rest(ruby, usage)?;
    init_native(native)
}

/// `Spec`'s readers and writers, and `SpecCommand`'s.
fn init_spec_and_command(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let spec: RClass = usage.const_get("Spec")?;
    spec.define_alloc_func::<RSpec>();
    spec.define_private_method("initialize_copy", method!(initialize_copy::<RSpec>, 1))?;
    spec.define_singleton_method("default", method!(default::<RSpec>, 0))?;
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
            default_subcommand_help, default_subcommand_help_set, multicall, config,
            unknown_flags, unknown_env
        ],
        map[complete, views, flagsets]
    );
    writers!(
        spec,
        RSpec,
        [
            name,
            bin,
            cmd,
            version,
            long_version,
            usage,
            sources,
            source_code_link_template,
            repository,
            author,
            about,
            about_long,
            about_md,
            license,
            logo,
            logo_style,
            before_help,
            after_help,
            before_help_long,
            after_help_long,
            help_template,
            disable_help,
            min_usage_version,
            examples,
            outputs,
            select,
            exit_codes,
            default_subcommand,
            default_subcommand_flags,
            default_subcommand_flags_set,
            default_subcommand_on_empty,
            default_subcommand_on_empty_set,
            default_subcommand_help,
            default_subcommand_help_set,
            multicall,
            config,
            unknown_flags,
            unknown_env,
            complete,
            views,
            flagsets
        ]
    );
    spec.define_method("is_empty", method!(spec_is_empty, 0))?;
    init_command(ruby, usage)
}

/// `SpecCommand`'s readers and writers.
fn init_command(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let command = class!(ruby, usage, "SpecCommand", RCommand, default);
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
            outputs, select, exit_codes, envs
        ],
        map[subcommands, complete]
    );
    writers!(
        command,
        RCommand,
        [
            full_cmd,
            usage,
            args,
            clause,
            flags,
            mounts,
            groups,
            deprecated,
            deprecated_warn_at,
            deprecated_remove_at,
            effect,
            unknown_flags,
            hide,
            help_heading,
            surface,
            available_if,
            display_order,
            mounted,
            flags_from_mount,
            subcommand_required,
            subcommand_help_heading,
            subcommand_value_name,
            next_line_help,
            flatten_help,
            term_width,
            max_term_width,
            external_subcommand,
            arg_required_else_help,
            disable_help_flag,
            disable_help_subcommand,
            disable_version_flag,
            dont_delimit_trailing_values,
            args_override_self,
            subcommand_negates_reqs,
            args_conflicts_with_subcommands,
            subcommand_precedence_over_arg,
            allow_missing_positional,
            restart_token,
            help,
            help_long,
            help_md,
            name,
            aliases,
            hidden_aliases,
            before_help,
            before_help_long,
            before_help_md,
            after_help,
            after_help_long,
            after_help_md,
            examples,
            headings,
            outputs,
            select,
            exit_codes,
            envs,
            subcommands,
            complete
        ]
    );
    command.define_singleton_method("usage", function!(command_usage, 1))?;
    command.define_method("all_subcommands", method!(command_all_subcommands, 0))?;
    command.define_method("max_effect", method!(command_max_effect, 0))?;

    Ok(())
}

/// `SpecFlag`'s writers (`gems/usage_lib/docs/contributors/design.md`, "Readers
/// and writers").
fn flag_writers(flag: RClass) -> Result<(), Error> {
    writers!(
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
    Ok(())
}

/// `SpecFlag`'s readers and methods.
fn init_flag(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let flag = class!(ruby, usage, "SpecFlag", RFlag, default);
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
    flag_writers(flag)?;
    flag.define_method("allow_hyphen_values", method!(flag_allow_hyphen_values, 0))?;
    flag.define_singleton_method("usage", function!(flag_usage, 1))?;
    flag.define_method("to_s", method!(flag_to_s, 0))?;
    flag.define_method("==", method!(flag_eq, 1))?;
    flag.define_method("eql?", method!(flag_eq, 1))?;
    flag.define_method("hash", method!(flag_hash, 0))?;

    Ok(())
}

/// `SpecArg`'s writers (`gems/usage_lib/docs/contributors/design.md`, "Readers
/// and writers").
fn arg_writers(arg: RClass) -> Result<(), Error> {
    writers!(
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
    Ok(())
}

/// `SpecArg`'s readers and methods.
fn init_arg(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let arg = class!(ruby, usage, "SpecArg", RArg, default);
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
    arg_writers(arg)?;
    arg.define_singleton_method("usage", function!(arg_usage, 1))?;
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
    let choices = class!(ruby, usage, "SpecChoices", RChoices, default);
    choices.define_singleton_method("new", method!(choices_new, 1))?;
    readers!(
        choices,
        RChoices,
        [choices, details, ignore_case, strict, run]
    );
    writers!(
        choices,
        RChoices,
        [choices, details, ignore_case, strict, run]
    );
    choices.define_singleton_method("run", function!(choices_run, 1))?;
    choices.define_method("env", method!(choices_env, 0))?;
    #[cfg(feature = "unstable_choices_env")]
    unstable_choices_env(choices)?;
    choices.define_method("values", method!(choices_values, 0))?;

    let clause = class!(ruby, usage, "SpecClause", RClause, default);
    readers!(
        clause,
        RClause,
        [name, separator, flags, args, help, help_long, usage]
    );
    writers!(
        clause,
        RClause,
        [name, separator, flags, args, help, help_long, usage]
    );
    clause.define_singleton_method("usage", function!(clause_usage, 1))?;

    let complete = class!(ruby, usage, "SpecComplete", RComplete, default);
    readers!(complete, RComplete, [name, type_]);
    complete.define_singleton_method("new", method!(complete_new, 1))?;
    builder_or_reader!(complete, RComplete, run: String);
    builder_or_reader!(complete, RComplete, delegate: String);
    builder_or_reader!(complete, RComplete, descriptions: bool);
    writers!(
        complete,
        RComplete,
        [name, run, descriptions, type_, delegate]
    );

    let example = class!(ruby, cmd_module, "SpecExample", RExample, default);
    readers!(example, RExample, [code]);
    example.define_singleton_method("new", method!(example_new, 1))?;
    builder_or_reader!(example, RExample, header: String);
    builder_or_reader!(example, RExample, help: String);
    builder_or_reader!(example, RExample, lang: String);
    writers!(example, RExample, [code, header, help, lang]);
    let heading = class!(ruby, cmd_module, "SpecHeading", RHeading, default);
    heading.define_singleton_method("new", method!(heading_new, 2))?;
    readers!(heading, RHeading, [title, help]);
    writers!(heading, RHeading, [title, help]);

    let exit_code = class!(ruby, usage, "SpecExitCode", RExitCode, default);
    exit_code.define_singleton_method("new", method!(exit_code_new, 2))?;
    readers!(exit_code, RExitCode, [code, help]);
    writers!(exit_code, RExitCode, [code, help]);

    let env = class!(ruby, usage, "SpecEnv", REnv, default);
    env.define_singleton_method("new", method!(env_new, 1))?;
    readers!(env, REnv, [name]);
    builder_or_reader!(env, REnv, help: String);
    builder_or_reader!(env, REnv, help_long: String);
    builder_or_reader!(env, REnv, default_note: String);
    builder_or_reader!(env, REnv, deprecated: String);
    builder_or_reader!(env, REnv, hide: bool);
    writers!(
        env,
        REnv,
        [name, help, help_long, default_note, deprecated, hide]
    );
    env.define_method("==", method!(env_eq, 1))?;

    init_the_rest_after_exit_code(ruby, usage)
}

/// The smaller structs from `SpecGroup` on.
fn init_the_rest_after_exit_code(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let group = class!(ruby, usage, "SpecGroup", RGroup, default);
    group.define_singleton_method("new", method!(group_new, 2))?;
    readers!(group, RGroup, [name, members, required, multiple]);
    writers!(group, RGroup, [name, members, required, multiple]);
    group.define_method("usage", method!(group_usage, 0))?;
    group.define_method("to_s", method!(group_to_s, 0))?;

    let mount = class!(ruby, usage, "SpecMount", RMount, default);
    mount.define_singleton_method("new", method!(mount_new, 1))?;
    mount.define_singleton_method("overriding_default", method!(mount_overriding_default, 1))?;
    readers!(mount, RMount, [run, synopsis, overrides_default]);
    writers!(mount, RMount, [run, synopsis, overrides_default]);
    mount.define_method("usage", method!(mount_usage, 0))?;
    mount.define_method("to_s", method!(mount_to_s, 0))?;

    let output = class!(ruby, usage, "SpecOutput", ROutput, default);
    output.define_singleton_method("new", method!(output_new, 1))?;
    readers!(output, ROutput, [name, default, hide, select]);
    builder_or_reader!(output, ROutput, framing: Framing);
    builder_or_reader!(output, ROutput, media_type: String);
    builder_or_reader!(output, ROutput, help: String);
    builder_or_reader!(output, ROutput, schema: String);
    output.define_method("default_output", method!(output_default_output, 0))?;
    writers!(
        output,
        ROutput,
        [name, media_type, framing, help, schema, default, hide, select]
    );

    let unknown_env = class!(ruby, usage, "SpecUnknownEnv", RUnknownEnv, default);
    unknown_env.define_singleton_method("new", method!(unknown_env_new, 1))?;
    readers!(unknown_env, RUnknownEnv, [prefix]);
    builder_or_reader!(unknown_env, RUnknownEnv, allow: String);
    writers!(unknown_env, RUnknownEnv, [prefix, allow]);
    unknown_env.define_method("==", method!(unknown_env_eq, 1))?;

    let view = class!(ruby, usage, "SpecView", RView, default);
    readers!(view, RView, [id, name, bin, root, all_globals, globals]);
    writers!(view, RView, [id, name, bin, root, all_globals, globals]);
    view.define_method("to_s", method!(view_to_s, 0))?;

    let flag_set = class!(ruby, usage, "SpecFlagSet", RFlagSet, default);
    readers!(flag_set, RFlagSet, [name, flags, uses]);
    writers!(flag_set, RFlagSet, [name, flags, uses]);
    let flag_use = class!(ruby, usage, "SpecUse", RUse);
    readers!(flag_use, RUse, [names, at]);
    writers!(flag_use, RUse, [names, at]);
    init_config(ruby, spec_class(usage)?)?;
    init_token(ruby, usage)
}

/// `TokenBinding`'s readers and writers (`src/parse.rs:375-388`).
fn init_token(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let parse = usage.define_module("Parse")?;
    let token = class!(ruby, parse, "TokenBinding", RToken);
    readers!(token, RToken, [index, word, synthesized, roles]);
    writers!(token, RToken, [index, word, synthesized, roles]);
    Ok(())
}

/// `Spec`, which `spec.rs` defines.
fn spec_class(usage: RModule) -> Result<RClass, Error> {
    usage.const_get("Spec")
}

/// The config model's classes (`gems/usage_lib/docs/contributors/design.md`,
/// "The config tree").
fn init_config(ruby: &Ruby, spec: RClass) -> Result<(), Error> {
    let module = spec.define_module("Config")?;
    let config = class!(ruby, module, "SpecConfig", RConfig, default);
    readers!(config, RConfig, [files], map[props, sources]);
    writers!(config, RConfig, [props, sources, files]);
    let source = class!(ruby, module, "SpecConfigSource", RConfigSource, default);
    readers!(source, RConfigSource, [name, doc_hint, set_hint]);
    writers!(source, RConfigSource, [name, doc_hint, set_hint]);
    let file = class!(ruby, module, "SpecConfigFile", RConfigFile, default);
    readers!(file, RConfigFile, [path, findup, scope, format]);
    writers!(file, RConfigFile, [path, findup, scope, format]);
    let choice = class!(ruby, module, "SpecConfigChoice", RConfigChoice);
    readers!(choice, RConfigChoice, [value, help]);
    writers!(choice, RConfigChoice, [value, help]);
    let prop = class!(ruby, module, "SpecConfigProp", RConfigProp, default);
    readers!(
        prop,
        RConfigProp,
        [
            optional,
            aliases,
            default,
            default_note,
            data_type,
            value_type,
            envs,
            deprecated_envs,
            cli,
            long_help,
            help_heading,
            choices,
            merge,
            scope,
            deprecated,
            deprecated_warn_at,
            deprecated_remove_at,
            renamed_to,
            hide,
            since,
            parse,
            writes_to,
            examples,
            default_list,
            extensions
        ],
        map[bindings]
    );
    builder_or_reader!(prop, RConfigProp, env: String);
    builder_or_reader!(prop, RConfigProp, help: String);
    writers!(
        prop,
        RConfigProp,
        [
            optional,
            aliases,
            default,
            default_note,
            data_type,
            value_type,
            env,
            envs,
            deprecated_envs,
            cli,
            bindings,
            help,
            long_help,
            help_heading,
            choices,
            merge,
            scope,
            deprecated,
            deprecated_warn_at,
            deprecated_remove_at,
            renamed_to,
            hide,
            since,
            parse,
            writes_to,
            examples,
            default_list,
            extensions
        ]
    );

    Ok(())
}

/// `SpecChoices`' items only `unstable_choices_env` compiles: the field
/// `env`'s writer and `set_env` (`src/spec/choices.rs:26-28`, `:98-101`).
#[cfg(feature = "unstable_choices_env")]
fn unstable_choices_env(choices: RClass) -> Result<(), Error> {
    fn set_env(ruby: &Ruby, rb_self: Obj<RChoices>, env: Value) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let env = Option::<String>::from_ruby(ruby, env)?;
        let mut choices = Arc::unwrap_or_clone(rb_self.held().get(ruby)?);
        let choices = on(ruby, move || {
            choices.set_env(env);
            choices
        })?;
        rb_self.held().set(Arc::new(choices));
        Ok(())
    }
    /// `SpecChoices::env` (`src/spec/choices.rs:86-90`), a class method that
    /// takes the choices, since the field `env` keeps the instance's name.
    fn env_of(ruby: &Ruby, choices: Value) -> Result<Value, Error> {
        let choices = held::<RChoices>(choices)?.0.get(ruby)?;
        on(ruby, move || choices.env().map(str::to_owned))?.to_ruby(ruby)
    }
    writers!(choices, RChoices, [env]);
    choices.define_method("set_env", method!(set_env, 1))?;
    choices.define_singleton_method("env", function!(env_of, 1))?;
    Ok(())
}

/// The functions on `Native` that Ruby's methods call.
fn init_native(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("flag_env_names", function!(flag_env_names, 1))?;
    native.define_singleton_method("arg_env_names", function!(arg_env_names, 1))?;
    native.define_singleton_method("flag_from_str", function!(flag_from_str, 2))?;
    native.define_singleton_method("arg_from_str", function!(arg_from_str, 2))?;
    native.define_singleton_method("arg_from", function!(arg_from, 2))?;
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
