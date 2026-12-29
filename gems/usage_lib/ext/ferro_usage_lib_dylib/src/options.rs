// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! What usage's generators take and answer, as Ruby `Data` values and frozen
//! constants (usage-lib 7.6.0 `src/complete/mod.rs`, `src/sdk/mod.rs`,
//! `src/go/mod.rs`, and `src/go/types.rs`).

use magnus::{prelude::*, Error, Ruby, Value};
use usage::complete::CompleteOptions;
use usage::go::{GoOptions, ValueType};
use usage::sdk::{SdkFile, SdkLanguage, SdkOptions, SdkOutput};

use crate::from_ruby::{instance, member, FromRuby};
use crate::to_ruby::{at, data, ToRuby};

/// A fieldless enum of usage's, whose Ruby values are its variants' names.
pub trait Constant: Sized {
    /// The variant named `name`.
    ///
    /// # Errors
    ///
    /// `ArgumentError` for a name that no variant has.
    fn named(ruby: &Ruby, name: &str) -> Result<Self, Error>;
}

/// The conversions of each fieldless enum, by its class path and its variants
/// in Rust's order.
macro_rules! constants {
    ($($enum:ident => $path:literal [$($variant:ident),+ $(,)?]),+ $(,)?) => {$(
        impl Constant for $enum {
            fn named(ruby: &Ruby, name: &str) -> Result<Self, Error> {
                match name {
                    $(stringify!($variant) => Ok(Self::$variant),)+
                    _ => Err(Error::new(
                        ruby.exception_arg_error(),
                        format!(concat!(stringify!($enum), " has no variant {}"), name),
                    )),
                }
            }
        }

        impl FromRuby for $enum {
            fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
                let name: String = instance(ruby, value, $path)?.funcall("name", ())?;
                Self::named(ruby, &name)
            }
        }

        impl ToRuby for $enum {
            fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
                let name = match self {
                    $(Self::$variant => stringify!($variant),)+
                };
                at(ruby, $path)?.funcall("const_get", (name, false))
            }
        }
    )+};
}

#[cfg(feature = "markdown")]
pub(crate) use constants;

constants! {
    SdkLanguage => "Sdk::SdkLanguage" [TypeScript, Python],
    ValueType => "Go::ValueType" [Int, Int64, Uint64, Float64, Bool, Duration],
}

impl FromRuby for CompleteOptions {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Complete::CompleteOptions")?;
        Ok(Self {
            usage_bin: member(ruby, value, "usage_bin")?,
            shell: member(ruby, value, "shell")?,
            bin: member(ruby, value, "bin")?,
            cache_key: member(ruby, value, "cache_key")?,
            spec: member(ruby, value, "spec")?,
            usage_cmd: member(ruby, value, "usage_cmd")?,
            source_file: member(ruby, value, "source_file")?,
        })
    }
}

impl ToRuby for CompleteOptions {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "Complete::CompleteOptions",
            &[
                self.usage_bin.to_ruby(ruby)?,
                self.shell.to_ruby(ruby)?,
                self.bin.to_ruby(ruby)?,
                self.cache_key.to_ruby(ruby)?,
                self.spec.to_ruby(ruby)?,
                self.usage_cmd.to_ruby(ruby)?,
                self.source_file.to_ruby(ruby)?,
            ],
        )
    }
}

impl FromRuby for SdkOptions {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Sdk::SdkOptions")?;
        Ok(Self {
            language: member(ruby, value, "language")?,
            package_name: member(ruby, value, "package_name")?,
            source_file: member(ruby, value, "source_file")?,
        })
    }
}

impl ToRuby for SdkOptions {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "Sdk::SdkOptions",
            &[
                self.language.to_ruby(ruby)?,
                self.package_name.to_ruby(ruby)?,
                self.source_file.to_ruby(ruby)?,
            ],
        )
    }
}

impl FromRuby for SdkFile {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Sdk::SdkFile")?;
        Ok(Self {
            path: member(ruby, value, "path")?,
            content: member(ruby, value, "content")?,
        })
    }
}

impl ToRuby for SdkFile {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(
            ruby,
            "Sdk::SdkFile",
            &[self.path.to_ruby(ruby)?, self.content.to_ruby(ruby)?],
        )
    }
}

impl FromRuby for SdkOutput {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Sdk::SdkOutput")?;
        Ok(Self {
            files: member(ruby, value, "files")?,
        })
    }
}

impl ToRuby for SdkOutput {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(ruby, "Sdk::SdkOutput", &[self.files.to_ruby(ruby)?])
    }
}

impl FromRuby for GoOptions {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let value = instance(ruby, value, "Go::GoOptions")?;
        Ok(Self {
            package: member(ruby, value, "package")?,
        })
    }
}

impl ToRuby for GoOptions {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        data(ruby, "Go::GoOptions", &[self.package.to_ruby(ruby)?])
    }
}
