// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `error_description` module does without calling Ruby.

use time::error;
use time::format_description::parse_owned;
use time::{Date, Month, Time};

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
#[must_use]
pub fn parse_failure(input: &str, description: &str) -> Option<error::Parse> {
    let parsed = parse_owned::<3>(description).ok()?;
    Date::parse(input, &parsed).err()
}

/// A value of the type named `name`, from a call of time's that fails, or
/// `None` for a name that is no time error type or a call that did not
/// fail.
#[must_use]
pub fn value(name: &str) -> Option<Box<dyn std::error::Error>> {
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
pub fn description_of(error: &dyn std::error::Error) -> String {
    error.description().to_owned()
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
