// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::go` (usage-lib 7.5.0 `src/go/mod.rs:49-100`, `:1786-1796`,
//! `src/go/types.rs:9-45`): a spec's parse tables as Go source
//! (`gems/usage_lib/docs/contributors/design.md`, "Completions, SDKs, and Go"
//! and "Errors that are only a message"). It is text usage writes; nothing
//! runs, so the GVL stays held.

use std::collections::BTreeMap;
use std::str::FromStr;

use magnus::{function, prelude::*, Error, RModule, RString, Ruby, Value};
use usage::go::{self, GoOptions, ValueType};

use crate::on;
use crate::read::spec_of;
use crate::stack::Nested;

/// The `ValueType` variant named `name`.
fn value_type(ruby: &Ruby, name: &str) -> Result<ValueType, Error> {
    Ok(match name {
        "Int" => ValueType::Int,
        "Int64" => ValueType::Int64,
        "Uint64" => ValueType::Uint64,
        "Float64" => ValueType::Float64,
        "Bool" => ValueType::Bool,
        "Duration" => ValueType::Duration,
        _ => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("ValueType has no variant {name}"),
            ))
        }
    })
}

/// The `GoOptions` of its one member, `package`.
const fn options(package: Option<String>) -> GoOptions {
    GoOptions { package }
}

/// `go::generate` (`src/go/mod.rs:61-69`).
fn generate(ruby: &Ruby, spec: Value, package: Option<String>) -> Result<String, Error> {
    let spec = spec_of(ruby, spec)?;
    crate::over(ruby, spec.levels(), move || {
        go::generate(&spec, &options(package))
    })
}

/// `go::generate_with_types` (`src/go/mod.rs:75-100`): the source, or the
/// message of its `Err`, which Ruby raises as `RuntimeError`
/// (`gems/usage_lib/docs/contributors/design.md`, "Errors that are only a
/// message").
fn generate_with_types(
    ruby: &Ruby,
    spec: Value,
    package: Option<String>,
    field_types: Vec<(String, String)>,
) -> Result<(Option<String>, Option<String>), Error> {
    let spec = spec_of(ruby, spec)?;
    let field_types = field_types
        .into_iter()
        .map(|(key, name)| Ok((key, value_type(ruby, &name)?)))
        .collect::<Result<BTreeMap<_, _>, Error>>()?;
    crate::over(ruby, spec.levels(), move || {
        match go::generate_with_types(&spec, &options(package), &field_types) {
            Ok(source) => (Some(source), None),
            Err(message) => (None, Some(message)),
        }
    })
}

/// `go::is_valid_package` (`src/go/mod.rs:1786-1796`).
fn is_valid_package(ruby: &Ruby, name: String) -> Result<bool, Error> {
    on(ruby, move || go::is_valid_package(&name))
}

/// `GoOptions`' derived `Default`, its one member.
fn options_default(ruby: &Ruby) -> Result<Option<String>, Error> {
    on(ruby, || GoOptions::default().package)
}

/// `GoOptions`' derived `Debug` (`src/go/mod.rs:49-59`).
fn options_debug(ruby: &Ruby, package: Option<String>) -> Result<String, Error> {
    on(ruby, move || format!("{:?}", options(package)))
}

/// `ValueType`'s `FromStr` (`src/go/types.rs:26-44`): the variant's name,
/// or the message of its `Err`.
fn value_type_from_str(
    ruby: &Ruby,
    text: String,
) -> Result<(Option<String>, Option<String>), Error> {
    on(ruby, move || match ValueType::from_str(&text) {
        Ok(value) => (Some(format!("{value:?}")), None),
        Err(message) => (None, Some(message)),
    })
}

/// `ValueType`'s derived `Debug` (`src/go/types.rs:9-24`).
fn value_type_debug(ruby: &Ruby, name: RString) -> Result<String, Error> {
    let value = value_type(ruby, &name.to_string()?)?;
    on(ruby, move || format!("{value:?}"))
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("go_generate", function!(generate, 2))?;
    native.define_singleton_method("go_generate_with_types", function!(generate_with_types, 3))?;
    native.define_singleton_method("go_is_valid_package", function!(is_valid_package, 1))?;
    native.define_singleton_method("go_options_default", function!(options_default, 0))?;
    native.define_singleton_method("go_options_debug", function!(options_debug, 1))?;
    native.define_singleton_method("go_value_type_from_str", function!(value_type_from_str, 1))?;
    native.define_singleton_method("go_value_type_debug", function!(value_type_debug, 1))?;
    Ok(())
}
