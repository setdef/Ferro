// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's three builders (usage-lib 7.6.0 `src/spec/builder.rs`): `SpecFlagBuilder`,
//! `SpecArgBuilder`, and `SpecCommandBuilder`. Each method of Rust's takes
//! `mut self` and answers `Self`; the Ruby method changes the builder and
//! answers it. `build` takes `self`, so it uses an unfrozen builder up, and
//! any later call raises `IOError`, as a used `Parser` does. A frozen builder
//! is not used up.
//!
//! The registrations below are written from the crate's source by the
//! plan's generator, one per builder method, in the crate's order.

use ferro_usage_lib_dylib::builder::{Builder, RArgBuilder, RCommandBuilder, RFlagBuilder, Slot};
use ferro_usage_lib_dylib::from_ruby::FromRuby;
use ferro_usage_lib_dylib::native::{owned_as, wrap_in, RArg, RCommand, RFlag, Wraps};
use magnus::{
    method, prelude::*, typed_data::Obj, Error, Object, RClass, RModule, Ruby, TypedData, Value,
};
use usage::{
    SpecArg, SpecArgBuilder, SpecCommand, SpecCommandBuilder, SpecCommandEffect, SpecComplete,
    SpecDefaultIf, SpecDoubleDashChoices, SpecFlag, SpecFlagAction, SpecFlagBuilder,
};

use crate::on;

/// The instance variable a builder made by `Sub.builder` keeps `Sub` in, so
/// that its `build` answers an instance of `Sub`, as the builder a subclass
/// asks for builds the subclass's value
/// (`docs/contributors/design/translation.md`, the rows for a class method on
/// a subclass). A builder made by `SpecFlag.builder` keeps nothing, and `dup`
/// carries what there is. The name has no `@`, so no Ruby code can name it:
/// `instance_variables` and `inspect` skip it, and a caller's own `@built`
/// is a different variable (magnus `ReprValue::ivar_set`).
const BUILT: &str = "built";

/// The class a builder's `build` answers an instance of: the one `builder` was
/// called on, or `W`'s own.
fn built_class<W: Wraps>(ruby: &Ruby, builder: impl Object) -> Result<RClass, Error> {
    Ok(kept(builder)?.unwrap_or_else(|| <W as TypedData>::class(ruby)))
}

/// Keeps `class` in `builder` where it is not `W`'s own class.
fn keep_built<W: Wraps>(ruby: &Ruby, builder: impl Object, class: RClass) -> Result<(), Error> {
    if class.equal(<W as TypedData>::class(ruby))? {
        return Ok(());
    }
    builder.ivar_set(BUILT, class)
}

/// The class `builder` keeps, if it keeps one.
fn kept(builder: impl Object) -> Result<Option<RClass>, Error> {
    builder.ivar_get(BUILT)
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
        let object = ruby.obj_wrap(RFlagBuilder(Builder::ready(builder)));
        keep_built::<RFlag>(ruby, object, class)?;
        Ok(object.as_value())
    }

    pub fn build(ruby: &Ruby, rb_self: Obj<RFlagBuilder>) -> Result<Value, Error> {
        let builder = rb_self
            .0
            .finish(ruby, RFlagBuilder::CLASS, rb_self.is_frozen())?;
        let value = on(ruby, move || builder.build())?;
        owned_as::<RFlag>(ruby, value, built_class::<RFlag>(ruby, rb_self)?)
    }

    pub fn initialize_copy(
        ruby: &Ruby,
        rb_self: Obj<RFlagBuilder>,
        other: Value,
    ) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let from = Obj::<RFlagBuilder>::try_convert(other)?;
        let other = <&RFlagBuilder>::try_convert(other)?;
        let builder = other.0.copy(ruby, RFlagBuilder::CLASS)?;
        rb_self.0.put(Slot::Ready(builder));
        if let Some(class) = kept(from)? {
            rb_self.ivar_set(BUILT, class)?;
        }
        Ok(())
    }

    pub fn debug(ruby: &Ruby, rb_self: Obj<RFlagBuilder>) -> Result<String, Error> {
        let builder = rb_self.0.copy(ruby, RFlagBuilder::CLASS)?;
        let text = format!("{builder:?}");
        Ok(text)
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
        let object = ruby.obj_wrap(RArgBuilder(Builder::ready(builder)));
        keep_built::<RArg>(ruby, object, class)?;
        Ok(object.as_value())
    }

    pub fn build(ruby: &Ruby, rb_self: Obj<RArgBuilder>) -> Result<Value, Error> {
        let builder = rb_self
            .0
            .finish(ruby, RArgBuilder::CLASS, rb_self.is_frozen())?;
        let value = on(ruby, move || builder.build())?;
        owned_as::<RArg>(ruby, value, built_class::<RArg>(ruby, rb_self)?)
    }

    pub fn initialize_copy(
        ruby: &Ruby,
        rb_self: Obj<RArgBuilder>,
        other: Value,
    ) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let from = Obj::<RArgBuilder>::try_convert(other)?;
        let other = <&RArgBuilder>::try_convert(other)?;
        let builder = other.0.copy(ruby, RArgBuilder::CLASS)?;
        rb_self.0.put(Slot::Ready(builder));
        if let Some(class) = kept(from)? {
            rb_self.ivar_set(BUILT, class)?;
        }
        Ok(())
    }

    pub fn debug(ruby: &Ruby, rb_self: Obj<RArgBuilder>) -> Result<String, Error> {
        let builder = rb_self.0.copy(ruby, RArgBuilder::CLASS)?;
        let text = format!("{builder:?}");
        Ok(text)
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
        let object = ruby.obj_wrap(RCommandBuilder(Builder::ready(builder)));
        keep_built::<RCommand>(ruby, object, class)?;
        Ok(object.as_value())
    }

    pub fn build(ruby: &Ruby, rb_self: Obj<RCommandBuilder>) -> Result<Value, Error> {
        let builder = rb_self
            .0
            .finish(ruby, RCommandBuilder::CLASS, rb_self.is_frozen())?;
        let value = on(ruby, move || builder.build())?;
        owned_as::<RCommand>(ruby, value, built_class::<RCommand>(ruby, rb_self)?)
    }

    pub fn initialize_copy(
        ruby: &Ruby,
        rb_self: Obj<RCommandBuilder>,
        other: Value,
    ) -> Result<(), Error> {
        rb_self.check_frozen()?;
        let from = Obj::<RCommandBuilder>::try_convert(other)?;
        let other = <&RCommandBuilder>::try_convert(other)?;
        let builder = other.0.copy(ruby, RCommandBuilder::CLASS)?;
        rb_self.0.put(Slot::Ready(builder));
        if let Some(class) = kept(from)? {
            rb_self.ivar_set(BUILT, class)?;
        }
        Ok(())
    }

    pub fn debug(ruby: &Ruby, rb_self: Obj<RCommandBuilder>) -> Result<String, Error> {
        let builder = rb_self.0.copy(ruby, RCommandBuilder::CLASS)?;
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
