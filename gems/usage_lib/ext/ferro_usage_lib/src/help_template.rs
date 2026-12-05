// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `usage::help_template` (usage-lib 7.5.0 `src/help_template.rs:26-300`): the
//! sections a spec's `help_template` may place, and how one is filled in
//! (`gems/usage_lib/docs/contributors/design.md`, "Help templates" and "Errors
//! that are only a message").
//!
//! `substitute` calls a Ruby callable for each section, on the calling
//! thread with the GVL held, so Ruby code runs there. magnus calls Ruby
//! under `rb_protect`, so an exception comes back as an `Err` rather than
//! unwinding through usage's frames. The first one is kept, every later
//! section answers `None` without running Ruby, and the caller raises it
//! once usage returns.

use std::cell::RefCell;

use magnus::{function, prelude::*, Error, RArray, RModule, RString, Ruby, Value};
use usage::help_template;

use crate::on;

/// A frozen Array of frozen Strings.
fn frozen_strings(ruby: &Ruby, items: &[&str]) -> RArray {
    let array = ruby.ary_from_iter(items.iter().map(|item| {
        let text = ruby.str_new(item);
        text.freeze();
        text
    }));
    array.freeze();
    array
}

/// `SECTIONS` (`src/help_template.rs:26-37`).
fn sections(ruby: &Ruby) -> RArray {
    frozen_strings(ruby, &help_template::SECTIONS)
}

/// `STYLES` (`src/help_template.rs:40-65`).
fn styles(ruby: &Ruby) -> RArray {
    frozen_strings(ruby, &help_template::STYLES)
}

/// `is_set` (`src/help_template.rs:176-178`).
fn is_set(ruby: &Ruby, template: String) -> Result<bool, Error> {
    on(ruby, move || help_template::is_set(&template))
}

/// `check` (`src/help_template.rs:186-209`): `nil`, or the message of its
/// `Err`, which Ruby raises as `RuntimeError`
/// (`gems/usage_lib/docs/contributors/design.md`, "Errors that are only a
/// message").
fn check(ruby: &Ruby, template: String) -> Result<Option<String>, Error> {
    on(ruby, move || help_template::check(&template).err())
}

/// `check_style` (`src/help_template.rs:291-305`), as `check`.
fn check_style(ruby: &Ruby, specification: String) -> Result<Option<String>, Error> {
    on(ruby, move || {
        help_template::check_style(&specification).err()
    })
}

/// A Ruby callable standing in for `substitute`'s `Fn(&str) ->
/// Option<String>`, and the first exception it raised.
struct Section<'r> {
    ruby: &'r Ruby,
    callable: Value,
    failure: RefCell<Option<Error>>,
}

impl Section<'_> {
    /// The callable's text for the section `name`: its String, or `None`
    /// for `nil`. After a failure it answers `None` without calling Ruby
    /// again.
    fn text(&self, name: &str) -> Option<String> {
        if self.failure.borrow().is_some() {
            return None;
        }
        let answer = self
            .callable
            .funcall::<_, _, Option<RString>>("call", (self.ruby.str_new(name),))
            .and_then(|text| text.map(RString::to_string).transpose());
        answer.unwrap_or_else(|error| {
            self.failure.replace(Some(error));
            None
        })
    }
}

/// `substitute` (`src/help_template.rs:219-221`), asking `callable` for
/// each section's text.
fn substitute(ruby: &Ruby, template: String, callable: Value) -> Result<String, Error> {
    let section = Section {
        ruby,
        callable,
        failure: RefCell::new(None),
    };
    let asking = &section;
    let filled = on(ruby, move || {
        help_template::substitute(&template, |name| asking.text(name))
    })?;
    section.failure.into_inner().map_or(Ok(filled), Err)
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("help_template_sections", function!(sections, 0))?;
    native.define_singleton_method("help_template_styles", function!(styles, 0))?;
    native.define_singleton_method("help_template_is_set", function!(is_set, 1))?;
    native.define_singleton_method("help_template_check", function!(check, 1))?;
    native.define_singleton_method("help_template_check_style", function!(check_style, 1))?;
    native.define_singleton_method("help_template_substitute", function!(substitute, 2))?;
    Ok(())
}
