// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `miette::Error::new`, `msg`, and `From<UsageErr>` (usage-lib 7.6.0
//! `src/miette.rs:125-133`, `:172-176`): the texts of an error built in Ruby
//! around another.
//!
//! Rust's `Error` boxes the error it is given, and its `Debug` text
//! renders a `UsageErr`'s diagnostic, or the error's message, followed by
//! its chain of sources (`:145-164`). The native layer makes the Rust
//! value again and formats it: one of usage's errors from the fields Ruby
//! holds (`failure::rebuild`), and any other from the messages of the
//! exception and its causes, Ruby's counterpart of `source`.

use ferro_usage_lib_core::miette::{boxing, chain_held, chained, texts, Chained};
use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};
use usage::miette;

use crate::failure::fields_from;
use crate::std_error::{Answers, IntoArray};

/// `Native.miette_texts(path, fields)`: the texts of a `miette::Error`
/// boxing the usage error at `path`, or `nil`.
fn usage_texts(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields = fields_from(fields)?;
    let made = crate::capture(move || boxing(&path, &fields).map(|error| texts(&error)));
    Ok(match made {
        Ok(Some((message, debug))) => ruby
            .ary_new_from_values(&[
                ruby.str_new(&message).as_value(),
                ruby.str_new(&debug).as_value(),
            ])
            .as_value(),
        _ => ruby.qnil().as_value(),
    })
}

/// `Native.miette_chain_texts(messages)`: the texts of a `miette::Error`
/// boxing an exception with `messages`, its own and its causes' in order.
fn chain_texts(ruby: &Ruby, messages: Vec<String>) -> Result<(String, String), Error> {
    crate::on(ruby, move || {
        let error = chained(messages).unwrap_or(Chained {
            message: String::new(),
            source: None,
        });
        texts(&miette::Error::new(error))
    })
}

/// `Native.miette_std(path, fields)`: the answers of std's `Error` for a
/// `miette::Error` boxing the usage error at `path`, which is `source` of
/// the boxed error (`src/miette.rs:166-170`), or `nil` when the native
/// layer cannot rebuild it.
fn usage_std(ruby: &Ruby, path: String, fields: RArray) -> Result<Value, Error> {
    let fields = fields_from(fields)?;
    let made = crate::on(ruby, move || {
        boxing(&path, &fields).map(|error| Answers::of(&error, chain_held))
    })?;
    made.map_or_else(
        || Ok(ruby.qnil().as_value()),
        |answers| answers.into_value(ruby),
    )
}

/// `Native.miette_chain_std(messages)`: the answers of std's `Error` for a
/// `miette::Error` boxing an exception with `messages`, its own and its
/// causes' in order. `source` is the exception's `cause`, as `[:chained,
/// message]`.
fn chain_std(ruby: &Ruby, messages: Vec<String>) -> Result<Value, Error> {
    let answers = crate::on(ruby, move || {
        let error = chained(messages).unwrap_or(Chained {
            message: String::new(),
            source: None,
        });
        Answers::of(&miette::Error::new(error), chain_held)
    })?;
    answers.into_value(ruby)
}

pub fn init(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("miette_std", function!(usage_std, 2))?;
    native.define_singleton_method("miette_chain_std", function!(chain_std, 1))?;
    native.define_singleton_method("miette_texts", function!(usage_texts, 2))?;
    native.define_singleton_method("miette_chain_texts", function!(chain_texts, 1))?;
    Ok(())
}
