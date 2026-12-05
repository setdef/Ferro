// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! `miette::Error::new`, `msg`, and `From<UsageErr>` (usage-lib 7.5.0
//! `src/miette.rs:125-133`, `:172-176`): the texts of an error built in Ruby
//! around another (`gems/usage_lib/docs/contributors/design.md`,
//! "`Miette::Error`").
//!
//! Rust's `Error` boxes the error it is given, and its `Debug` text
//! renders a `UsageErr`'s diagnostic, or the error's message, followed by
//! its chain of sources (`:145-164`). The native layer makes the Rust
//! value again and formats it: one of usage's errors from the fields Ruby
//! holds (`failure::rebuild`), and any other from the messages of the
//! exception and its causes, Ruby's counterpart of `source`.

use std::fmt;

use magnus::{function, prelude::*, Error, RArray, RModule, Ruby, Value};
use usage::error::{EnumParseError, UsageErr};
use usage::miette::{self, MietteError};

use crate::failure::{fields_from, rebuild};
use crate::std_error::{held, Answers, Held};

/// `miette::Error`'s `Display` and `Debug` texts.
fn texts(error: &miette::Error) -> (String, String) {
    (error.to_string(), format!("{error:?}"))
}

/// The `miette::Error` that boxes the usage error rebuilt from `path` and
/// `fields`, or `None` when the native layer cannot rebuild it.
fn boxing(path: &str, fields: &[crate::failure::Field]) -> Option<miette::Error> {
    let error = rebuild(path, fields)?;
    let error = match error.downcast::<UsageErr>() {
        Ok(error) => return Some(miette::Error::from(*error)),
        Err(other) => other,
    };
    let error = match error.downcast::<MietteError>() {
        Ok(error) => return Some(miette::Error::new(*error)),
        Err(other) => other,
    };
    error
        .downcast::<EnumParseError>()
        .ok()
        .map(|error| miette::Error::new(*error))
}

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

/// An error that is none of usage's: an exception's message, and the
/// chain of its causes as Rust's `source`.
#[derive(Debug)]
struct Chained {
    message: String,
    source: Option<Box<Self>>,
}

impl fmt::Display for Chained {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.message)
    }
}

impl std::error::Error for Chained {
    fn source(&self) -> Option<&(dyn std::error::Error + 'static)> {
        self.source
            .as_deref()
            .map(|source| source as &(dyn std::error::Error + 'static))
    }
}

/// The error whose message is `messages`' first, caused by the rest.
fn chained(messages: Vec<String>) -> Option<Chained> {
    messages.into_iter().rev().fold(None, |source, message| {
        Some(Chained {
            message,
            source: source.map(Box::new),
        })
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

/// `held` for the errors this module makes: the chain of an exception's
/// causes is `Chained`, and the rest are usage's.
fn chain_held(error: &(dyn std::error::Error + 'static)) -> Held {
    error.downcast_ref::<Chained>().map_or_else(
        || held(error),
        |chained| Held::Chained(chained.message.clone()),
    )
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

#[cfg(test)]
mod tests {
    use super::{boxing, chained, texts};
    use crate::failure::classify;
    use usage::error::UsageErr;
    use usage::miette;

    // SPDX-SnippetBegin
    // SPDX-SnippetCopyrightText: 2025 Jeff Dickey
    // SPDX-License-Identifier: MIT
    // SPDX-SnippetComment: usage-lib 7.5.0's reports_include_error_source_chains,
    //   src/miette.rs:414-426

    #[test]
    fn a_chain_renders_as_rusts_sources() {
        let error = chained(vec!["outer failure".into(), "root cause".into()]).unwrap();
        let (message, debug) = texts(&miette::Error::new(error));
        assert_eq!(message, "outer failure");
        assert!(
            debug.contains("outer failure\n\nCaused by:\n  1: root cause"),
            "{debug}"
        );
    }

    // SPDX-SnippetEnd

    #[test]
    fn a_rebuilt_usage_error_renders_as_the_original() {
        let shell = || UsageErr::ShellError("exited with code 1".into());
        let failure = classify(&shell());
        let rebuilt = boxing(&failure.path, &failure.fields).unwrap();
        assert_eq!(texts(&rebuilt), texts(&miette::Error::from(shell())));
        assert_eq!(texts(&rebuilt).1, "  usage::shell\n\nexited with code 1");
    }
}
