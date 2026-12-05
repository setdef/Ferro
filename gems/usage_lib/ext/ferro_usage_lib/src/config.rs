// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! usage's config model (usage-lib 7.5.0 `src/spec/config.rs`,
//! `src/spec/config_type.rs`; `gems/usage_lib/docs/contributors/design.md`, "The
//! config tree"): the structs as the rest of the spec model holds them
//! (`model.rs`), and the three enums with data, `SpecConfigValue`, `Base`, and
//! `SpecConfigType`, as Ruby values built from their variants' parts.

use std::collections::BTreeMap;
use std::str::FromStr;
use std::sync::Arc;

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RClass, RModule, Ruby, Value,
};
use usage::spec::config::{SpecConfig, SpecConfigProp, SpecConfigValue};
use usage::spec::config_type::{Base, SpecConfigType};

use crate::failure::{classify, Failure};
use crate::from_ruby::{gem_class_name, instance, wrong_type, FromRuby};
use crate::model::{at, owned_as, ToRuby};
use crate::model::{RConfig, RConfigChoice, RConfigFile, RConfigProp, RConfigSource};
use crate::{on, settle};

/// A variant of a Ruby value class at `path`, from its parts.
fn variant(ruby: &Ruby, path: &str, parts: &[Value]) -> Result<Value, Error> {
    let value: Value = at(ruby, path)?.funcall("new", parts)?;
    value.freeze();
    Ok(value)
}

/// The Ruby name of a value's variant class, its last path segment, and
/// its parts, or `TypeError` when it is no variant of `path`.
fn parts(ruby: &Ruby, value: Value, path: &str) -> Result<(String, RArray), Error> {
    let value = instance(ruby, value, path)?;
    let name = gem_class_name(ruby, value)?;
    let short = name.rsplit("::").next().unwrap_or_default().to_owned();
    if value.respond_to("deconstruct", false)? {
        Ok((short, value.funcall("deconstruct", ())?))
    } else {
        let unit: String = value.funcall("name", ())?;
        Ok((unit, ruby.ary_new()))
    }
}

const VALUE: &str = "Spec::Config::SpecConfigValue";
const BASE: &str = "Spec::ConfigType::Base";
const TYPE: &str = "Spec::ConfigType::SpecConfigType";

impl ToRuby for SpecConfigValue {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        match self {
            Self::Bool(value) => variant(
                ruby,
                "Spec::Config::SpecConfigValue::Bool",
                &[value.to_ruby(ruby)?],
            ),
            Self::Int(value) => variant(
                ruby,
                "Spec::Config::SpecConfigValue::Int",
                &[value.to_ruby(ruby)?],
            ),
            Self::Float(value) => variant(
                ruby,
                "Spec::Config::SpecConfigValue::Float",
                &[ruby.float_from_f64(*value).as_value()],
            ),
            Self::String(value) => variant(
                ruby,
                "Spec::Config::SpecConfigValue::String",
                &[value.to_ruby(ruby)?],
            ),
        }
    }
}

impl FromRuby for SpecConfigValue {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let (name, parts) = parts(ruby, value, VALUE)?;
        let field = || parts.entry::<Value>(0);
        Ok(match name.as_str() {
            "Bool" => Self::Bool(bool::from_ruby(ruby, field()?)?),
            "Int" => Self::Int(i64::from_ruby(ruby, field()?)?),
            "Float" => Self::Float(f64::try_convert(field()?)?),
            "String" => Self::String(String::from_ruby(ruby, field()?)?),
            _ => return Err(wrong_type(ruby, value, VALUE)),
        })
    }
}

/// A Ruby value as Rust's `Into<SpecConfigValue>` takes it: a variant
/// itself, or `true`, `false`, an Integer, a Float, or a String, as the
/// five `From` impls take them (`src/spec/config.rs:171-199`).
pub fn into_config_value(ruby: &Ruby, value: Value) -> Result<SpecConfigValue, Error> {
    if value.funcall::<_, _, bool>("is_a?", (at(ruby, VALUE)?,))? {
        return SpecConfigValue::from_ruby(ruby, value);
    }
    if value.is_kind_of(ruby.class_true_class()) || value.is_kind_of(ruby.class_false_class()) {
        return Ok(SpecConfigValue::from(bool::from_ruby(ruby, value)?));
    }
    if value.is_kind_of(ruby.class_integer()) {
        return Ok(SpecConfigValue::from(i64::from_ruby(ruby, value)?));
    }
    if value.is_kind_of(ruby.class_float()) {
        return Ok(SpecConfigValue::from(f64::try_convert(value)?));
    }
    if value.is_kind_of(ruby.class_string()) {
        return Ok(SpecConfigValue::from(String::from_ruby(ruby, value)?));
    }
    Err(wrong_type(
        ruby,
        value,
        "true, false, Integer, Float, String, or Ferro::UsageLib::Spec::Config::SpecConfigValue",
    ))
}

impl ToRuby for Base {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let unit = |name: &str| at(ruby, &format!("{BASE}::{name}"));
        match self {
            Self::Bool => unit("Bool"),
            Self::String => unit("String"),
            Self::Int => unit("Int"),
            Self::Uint => unit("Uint"),
            Self::Float => unit("Float"),
            Self::Path => unit("Path"),
            Self::Url => unit("Url"),
            Self::Duration => unit("Duration"),
            Self::Object => unit("Object"),
            Self::Custom(name) => variant(ruby, &format!("{BASE}::Custom"), &[name.to_ruby(ruby)?]),
        }
    }
}

impl FromRuby for Base {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let (name, parts) = parts(ruby, value, BASE)?;
        Ok(match name.as_str() {
            "Bool" => Self::Bool,
            "String" => Self::String,
            "Int" => Self::Int,
            "Uint" => Self::Uint,
            "Float" => Self::Float,
            "Path" => Self::Path,
            "Url" => Self::Url,
            "Duration" => Self::Duration,
            "Object" => Self::Object,
            "Custom" => Self::Custom(String::from_ruby(ruby, parts.entry(0)?)?),
            _ => return Err(wrong_type(ruby, value, BASE)),
        })
    }
}

impl ToRuby for SpecConfigType {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        let path = |name: &str| format!("{TYPE}::{name}");
        match self {
            Self::Base(base) => variant(ruby, &path("Base"), &[base.to_ruby(ruby)?]),
            Self::List(inner) => variant(ruby, &path("List"), &[inner.to_ruby(ruby)?]),
            Self::Set(inner) => variant(ruby, &path("Set"), &[inner.to_ruby(ruby)?]),
            Self::Map(key, value) => variant(
                ruby,
                &path("Map"),
                &[key.to_ruby(ruby)?, value.to_ruby(ruby)?],
            ),
            Self::Option(inner) => variant(ruby, &path("Option"), &[inner.to_ruby(ruby)?]),
            Self::Union(members) => variant(ruby, &path("Union"), &[members.to_ruby(ruby)?]),
        }
    }
}

impl<T: ToRuby> ToRuby for Box<T> {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        (**self).to_ruby(ruby)
    }
}

impl FromRuby for SpecConfigType {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let (name, parts) = parts(ruby, value, TYPE)?;
        let at = |index: isize| parts.entry::<Value>(index);
        let inner = |index: isize| -> Result<Box<Self>, Error> {
            Ok(Box::new(Self::from_ruby(ruby, at(index)?)?))
        };
        Ok(match name.as_str() {
            "Base" => Self::Base(Base::from_ruby(ruby, at(0)?)?),
            "List" => Self::List(inner(0)?),
            "Set" => Self::Set(inner(0)?),
            "Map" => Self::Map(Base::from_ruby(ruby, at(0)?)?, inner(1)?),
            "Option" => Self::Option(inner(0)?),
            "Union" => Self::Union(Vec::<Self>::from_ruby(ruby, at(0)?)?),
            _ => return Err(wrong_type(ruby, value, TYPE)),
        })
    }
}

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
