// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What Ruby's exception classes ask of notify-rust's errors.

use ferro_notify_rust_dylib::error::raise;
use ferro_notify_rust_dylib::ferro_notify_rust_core::capture;
use ferro_notify_rust_dylib::ferro_notify_rust_core::failure::{rebuilt, std_answers};
use ferro_notify_rust_dylib::{notify_rust, settle};
use magnus::{prelude::*, Error, RArray, Ruby, Symbol};

/// The call whose scope `#native_release` ends, as the `IOError` of a
/// later call names it: `Builder#show`, `Builder#show_debug`, or
/// `NotificationHandle.new`, which Ruby gives as `:show`, `:show_debug`,
/// or `:new`.
pub fn scope_of(ruby: &Ruby, by: Symbol) -> Result<&'static str, Error> {
    Ok(match by.name()?.as_ref() {
        "show" => "Builder#show",
        "show_debug" => "Builder#show_debug",
        "new" => "NotificationHandle.new",
        other => {
            return Err(Error::new(
                ruby.exception_arg_error(),
                format!("no handle scope ends at {other}"),
            ))
        }
    })
}

/// `Native.error_std`: what std's `Error` answers for notify-rust's `Error`:
/// `description`, then `source` and `cause`, which are `nil` where
/// notify-rust's impl keeps the trait's defaults, as its empty `impl
/// std::error::Error for Error {}` does (`src/error.rs:80`). The impl is
/// one for every kind, including the kinds that hold another crate's
/// value, which no Ruby value is, so the answer is read from an error of
/// the kind that holds a message. An answer that is an error raises
/// `Ferro::NotifyRust::Error`, since the gem has no Ruby value for one.
pub fn error_std(ruby: &Ruby) -> Result<RArray, Error> {
    let (description, source, cause) = settle(
        ruby,
        capture(|| std_answers(&notify_rust::error::Error::from(""))),
    )?;
    if let Some(held) = source.or(cause) {
        return Err(raise(
            ruby,
            &["Error"],
            &[format!(
                "notify-rust's Error answered an error the gem has no Ruby value for: {held}"
            )],
            None,
        ));
    }
    Ok(ruby.ary_new_from_values(&[
        ruby.str_new(&description).as_value(),
        ruby.qnil().as_value(),
        ruby.qnil().as_value(),
    ]))
}

/// `Native.error_debug`: notify-rust's `Debug` text (`src/error.rs:16`,
/// `:22`) for the error of variant `kind` holding `text`, which an
/// exception Ruby code made stands for, or `nil` for a variant that holds
/// another crate's value.
pub fn error_debug(kind: Symbol, text: Option<String>) -> Result<Option<String>, Error> {
    Ok(rebuilt(&kind.name()?, text).map(|error| format!("{error:?}")))
}
