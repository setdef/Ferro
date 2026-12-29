// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! The three enums with data of usage's config model.
//!
//! They are `SpecConfigValue`, `Base`, and `SpecConfigType` (usage-lib 7.6.0
//! `src/spec/config.rs`, `src/spec/config_type.rs`), and Ruby's values are
//! built from their variants' parts.

use magnus::{prelude::*, Error, RArray, Ruby, TryConvert, Value};
use usage::spec::config::SpecConfigValue;
use usage::spec::config_type::{Base, SpecConfigType};

use crate::from_ruby::{gem_class_name, instance, wrong_type, FromRuby};
use crate::to_ruby::{at, ToRuby};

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
///
/// # Errors
///
/// `TypeError` for an object of any other class.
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
