// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::cli` (usage-lib 7.5.0 `src/docs/cli/mod.rs:1-40`,
//! `style.rs:1-47`): a program's help page, from its spec.

use std::collections::HashMap;

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};
use usage::docs::cli::{self, Style};

use crate::model::RCommand;
use crate::spec::RSpec;
use crate::stack::Nested;
use crate::{gvl, on, settle};

/// The `Style` a Ruby `Style` stands for: coloured or plain.
const fn style(coloured: bool) -> Style {
    if coloured {
        Style::COLOURED
    } else {
        Style::PLAIN
    }
}

/// `render_help` and `render_help_styled` (`src/docs/cli/mod.rs:9-20`),
/// which run nothing, so with the GVL held.
fn render_help_styled(
    ruby: &Ruby,
    spec: Value,
    cmd: Value,
    long: bool,
    coloured: bool,
) -> Result<String, Error> {
    let spec = <&RSpec>::try_convert(spec)?.0.get(ruby)?;
    let cmd = <&RCommand>::try_convert(cmd)?.0.get(ruby)?;
    let levels = spec.levels().max(cmd.levels());
    crate::over(ruby, levels, move || {
        cli::render_help_styled(&spec, &cmd, long, style(coloured))
    })
}

fn render_help(ruby: &Ruby, spec: Value, cmd: Value, long: bool) -> Result<String, Error> {
    let spec = <&RSpec>::try_convert(spec)?.0.get(ruby)?;
    let cmd = <&RCommand>::try_convert(cmd)?.0.get(ruby)?;
    let levels = spec.levels().max(cmd.levels());
    crate::over(ruby, levels, move || cli::render_help(&spec, &cmd, long))
}

/// `render_runtime_help` (`src/docs/cli/mod.rs:22-40`), which runs each
/// `choices run=` command on the page, so without the GVL
/// (`gems/usage_lib/docs/contributors/design.md`, "The GVL").
fn render_runtime_help(
    ruby: &Ruby,
    spec: Value,
    cmd: Value,
    long: bool,
    coloured: bool,
    env: Option<HashMap<String, String>>,
) -> Result<RArray, Error> {
    let spec = <&RSpec>::try_convert(spec)?.0.get(ruby)?;
    let cmd = <&RCommand>::try_convert(cmd)?.0.get(ruby)?;
    let levels = spec.levels().max(cmd.levels());
    let page = gvl::released(ruby, levels, move || {
        Ok(cli::render_runtime_help(
            &spec,
            &cmd,
            long,
            style(coloured),
            env.as_ref(),
        ))
    })?;
    settle(ruby, page, |ruby, page| Ok(ruby.str_new(&page).as_value()))
}

/// `Style::auto` (`src/docs/cli/style.rs:17-34`): whether colour is on,
/// for standard output and the process environment.
fn style_auto(ruby: &Ruby) -> Result<bool, Error> {
    on(ruby, || Style::auto() == Style::COLOURED)
}

/// `Style`'s derived `Debug`.
fn style_debug(ruby: &Ruby, coloured: bool) -> Result<String, Error> {
    on(ruby, move || format!("{:?}", style(coloured)))
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("render_help", function!(render_help, 3))?;
    native.define_singleton_method("render_help_styled", function!(render_help_styled, 4))?;
    native.define_singleton_method("render_runtime_help", function!(render_runtime_help, 5))?;
    native.define_singleton_method("style_auto", function!(style_auto, 0))?;
    native.define_singleton_method("style_debug", function!(style_debug, 1))?;
    Ok(())
}
