// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::sdk` (usage-lib 7.5.0 `src/sdk/mod.rs:15-44`,
//! `src/sdk/python/mod.rs:23`, `src/sdk/typescript/mod.rs:10`): client
//! libraries for a spec's program, in TypeScript and Python
//! (`gems/usage_lib/docs/contributors/design.md`, "Completions, SDKs, and Go").
//! They are text usage writes; nothing runs, so the GVL stays held.

use std::path::PathBuf;

use magnus::{function, prelude::*, Error, RArray, RModule, RString, Ruby, Value};
use usage::sdk::{self, SdkFile, SdkLanguage, SdkOptions, SdkOutput};

use crate::on;
use crate::read::spec_of;
use crate::stack::Nested;

/// `SdkOptions`' members, in Rust's order: the language's variant name,
/// the package name, and the source file.
type Options = (String, Option<String>, Option<String>);

/// The `SdkLanguage` variant named `name`.
fn language(ruby: &Ruby, name: &str) -> Result<SdkLanguage, Error> {
    match name {
        "TypeScript" => Ok(SdkLanguage::TypeScript),
        "Python" => Ok(SdkLanguage::Python),
        _ => Err(Error::new(
            ruby.exception_arg_error(),
            format!("SdkLanguage has no variant {name}"),
        )),
    }
}

/// The `SdkOptions` Ruby's members stand for.
fn options(ruby: &Ruby, (name, package_name, source_file): Options) -> Result<SdkOptions, Error> {
    Ok(SdkOptions {
        language: language(ruby, &name)?,
        package_name,
        source_file,
    })
}

/// An `SdkOutput`'s files, each as its path and content. usage names each
/// file with an ASCII literal (`src/sdk/python/mod.rs:31-45`,
/// `src/sdk/typescript/mod.rs:17-31`), so the path crosses as UTF-8 text on
/// every system, where magnus would give Windows' path its filesystem
/// encoding.
fn files(ruby: &Ruby, output: SdkOutput) -> RArray {
    ruby.ary_from_iter(output.files.into_iter().map(|file| {
        ruby.ary_new_from_values(&[
            ruby.str_new(&file.path.to_string_lossy()).as_value(),
            ruby.str_new(&file.content).as_value(),
        ])
    }))
}

/// Runs one of the generators, `generate`, `python::generate`, or
/// `typescript::generate`, on `spec` and `options`.
fn generating(
    ruby: &Ruby,
    spec: Value,
    members: Options,
    generate: fn(&usage::Spec, &SdkOptions) -> SdkOutput,
) -> Result<RArray, Error> {
    let spec = spec_of(ruby, spec)?;
    let options = options(ruby, members)?;
    let output = crate::over(ruby, spec.levels(), move || generate(&spec, &options))?;
    Ok(files(ruby, output))
}

/// `sdk::generate` (`src/sdk/mod.rs:39-44`).
fn generate(ruby: &Ruby, spec: Value, members: Options) -> Result<RArray, Error> {
    generating(ruby, spec, members, sdk::generate)
}

/// `sdk::python::generate` (`src/sdk/python/mod.rs:23-49`).
fn python(ruby: &Ruby, spec: Value, members: Options) -> Result<RArray, Error> {
    generating(ruby, spec, members, sdk::python::generate)
}

/// `sdk::typescript::generate` (`src/sdk/typescript/mod.rs:10-35`).
fn typescript(ruby: &Ruby, spec: Value, members: Options) -> Result<RArray, Error> {
    generating(ruby, spec, members, sdk::typescript::generate)
}

/// The derived `Debug` texts of `SdkLanguage`, `SdkOptions`, `SdkFile`,
/// and `SdkOutput` (`src/sdk/mod.rs:15-37`), from their members.
fn language_debug(ruby: &Ruby, name: RString) -> Result<String, Error> {
    let value = language(ruby, &name.to_string()?)?;
    on(ruby, move || format!("{value:?}"))
}

fn options_debug(ruby: &Ruby, members: Options) -> Result<String, Error> {
    let value = options(ruby, members)?;
    on(ruby, move || format!("{value:?}"))
}

const fn sdk_file(path: PathBuf, content: String) -> SdkFile {
    SdkFile { path, content }
}

fn file_debug(ruby: &Ruby, path: PathBuf, content: String) -> Result<String, Error> {
    on(ruby, move || format!("{:?}", sdk_file(path, content)))
}

fn output_debug(ruby: &Ruby, files: Vec<(PathBuf, String)>) -> Result<String, Error> {
    on(ruby, move || {
        let output = SdkOutput {
            files: files
                .into_iter()
                .map(|(path, content)| sdk_file(path, content))
                .collect(),
        };
        format!("{output:?}")
    })
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("sdk_generate", function!(generate, 2))?;
    native.define_singleton_method("sdk_python_generate", function!(python, 2))?;
    native.define_singleton_method("sdk_typescript_generate", function!(typescript, 2))?;
    native.define_singleton_method("sdk_language_debug", function!(language_debug, 1))?;
    native.define_singleton_method("sdk_options_debug", function!(options_debug, 1))?;
    native.define_singleton_method("sdk_file_debug", function!(file_debug, 2))?;
    native.define_singleton_method("sdk_output_debug", function!(output_debug, 1))?;
    Ok(())
}
