// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! usage's config model (usage-lib 7.6.0 `src/spec/config.rs`,
//! `src/spec/config_type.rs`): the structs as the rest of the spec model holds them
//! (`model.rs`), and the three enums with data, `SpecConfigValue`, `Base`, and
//! `SpecConfigType`, as Ruby values built from their variants' parts.

use std::collections::BTreeMap;
use std::str::FromStr;
use std::sync::Arc;

use ferro_usage_lib_dylib::config::into_config_value;
use ferro_usage_lib_dylib::from_ruby::FromRuby;
use ferro_usage_lib_dylib::native::{
    owned_as, RConfig, RConfigChoice, RConfigFile, RConfigProp, RConfigSource,
};
use ferro_usage_lib_dylib::to_ruby::ToRuby;
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby, Value,
};
use usage::spec::config::{SpecConfig, SpecConfigProp, SpecConfigValue};
use usage::spec::config_type::{Base, SpecConfigType};

use crate::failure::{classify, Failure};
use crate::{on, settle};

/// `SpecConfigValue::display` and its derived `Debug`
/// (`src/spec/config.rs:148-169`).
fn value_text(ruby: &Ruby, value: Value, debug: bool) -> Result<String, Error> {
    let value = SpecConfigValue::from_ruby(ruby, value)?;
    on(ruby, move || {
        if debug {
            format!("{value:?}")
        } else {
            value.display()
        }
    })
}

fn value_from(ruby: &Ruby, value: Value) -> Result<Value, Error> {
    into_config_value(ruby, value)?.to_ruby(ruby)
}

/// `impl Display` and the derived `Debug` for `Base` and `SpecConfigType`,
/// `From<&str> for Base`, `SpecConfigType`'s `FromStr`, `Default`,
/// `simplified`, and `is_optional` (`src/spec/config_type.rs:18-160`).
fn base_text(ruby: &Ruby, base: Value, debug: bool) -> Result<String, Error> {
    let base = Base::from_ruby(ruby, base)?;
    on(ruby, move || {
        if debug {
            format!("{base:?}")
        } else {
            base.to_string()
        }
    })
}

fn base_from(ruby: &Ruby, name: String) -> Result<Value, Error> {
    on(ruby, move || Base::from(name.as_str()))?.to_ruby(ruby)
}

fn type_text(ruby: &Ruby, kind: Value, debug: bool) -> Result<String, Error> {
    let kind = SpecConfigType::from_ruby(ruby, kind)?;
    on(ruby, move || {
        if debug {
            format!("{kind:?}")
        } else {
            kind.to_string()
        }
    })
}

fn type_from_str(ruby: &Ruby, text: String) -> Result<RArray, Error> {
    let found =
        crate::capture(move || SpecConfigType::from_str(&text).map_err(|error| classify(&error)))
            .unwrap_or_else(|panic| Err(Failure::panicked(&panic)));
    settle(ruby, found, |ruby, kind| kind.to_ruby(ruby))
}

fn type_default(ruby: &Ruby) -> Result<Value, Error> {
    on(ruby, SpecConfigType::default)?.to_ruby(ruby)
}

fn type_simplified(ruby: &Ruby, kind: Value) -> Result<Value, Error> {
    let kind = SpecConfigType::from_ruby(ruby, kind)?;
    on(ruby, move || kind.simplified().clone())?.to_ruby(ruby)
}

fn type_is_optional(ruby: &Ruby, kind: Value) -> Result<bool, Error> {
    let kind = SpecConfigType::from_ruby(ruby, kind)?;
    on(ruby, move || kind.is_optional())
}

/// `SpecConfig::new` and `is_empty` (`src/spec/config.rs:312-320`,
/// `:396-404`).
fn config_new(ruby: &Ruby, class: RClass, props: Value) -> Result<Value, Error> {
    let props = BTreeMap::<String, SpecConfigProp>::from_ruby(ruby, props)?;
    let config = on(ruby, move || SpecConfig::new(props))?;
    owned_as::<RConfig>(ruby, config, class)
}

fn config_is_empty(ruby: &Ruby, rb_self: &RConfig) -> Result<bool, Error> {
    let config = rb_self.0.get(ruby)?;
    on(ruby, move || config.is_empty())
}

/// `SpecConfigProp::new` and its builder methods that share no field's
/// name, `deprecated_env` and `default_value` (`src/spec/config.rs:474-514`).
fn prop_new(ruby: &Ruby, class: RClass) -> Result<Value, Error> {
    let prop = on(ruby, SpecConfigProp::new)?;
    owned_as::<RConfigProp>(ruby, prop, class)
}

fn prop_build(
    ruby: &Ruby,
    rb_self: Obj<RConfigProp>,
    step: impl FnOnce(SpecConfigProp) -> SpecConfigProp,
) -> Result<Obj<RConfigProp>, Error> {
    rb_self.check_frozen()?;
    let prop = Arc::unwrap_or_clone(rb_self.0.get(ruby)?);
    let built = on(ruby, move || step(prop))?;
    rb_self.0.set(Arc::new(built));
    Ok(rb_self)
}

fn prop_deprecated_env(
    ruby: &Ruby,
    rb_self: Obj<RConfigProp>,
    env: Value,
) -> Result<Obj<RConfigProp>, Error> {
    let env = String::from_ruby(ruby, env)?;
    prop_build(ruby, rb_self, move |prop| prop.deprecated_env(env))
}

fn prop_default_value(
    ruby: &Ruby,
    rb_self: Obj<RConfigProp>,
    default: Value,
) -> Result<Obj<RConfigProp>, Error> {
    let default = into_config_value(ruby, default)?;
    prop_build(ruby, rb_self, move |prop| prop.default_value(default))
}

/// The derived `PartialEq` of the config structs.
macro_rules! equal {
    ($class:expr, $wrapper:ty) => {{
        fn equal(ruby: &Ruby, rb_self: &$wrapper, other: Value) -> Result<bool, Error> {
            let Ok(other) = <&$wrapper>::try_convert(other) else {
                return Ok(false);
            };
            Ok(*rb_self.0.get(ruby)? == *other.0.get(ruby)?)
        }
        $class.define_method("==", method!(equal, 1))?;
    }};
}

/// The classes' methods beyond the readers and writers `model.rs` defines.
pub fn init(usage: RModule, native: RModule) -> Result<(), Error> {
    let config_module: RModule = usage
        .const_get::<_, magnus::RClass>("Spec")?
        .const_get("Config")?;
    let config: magnus::RClass = config_module.const_get("SpecConfig")?;
    config.define_singleton_method("new", method!(config_new, 1))?;
    config.define_method("is_empty", method!(config_is_empty, 0))?;
    equal!(config, RConfig);
    let source: magnus::RClass = config_module.const_get("SpecConfigSource")?;
    equal!(source, RConfigSource);
    let file: magnus::RClass = config_module.const_get("SpecConfigFile")?;
    equal!(file, RConfigFile);
    let choice: magnus::RClass = config_module.const_get("SpecConfigChoice")?;
    equal!(choice, RConfigChoice);
    let prop: magnus::RClass = config_module.const_get("SpecConfigProp")?;
    prop.define_singleton_method("new", method!(prop_new, 0))?;
    prop.define_method("deprecated_env", method!(prop_deprecated_env, 1))?;
    prop.define_method("default_value", method!(prop_default_value, 1))?;
    equal!(prop, RConfigProp);

    native.define_singleton_method("config_value_text", function!(value_text, 2))?;
    native.define_singleton_method("config_value_from", function!(value_from, 1))?;
    native.define_singleton_method("config_base_text", function!(base_text, 2))?;
    native.define_singleton_method("config_base_from", function!(base_from, 1))?;
    native.define_singleton_method("config_type_text", function!(type_text, 2))?;
    native.define_singleton_method("config_type_from_str", function!(type_from_str, 1))?;
    native.define_singleton_method("config_type_default", function!(type_default, 0))?;
    native.define_singleton_method("config_type_simplified", function!(type_simplified, 1))?;
    native.define_singleton_method("config_type_is_optional", function!(type_is_optional, 1))?;
    Ok(())
}
