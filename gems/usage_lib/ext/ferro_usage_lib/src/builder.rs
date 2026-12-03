// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! usage's three builders (usage-lib 7.5.0 `src/spec/builder.rs`;
//! `doc/contributors/design/gems/usage_lib.md`, "Builders"): `SpecFlagBuilder`,
//! `SpecArgBuilder`, and `SpecCommandBuilder`. Each method of Rust's takes
//! `mut self` and answers `Self`; the Ruby method changes the builder and
//! answers it. `build` takes `self`, so it uses an unfrozen builder up, and
//! any later call raises `IOError`, as a used `Parser` does. A frozen builder
//! is not used up.
//!
//! The registrations below are written from the crate's source by the
//! plan's generator, one per builder method, in the crate's order.

use std::sync::{Mutex, PoisonError};

use magnus::{method, prelude::*, typed_data::Obj, Error, RClass, RModule, Ruby, TypedData, Value};
use usage::{
    SpecArg, SpecArgBuilder, SpecCommand, SpecCommandBuilder, SpecCommandEffect, SpecComplete,
    SpecDefaultIf, SpecDoubleDashChoices, SpecFlag, SpecFlagAction, SpecFlagBuilder,
};

use crate::from_ruby::FromRuby;
use crate::model::{owned_as, wrap_in, RArg, RCommand, RFlag, Wraps};
use crate::on;

/// The instance variable a builder made by `Sub.builder` keeps `Sub` in, so
/// that its `build` answers an instance of `Sub`, as the builder a subclass
/// asks for builds the subclass's value
/// (`doc/contributors/design/translation.md`, the rows for a class method on
/// a subclass). A builder made by `SpecFlag.builder` keeps nothing, and `dup`
/// carries what there is.
const BUILT: &str = "@built";

/// The class a builder's `build` answers an instance of: the one `builder` was
/// called on, or `W`'s own.
fn built_class<W: Wraps>(ruby: &Ruby, builder: Value) -> Result<RClass, Error> {
    Ok(kept(builder)?.unwrap_or_else(|| <W as TypedData>::class(ruby)))
}

/// Keeps `class` in `builder` where it is not `W`'s own class.
fn keep_built<W: Wraps>(ruby: &Ruby, builder: Value, class: RClass) -> Result<(), Error> {
    if class.equal(<W as TypedData>::class(ruby))? {
        return Ok(());
    }
    builder
        .funcall::<_, _, Value>("instance_variable_set", (BUILT, class))
        .map(|_| ())
}

/// The class `builder` keeps, if it keeps one.
fn kept(builder: Value) -> Result<Option<RClass>, Error> {
    builder.funcall("instance_variable_get", (BUILT,))
}

/// Where a builder is: made, used up by `build`, or allocated by Ruby and
/// never made (`dup`'s copy before `initialize_copy`).
#[derive(Default)]
enum Slot<B> {
    #[default]
    Empty,
    Ready(B),
    Built,
}

/// A builder of usage's, as a Ruby object holds it.
pub struct Builder<B>(Mutex<Slot<B>>);

impl<B> Default for Builder<B> {
    fn default() -> Self {
        Self(Mutex::new(Slot::Empty))
    }
}

impl<B: Clone> Builder<B> {
    const fn ready(builder: B) -> Self {
        Self(Mutex::new(Slot::Ready(builder)))
    }

    /// The builder, taken out, or the error its state raises.
    fn take(&self, ruby: &Ruby, class: &str) -> Result<B, Error> {
        let taken = std::mem::take(&mut *self.0.lock().unwrap_or_else(PoisonError::into_inner));
        match taken {
            Slot::Ready(builder) => Ok(builder),
            other => {
                let error = Self::refusal(ruby, class, &other);
                self.put(other);
                Err(error)
            }
        }
    }

    /// A copy of the builder, which stays as it is, or the error its state
    /// raises. The lock is held throughout, so a thread or a Ractor that
    /// copies at the same time never finds the slot empty, as it would
    /// between a `take` and a `put`.
    fn copy(&self, ruby: &Ruby, class: &str) -> Result<B, Error> {
        match &*self.0.lock().unwrap_or_else(PoisonError::into_inner) {
            Slot::Ready(builder) => Ok(builder.clone()),
            other => Err(Self::refusal(ruby, class, other)),
        }
    }

    fn refusal(ruby: &Ruby, class: &str, slot: &Slot<B>) -> Error {
        match slot {
            Slot::Built => Error::new(
                ruby.exception_io_error(),
                format!("{class} consumed by build"),
            ),
            _ => Error::new(
                ruby.exception_type_error(),
                format!("uninitialized {class}"),
            ),
        }
    }

    /// The builder `build` turns into a value. An unfrozen builder is taken,
    /// so `build` uses it up. A frozen one is copied and stays as it was,
    /// since a frozen object cannot record that it was used
    /// (`doc/contributors/design/translation.md`, the consumed-value row).
    fn finish(&self, ruby: &Ruby, class: &str, frozen: bool) -> Result<B, Error> {
        if frozen {
            return self.copy(ruby, class);
        }
        let builder = self.take(ruby, class)?;
        self.put(Slot::Built);
        Ok(builder)
    }

    fn put(&self, slot: Slot<B>) {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner) = slot;
    }

    /// Runs one of the builder's methods, under `catch_unwind`. A panic
    /// leaves the builder as it was.
    fn run(&self, ruby: &Ruby, class: &str, method: impl FnOnce(B) -> B) -> Result<(), Error> {
        let builder = self.take(ruby, class)?;
        let kept = builder.clone();
        match on(ruby, move || method(builder)) {
            Ok(next) => {
                self.put(Slot::Ready(next));
                Ok(())
            }
            Err(error) => {
                self.put(Slot::Ready(kept));
                Err(error)
            }
        }
    }
}

/// `Ferro::UsageLib::SpecFlagBuilder` (src/spec/builder.rs:47-514).
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecFlagBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RFlagBuilder(Builder<SpecFlagBuilder>);

impl RFlagBuilder {
    /// Runs one builder method; a frozen builder raises `FrozenError`.
    fn step(
        &self,
        ruby: &Ruby,
        method: impl FnOnce(SpecFlagBuilder) -> SpecFlagBuilder,
    ) -> Result<(), Error> {
        self.0.run(ruby, "Ferro::UsageLib::SpecFlagBuilder", method)
    }
}

/// `SpecFlagBuilder::new`, `SpecFlag::builder`, and `build`.
mod specflagbuilder_terminals {
    use super::*;

    pub fn new(ruby: &Ruby, class: RClass) -> Result<Obj<RFlagBuilder>, Error> {
        let builder = on(ruby, SpecFlagBuilder::new)?;
        wrap_in(ruby, RFlagBuilder(Builder::ready(builder)), class)
    }

    pub fn of_built(ruby: &Ruby, class: RClass) -> Result<Value, Error> {
        let builder = on(ruby, SpecFlag::builder)?;
        let object = ruby
            .obj_wrap(RFlagBuilder(Builder::ready(builder)))
            .as_value();
        keep_built::<RFlag>(ruby, object, class)?;
        Ok(object)
    }

    pub fn build(ruby: &Ruby, rb_self: Obj<RFlagBuilder>) -> Result<Value, Error> {
        let builder = rb_self.0.finish(
            ruby,
            "Ferro::UsageLib::SpecFlagBuilder",
            rb_self.is_frozen(),
        )?;
        let value = on(ruby, move || builder.build())?;
        owned_as::<RFlag>(ruby, value, built_class::<RFlag>(ruby, rb_self.as_value())?)
    }

    pub fn initialize_copy(
        ruby: &Ruby,
        rb_self: Obj<RFlagBuilder>,
        other: Value,
    ) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let from = other;
        let other = <&RFlagBuilder>::try_convert(other)?;
        let builder = other.0.copy(ruby, "Ferro::UsageLib::SpecFlagBuilder")?;
        rb_self.0.put(Slot::Ready(builder));
        if let Some(class) = kept(from)? {
            rb_self
                .as_value()
                .funcall::<_, _, Value>("instance_variable_set", (BUILT, class))?;
        }
        Ok(())
    }

    pub fn debug(ruby: &Ruby, rb_self: Obj<RFlagBuilder>) -> Result<String, Error> {
        let builder = rb_self.0.copy(ruby, "Ferro::UsageLib::SpecFlagBuilder")?;
        let text = format!("{builder:?}");
        Ok(text)
    }
}

/// `Ferro::UsageLib::SpecArgBuilder` (src/spec/builder.rs:522-851).
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecArgBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RArgBuilder(Builder<SpecArgBuilder>);

impl RArgBuilder {
    /// Runs one builder method; a frozen builder raises `FrozenError`.
    fn step(
        &self,
        ruby: &Ruby,
        method: impl FnOnce(SpecArgBuilder) -> SpecArgBuilder,
    ) -> Result<(), Error> {
        self.0.run(ruby, "Ferro::UsageLib::SpecArgBuilder", method)
    }
}

/// `SpecArgBuilder::new`, `SpecArg::builder`, and `build`.
mod specargbuilder_terminals {
    use super::*;

    pub fn new(ruby: &Ruby, class: RClass) -> Result<Obj<RArgBuilder>, Error> {
        let builder = on(ruby, SpecArgBuilder::new)?;
        wrap_in(ruby, RArgBuilder(Builder::ready(builder)), class)
    }

    pub fn of_built(ruby: &Ruby, class: RClass) -> Result<Value, Error> {
        let builder = on(ruby, SpecArg::builder)?;
        let object = ruby
            .obj_wrap(RArgBuilder(Builder::ready(builder)))
            .as_value();
        keep_built::<RArg>(ruby, object, class)?;
        Ok(object)
    }

    pub fn build(ruby: &Ruby, rb_self: Obj<RArgBuilder>) -> Result<Value, Error> {
        let builder =
            rb_self
                .0
                .finish(ruby, "Ferro::UsageLib::SpecArgBuilder", rb_self.is_frozen())?;
        let value = on(ruby, move || builder.build())?;
        owned_as::<RArg>(ruby, value, built_class::<RArg>(ruby, rb_self.as_value())?)
    }

    pub fn initialize_copy(
        ruby: &Ruby,
        rb_self: Obj<RArgBuilder>,
        other: Value,
    ) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let from = other;
        let other = <&RArgBuilder>::try_convert(other)?;
        let builder = other.0.copy(ruby, "Ferro::UsageLib::SpecArgBuilder")?;
        rb_self.0.put(Slot::Ready(builder));
        if let Some(class) = kept(from)? {
            rb_self
                .as_value()
                .funcall::<_, _, Value>("instance_variable_set", (BUILT, class))?;
        }
        Ok(())
    }

    pub fn debug(ruby: &Ruby, rb_self: Obj<RArgBuilder>) -> Result<String, Error> {
        let builder = rb_self.0.copy(ruby, "Ferro::UsageLib::SpecArgBuilder")?;
        let text = format!("{builder:?}");
        Ok(text)
    }
}

/// `Ferro::UsageLib::SpecCommandBuilder` (src/spec/builder.rs:859-1155).
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecCommandBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RCommandBuilder(Builder<SpecCommandBuilder>);

impl RCommandBuilder {
    /// Runs one builder method; a frozen builder raises `FrozenError`.
    fn step(
        &self,
        ruby: &Ruby,
        method: impl FnOnce(SpecCommandBuilder) -> SpecCommandBuilder,
    ) -> Result<(), Error> {
        self.0
            .run(ruby, "Ferro::UsageLib::SpecCommandBuilder", method)
    }
}

/// `SpecCommandBuilder::new`, `SpecCommand::builder`, and `build`.
mod speccommandbuilder_terminals {
    use super::*;

    pub fn new(ruby: &Ruby, class: RClass) -> Result<Obj<RCommandBuilder>, Error> {
        let builder = on(ruby, SpecCommandBuilder::new)?;
        wrap_in(ruby, RCommandBuilder(Builder::ready(builder)), class)
    }

    pub fn of_built(ruby: &Ruby, class: RClass) -> Result<Value, Error> {
        let builder = on(ruby, SpecCommand::builder)?;
        let object = ruby
            .obj_wrap(RCommandBuilder(Builder::ready(builder)))
            .as_value();
        keep_built::<RCommand>(ruby, object, class)?;
        Ok(object)
    }

    pub fn build(ruby: &Ruby, rb_self: Obj<RCommandBuilder>) -> Result<Value, Error> {
        let builder = rb_self.0.finish(
            ruby,
            "Ferro::UsageLib::SpecCommandBuilder",
            rb_self.is_frozen(),
        )?;
        let value = on(ruby, move || builder.build())?;
        owned_as::<RCommand>(
            ruby,
            value,
            built_class::<RCommand>(ruby, rb_self.as_value())?,
        )
    }

    pub fn initialize_copy(
        ruby: &Ruby,
        rb_self: Obj<RCommandBuilder>,
        other: Value,
    ) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let from = other;
        let other = <&RCommandBuilder>::try_convert(other)?;
        let builder = other.0.copy(ruby, "Ferro::UsageLib::SpecCommandBuilder")?;
        rb_self.0.put(Slot::Ready(builder));
        if let Some(class) = kept(from)? {
            rb_self
                .as_value()
                .funcall::<_, _, Value>("instance_variable_set", (BUILT, class))?;
        }
        Ok(())
    }

    pub fn debug(ruby: &Ruby, rb_self: Obj<RCommandBuilder>) -> Result<String, Error> {
        let builder = rb_self
            .0
            .copy(ruby, "Ferro::UsageLib::SpecCommandBuilder")?;
        let text = format!("{builder:?}");
        Ok(text)
    }
}

/// One builder method per entry: converts each argument as a writer does,
/// then runs the method on the builder (a frozen one raises
/// `FrozenError`), and answers the builder.
macro_rules! builder_methods {
    ($class:expr, $wrapper:ty, [$($(#[$attr:meta])* $name:ident/$arity:tt($($arg:ident: $ty:ty),*)),* $(,)?]) => {
        $(
            $(#[$attr])*
            {
                fn step(ruby: &Ruby, rb_self: Obj<$wrapper>, $($arg: Value),*) -> Result<Obj<$wrapper>, Error> {
                    rb_self.check_frozen()?;
                    $(
                        let $arg = <$ty as FromRuby>::from_ruby(ruby, $arg)?;
                    )*
                    rb_self.step(ruby, move |builder| builder.$name($($arg),*))?;
                    Ok(rb_self)
                }
                $class.define_method(stringify!($name), method!(step, $arity))?;
            }
        )*
    };
}

/// `SpecFlagBuilder`'s class and methods.
fn init_specflagbuilder(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let class = usage.define_class("SpecFlagBuilder", ruby.class_object())?;
    class.define_alloc_func::<RFlagBuilder>();
    class.define_singleton_method("new", method!(specflagbuilder_terminals::new, 0))?;
    class.define_private_method(
        "initialize_copy",
        method!(specflagbuilder_terminals::initialize_copy, 1),
    )?;
    class.define_method("build", method!(specflagbuilder_terminals::build, 0))?;
    class.define_method("debug", method!(specflagbuilder_terminals::debug, 0))?;
    usage
        .const_get::<_, magnus::RClass>("SpecFlag")?
        .define_singleton_method("builder", method!(specflagbuilder_terminals::of_built, 0))?;
    builder_methods!(class, RFlagBuilder, [
        name/1(name: String),
        short/1(c: char),
        shorts/1(chars: Vec<char>),
        long/1(name: String),
        longs/1(names: Vec<String>),
        default_value/1(value: String),
        default_values/1(values: Vec<String>),
        help/1(text: String),
        help_long/1(text: String),
        help_md/1(text: String),
        note/1(text: String),
        warning/1(text: String),
        surface/1(surface: String),
        available_if/1(condition: String),
        var/1(is_var: bool),
        var_min/1(min: usize),
        var_max/1(max: usize),
        required/1(is_required: bool),
        required_if/1(flag: String),
        required_if_any/1(flags: Vec<String>),
        required_if_eq/2(selector: String, value: String),
        required_if_eq_all/1(conditions: Vec<(String, String)>),
        required_unless/1(flag: String),
        required_unless_any/1(flags: Vec<String>),
        required_unless_all/1(flags: Vec<String>),
        global/1(is_global: bool),
        hide/1(is_hidden: bool),
        count/1(is_count: bool),
        allow_hyphen_values/1(allow: bool),
        require_equals/1(require: bool),
        value_optional/1(optional: bool),
        bool_value/1(enabled: bool),
        default_missing/1(value: String),
        arg/1(arg: SpecArg),
        negate/1(negate: String),
        override_with/1(flag: String),
        overrides_with/1(flags: Vec<String>),
        require/1(flag: String),
        requires/1(flags: Vec<String>),
        requires_if/2(value: String, flag: String),
        requires_ifs/1(requirements: Vec<(String, String)>),
        default_if/2(selector: String, value: String),
        default_if_eq/3(selector: String, when: String, value: String),
        default_ifs/1(conditions: Vec<SpecDefaultIf>),
        help_heading/1(help_heading: String),
        action/1(action: SpecFlagAction),
        env/1(env: String),
        env_fallback/1(env: String),
        deprecated_env/1(env: String),
        deprecated/1(msg: String),
        deprecated_warn_at/1(version: String),
        deprecated_remove_at/1(version: String),
        usage/1(usage: String),
        help_first_line/1(text: String),
        effect/1(effect: SpecCommandEffect),
    ]);
    Ok(())
}

/// `SpecArgBuilder`'s class and methods.
fn init_specargbuilder(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let class = usage.define_class("SpecArgBuilder", ruby.class_object())?;
    class.define_alloc_func::<RArgBuilder>();
    class.define_singleton_method("new", method!(specargbuilder_terminals::new, 0))?;
    class.define_private_method(
        "initialize_copy",
        method!(specargbuilder_terminals::initialize_copy, 1),
    )?;
    class.define_method("build", method!(specargbuilder_terminals::build, 0))?;
    class.define_method("debug", method!(specargbuilder_terminals::debug, 0))?;
    usage
        .const_get::<_, magnus::RClass>("SpecArg")?
        .define_singleton_method("builder", method!(specargbuilder_terminals::of_built, 0))?;
    builder_methods!(class, RArgBuilder, [
        surface/1(surface: String),
        available_if/1(condition: String),
        name/1(name: String),
        sigil/1(sigil: String),
        value_names/1(names: Vec<String>),
        default_value/1(value: String),
        default_values/1(values: Vec<String>),
        help/1(text: String),
        help_long/1(text: String),
        help_md/1(text: String),
        note/1(text: String),
        warning/1(text: String),
        var/1(is_var: bool),
        var_min/1(min: usize),
        var_max/1(max: usize),
        required/1(is_required: bool),
        requires/1(selectors: Vec<String>),
        required_if_any/1(selectors: Vec<String>),
        required_if_eq/2(selector: String, value: String),
        required_if_eq_all/1(conditions: Vec<(String, String)>),
        required_unless_any/1(selectors: Vec<String>),
        required_unless_all/1(selectors: Vec<String>),
        hide/1(is_hidden: bool),
        help_heading/1(help_heading: String),
        env/1(env: String),
        env_fallback/1(env: String),
        deprecated_env/1(env: String),
        double_dash/1(behavior: SpecDoubleDashChoices),
        choices/1(choices: Vec<String>),
        validate/1(expression: String),
        validate_error/1(message: String),
        choices_run/1(run: String),
        #[cfg(feature = "unstable_choices_env")]
        choices_env/1(env: String),
        usage/1(usage: String),
        help_first_line/1(text: String),
        effect/1(effect: SpecCommandEffect),
        complete/1(complete: SpecComplete),
    ]);
    Ok(())
}

/// `SpecCommandBuilder`'s class and methods.
fn init_speccommandbuilder(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    let class = usage.define_class("SpecCommandBuilder", ruby.class_object())?;
    class.define_alloc_func::<RCommandBuilder>();
    class.define_singleton_method("new", method!(speccommandbuilder_terminals::new, 0))?;
    class.define_private_method(
        "initialize_copy",
        method!(speccommandbuilder_terminals::initialize_copy, 1),
    )?;
    class.define_method("build", method!(speccommandbuilder_terminals::build, 0))?;
    class.define_method("debug", method!(speccommandbuilder_terminals::debug, 0))?;
    usage
        .const_get::<_, magnus::RClass>("SpecCommand")?
        .define_singleton_method(
            "builder",
            method!(speccommandbuilder_terminals::of_built, 0),
        )?;
    builder_methods!(class, RCommandBuilder, [
        surface/1(surface: String),
        available_if/1(condition: String),
        name/1(name: String),
        alias/1(alias: String),
        aliases/1(aliases: Vec<String>),
        hidden_alias/1(alias: String),
        hidden_aliases/1(aliases: Vec<String>),
        flag/1(flag: SpecFlag),
        flags/1(flags: Vec<SpecFlag>),
        arg/1(arg: SpecArg),
        args/1(args: Vec<SpecArg>),
        help/1(text: String),
        help_long/1(text: String),
        help_md/1(text: String),
        hide/1(is_hidden: bool),
        subcommand_required/1(required: bool),
        subcommand_help_heading/1(heading: String),
        subcommand_value_name/1(name: String),
        term_width/1(width: usize),
        max_term_width/1(width: usize),
        external_subcommand/1(enabled: bool),
        disable_help_flag/1(disabled: bool),
        disable_help_subcommand/1(disabled: bool),
        disable_version_flag/1(disabled: bool),
        args_override_self/1(enabled: bool),
        subcommand_negates_reqs/1(enabled: bool),
        args_conflicts_with_subcommands/1(enabled: bool),
        subcommand_precedence_over_arg/1(enabled: bool),
        allow_missing_positional/1(enabled: bool),
        effect/1(effect: SpecCommandEffect),
        deprecated/1(msg: String),
        deprecated_warn_at/1(version: String),
        deprecated_remove_at/1(version: String),
        restart_token/1(token: String),
        subcommand/1(cmd: SpecCommand),
        subcommands/1(cmds: Vec<SpecCommand>),
        before_help/1(text: String),
        before_help_long/1(text: String),
        before_help_md/1(text: String),
        after_help/1(text: String),
        after_help_long/1(text: String),
        after_help_md/1(text: String),
        example/1(code: String),
        example_with_help/3(code: String, header: String, help: String),
    ]);
    Ok(())
}

/// Defines the builders' classes, their methods, and the `builder`
/// functions of the types they build.
pub fn init(ruby: &Ruby, usage: RModule) -> Result<(), Error> {
    init_specflagbuilder(ruby, usage)?;
    init_specargbuilder(ruby, usage)?;
    init_speccommandbuilder(ruby, usage)
}
