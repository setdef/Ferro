// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `usage::docs::cli`'s `Style` as Ruby's (usage-lib 7.6.0
//! `src/docs/cli/style.rs`).

use magnus::{prelude::*, Error, Ruby, Value};
use usage::docs::cli::Style;

use crate::from_ruby::{instance, FromRuby};
use crate::to_ruby::{at, ToRuby};

/// The `Style` a Ruby `Style` stands for: coloured or plain.
#[must_use]
pub const fn style(coloured: bool) -> Style {
    if coloured {
        Style::COLOURED
    } else {
        Style::PLAIN
    }
}

impl FromRuby for Style {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        let coloured = instance(ruby, value, "Docs::Cli::Style")?.funcall("coloured", ())?;
        Ok(style(coloured))
    }
}

impl ToRuby for Style {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        at(
            ruby,
            if *self == Self::COLOURED {
                "Docs::Cli::Style::COLOURED"
            } else {
                "Docs::Cli::Style::PLAIN"
            },
        )
    }
}
