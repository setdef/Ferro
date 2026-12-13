// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! std's `Error::description` for time's error types
//! (`docs/contributors/design/translation.md`, the row for std's `Error`).
//!
//! time implements `core::error::Error` for eleven types
//! (`src/error/*.rs`), and none of the impls writes `description`, so each
//! answers std's default text. Ruby asks for it by the Rust type its error
//! class stands for, and this asks a value of that type time itself made,
//! since most of the types' fields are `pub(crate)` or `#[non_exhaustive]`
//! and no other crate can build one, as `error_debug.rs` notes. A value
//! that time returns for a call that fails is the crate's own.

use magnus::{function, prelude::*, Error, RModule, RString, Ruby};
use time::error;
use time::format_description::parse_owned;
use time::{Date, Month, Time};

use crate::failure::Failure;
use crate::guarded;
use crate::memory;

/// The names of the eleven types, as the Ruby side sends them: the class
/// path's first part after `Error`, or `Error` itself.
#[cfg(test)]
const TYPES: [&str; 11] = [
    "Error",
    "ComponentRange",
    "ConversionRange",
    "DifferentVariant",
    "Format",
    "IndeterminateOffset",
    "InvalidFormatDescription",
    "InvalidVariant",
    "Parse",
    "ParseFromDescription",
    "TryFromParsed",
];

/// A `Parse` that time returns for text its description cannot read.
fn parse_failure(input: &str, description: &str) -> Option<error::Parse> {
    let parsed = parse_owned::<3>(description).ok()?;
    Date::parse(input, &parsed).err()
}

/// A value of the type named `name`, from a call of time's that fails, or
/// `None` for a name that is no time error type or a call that did not
/// fail.
fn value(name: &str) -> Option<Box<dyn std::error::Error>> {
    Some(match name {
        "ConversionRange" => Box::new(error::ConversionRange),
        "IndeterminateOffset" => Box::new(error::IndeterminateOffset),
        "InvalidVariant" => Box::new(error::InvalidVariant),
        "DifferentVariant" => Box::new(error::DifferentVariant),
        "ComponentRange" => Box::new(Date::from_calendar_date(2019, Month::February, 29).err()?),
        "Error" => Box::new(time::Error::from(error::ConversionRange)),
        "Format" => {
            let parsed = parse_owned::<3>("[year]").ok()?;
            Box::new(Time::MIDNIGHT.format(&parsed).err()?)
        }
        "InvalidFormatDescription" => Box::new(parse_owned::<3>("[foo").err()?),
        "Parse" => Box::new(parse_failure("x", "[year]")?),
        "ParseFromDescription" => {
            Box::new(error::ParseFromDescription::try_from(parse_failure("x", "[year]")?).ok()?)
        }
        "TryFromParsed" => Box::new(
            error::TryFromParsed::try_from(parse_failure("2019-02-30", "[year]-[month]-[day]")?)
                .ok()?,
        ),
        _ => return None,
    })
}

/// What `description` answers for `error`. It is deprecated, and bound all
/// the same, as the translation table's row for std's `Error` has it.
#[allow(deprecated)]
fn description_of(error: &dyn std::error::Error) -> String {
    error.description().to_owned()
}

/// `Native.error_description`: std's `Error::description` for the time
/// error type named `name`, from a value time made. An unknown name raises
/// `ArgumentError`.
fn error_description(ruby: &Ruby, name: RString) -> Result<RString, Error> {
    let name = memory::owned_text(ruby, name)?;
    let text = guarded(ruby, || {
        let value = value(&name)
            .ok_or_else(|| Failure::Argument(format!("{name} is no error type of time")))?;
        Ok(description_of(&*value))
    })?;
    memory::utf8_str(ruby, &text)
}

/// Defines the function on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("error_description", function!(error_description, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::{description_of, value, TYPES};

    /// std's default `description` text, at the Rust the gem builds with
    /// (`library/core/src/error.rs`). time's eleven impls leave it
    /// (`src/error/*.rs`), so each type answers it, and a time that
    /// writes its own for one fails this.
    #[test]
    fn every_error_type_answers_the_defaults_of_stds_error() {
        for name in TYPES {
            let error = value(name).unwrap_or_else(|| panic!("no value for {name}"));
            assert_eq!(
                description_of(&*error),
                "description() is deprecated; use Display",
                "{name}"
            );
        }
    }

    #[test]
    fn no_other_name_has_a_value() {
        assert!(value("Elsewhere").is_none());
        assert!(value("").is_none());
    }
}
