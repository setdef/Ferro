// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `error_debug` module does without calling Ruby.

use std::fmt::Debug;

use time::error;

use crate::failure::Arg;

use shape::InvalidFormatDescription as Ifd;

/// Copies of the shapes of time's error types, named and nested as time
/// names and nests them (`src/error/*.rs`), so their derived `Debug` is
/// time's. A `&'static str` field is a `String` here; both print alike.
#[allow(
    dead_code,
    reason = "each field is read only by the derived Debug, which is what the shape is for"
)]
mod shape {
    /// `error::ComponentRange` (`src/error/component_range.rs:10-17`).
    #[derive(Debug)]
    pub struct ComponentRange {
        pub name: String,
        pub is_conditional: bool,
    }

    /// `error::Format` (`src/error/format.rs:9-24`), but `StdIo`, whose
    /// `io::Error` has no Ruby value.
    #[derive(Debug)]
    pub enum Format {
        InsufficientTypeInformation,
        InvalidComponent(String),
        ComponentRange(Box<ComponentRange>),
    }

    /// `error::ParseFromDescription` (`src/error/parse_from_description.rs:7-19`).
    #[derive(Debug)]
    pub enum ParseFromDescription {
        InvalidLiteral,
        InvalidComponent(String),
        UnexpectedTrailingCharacters,
    }

    /// `error::TryFromParsed` (`src/error/try_from_parsed.rs:8-17`).
    #[derive(Debug)]
    pub enum TryFromParsed {
        InsufficientInformation,
        ComponentRange(ComponentRange),
    }

    /// `error::Parse` (`src/error/parse.rs:9-27`), but the deprecated
    /// variant, which can never exist.
    #[derive(Debug)]
    pub enum Parse {
        TryFromParsed(TryFromParsed),
        ParseFromDescription(ParseFromDescription),
    }

    /// `error::InvalidFormatDescription`
    /// (`src/error/invalid_format_description.rs:8-84`).
    #[derive(Debug)]
    pub enum InvalidFormatDescription {
        UnclosedOpeningBracket {
            index: usize,
        },
        InvalidComponentName {
            name: String,
            index: usize,
        },
        InvalidModifier {
            value: String,
            index: usize,
        },
        MissingComponentName {
            index: usize,
        },
        MissingRequiredModifier {
            name: String,
            index: usize,
        },
        Expected {
            what: String,
            index: usize,
        },
        NotSupported {
            what: String,
            context: String,
            index: usize,
        },
        DuplicateModifier {
            name: String,
            index: usize,
        },
        InvalidModifierCombination {
            modifier: String,
            context: String,
            index: usize,
        },
    }
}

/// The `ComponentRange` the arguments `[name, is_conditional]` name.
#[must_use]
pub fn range(args: &[Arg]) -> Option<shape::ComponentRange> {
    match args {
        [Arg::Str(name), Arg::Bool(is_conditional)] => Some(shape::ComponentRange {
            name: name.clone(),
            is_conditional: *is_conditional,
        }),
        _ => None,
    }
}

/// The one string argument of a tuple variant.
#[must_use]
pub fn one(args: &[Arg]) -> Option<String> {
    match args {
        [Arg::Str(text)] => Some(text.clone()),
        _ => None,
    }
}

/// `InvalidFormatDescription`'s variant `name` with `args`, its fields in
/// declaration order.
#[must_use]
pub fn invalid_format_description(name: &str, args: &[Arg]) -> Option<Ifd> {
    use Arg::{Index, Str};
    Some(match (name, args) {
        ("UnclosedOpeningBracket", [Index(index)]) => Ifd::UnclosedOpeningBracket { index: *index },
        ("InvalidComponentName", [Str(name), Index(index)]) => Ifd::InvalidComponentName {
            name: name.clone(),
            index: *index,
        },
        ("InvalidModifier", [Str(value), Index(index)]) => Ifd::InvalidModifier {
            value: value.clone(),
            index: *index,
        },
        ("MissingComponentName", [Index(index)]) => Ifd::MissingComponentName { index: *index },
        ("MissingRequiredModifier", [Str(name), Index(index)]) => Ifd::MissingRequiredModifier {
            name: name.clone(),
            index: *index,
        },
        ("Expected", [Str(what), Index(index)]) => Ifd::Expected {
            what: what.clone(),
            index: *index,
        },
        ("NotSupported", [Str(what), Str(context), Index(index)]) => Ifd::NotSupported {
            what: what.clone(),
            context: context.clone(),
            index: *index,
        },
        ("DuplicateModifier", [Str(name), Index(index)]) => Ifd::DuplicateModifier {
            name: name.clone(),
            index: *index,
        },
        ("InvalidModifierCombination", [Str(modifier), Str(context), Index(index)]) => {
            Ifd::InvalidModifierCombination {
                modifier: modifier.clone(),
                context: context.clone(),
                index: *index,
            }
        }
        _ => return None,
    })
}

/// `ParseFromDescription`'s variant `name` with `args`.
#[must_use]
pub fn parse_from_description(name: &str, args: &[Arg]) -> Option<shape::ParseFromDescription> {
    use shape::ParseFromDescription as P;
    Some(match (name, args) {
        ("InvalidLiteral", []) => P::InvalidLiteral,
        ("InvalidComponent", _) => P::InvalidComponent(one(args)?),
        ("UnexpectedTrailingCharacters", []) => P::UnexpectedTrailingCharacters,
        _ => return None,
    })
}

/// `TryFromParsed`'s variant `name` with `args`.
#[must_use]
pub fn try_from_parsed(name: &str, args: &[Arg]) -> Option<shape::TryFromParsed> {
    use shape::TryFromParsed as T;
    Some(match (name, args) {
        ("InsufficientInformation", []) => T::InsufficientInformation,
        ("ComponentRange", _) => T::ComponentRange(range(args)?),
        _ => return None,
    })
}

/// The time value behind a Ruby error.
///
/// The time value the Ruby class at `path` under `Ferro::Time`, made with
/// `args`, stands for, for its `Debug` text; `None` where no time value
/// stands behind it: the enums' own classes, which hold a variant this gem
/// predates or a panic, `Format::StdIo`, and arguments of no Rust type.
#[must_use]
pub fn debug_of(path: &str, args: &[Arg]) -> Option<Box<dyn Debug>> {
    use shape::Format as F;
    let rest = path.strip_prefix("Error::")?;
    let (head, tail) = rest.split_once("::").unwrap_or((rest, ""));
    let debug: Box<dyn Debug> = match (head, tail, args) {
        ("ConversionRange", "", []) => Box::new(error::ConversionRange),
        ("IndeterminateOffset", "", []) => Box::new(error::IndeterminateOffset),
        ("DifferentVariant", "", []) => Box::new(error::DifferentVariant),
        ("InvalidVariant", "", []) => Box::new(error::InvalidVariant),
        ("ComponentRange", "", _) => Box::new(range(args)?),
        ("Format", "InsufficientTypeInformation", []) => Box::new(F::InsufficientTypeInformation),
        ("Format", "InvalidComponent", _) => Box::new(F::InvalidComponent(one(args)?)),
        ("Format", "ComponentRange", _) => Box::new(F::ComponentRange(Box::new(range(args)?))),
        ("ParseFromDescription", variant, _) => Box::new(parse_from_description(variant, args)?),
        ("TryFromParsed", variant, _) => Box::new(try_from_parsed(variant, args)?),
        ("Parse", nested, _) => {
            let (kind, variant) = nested.split_once("::")?;
            match kind {
                "TryFromParsed" => {
                    Box::new(shape::Parse::TryFromParsed(try_from_parsed(variant, args)?))
                }
                "ParseFromDescription" => Box::new(shape::Parse::ParseFromDescription(
                    parse_from_description(variant, args)?,
                )),
                _ => return None,
            }
        }
        ("InvalidFormatDescription", variant, _) => {
            Box::new(invalid_format_description(variant, args)?)
        }
        _ => return None,
    };
    Some(debug)
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the failures time 0.3.55 returns for these inputs,
//   whose Debug texts these tests pin

#[cfg(test)]
mod tests {
    use std::collections::BTreeSet;

    use time::error;
    use time::format_description::well_known::Iso8601;
    use time::format_description::{parse_owned, parse_strftime_owned};
    use time::{Date, Month, Time};

    use super::debug_of;

    /// The `Debug` text of what `debug_of` answers.
    fn text_of(path: &str, args: &[Arg]) -> Option<String> {
        debug_of(path, args).map(|debug| format!("{debug:?}"))
    }
    use crate::failure::{Arg, Failure, Target};

    /// The text `debug_of` gives the Ruby class `failure` becomes.
    fn debug_of_target(failure: &Failure) -> Option<String> {
        match failure.target() {
            Target::Time(path, args) => text_of(path, &args),
            other => panic!("not a time error: {other:?}"),
        }
    }

    fn parse_error(input: &str, description: &str) -> error::Parse {
        Date::parse(input, &parse_owned::<3>(description).unwrap()).unwrap_err()
    }

    #[test]
    fn every_error_debugs_as_the_value_time_returned() {
        let range = Date::from_calendar_date(2019, Month::February, 29).unwrap_err();
        let parses = [
            parse_error("2019-02-30", "[year]-[month]-[day]"),
            parse_error("x", "[year]"),
            parse_error("2020", "[year]"),
            parse_error("2020x", "[year]"),
            parse_error("2020x01", "[year]-[month]"),
        ];
        let mut cases: Vec<(String, Failure)> = vec![
            (format!("{range:?}"), Failure::ComponentRange(range)),
            (
                format!("{:?}", error::ConversionRange),
                Failure::ConversionRange,
            ),
            (
                format!("{:?}", error::IndeterminateOffset),
                Failure::IndeterminateOffset,
            ),
            (
                format!("{:?}", error::InvalidVariant),
                Failure::InvalidVariant,
            ),
        ];
        let formats = [
            Time::MIDNIGHT
                .format(&parse_owned::<3>("[year]").unwrap())
                .unwrap_err(),
            Date::from_calendar_date(-1, Month::January, 1)
                .unwrap()
                .format(&Iso8601::DATE)
                .unwrap_err(),
            error::Format::from(range),
        ];
        for format in formats {
            cases.push((format!("{format:?}"), Failure::Format(format)));
        }
        for parse in parses {
            cases.push((format!("{parse:?}"), Failure::Parse(parse)));
            if let Ok(alone) = error::ParseFromDescription::try_from(parse) {
                cases.push((format!("{alone:?}"), Failure::ParseFromDescription(alone)));
            }
            if let Ok(alone) = error::TryFromParsed::try_from(parse) {
                cases.push((format!("{alone:?}"), Failure::TryFromParsed(alone)));
            }
        }
        let mut variants = BTreeSet::new();
        let descriptions = [
            "[foo",
            "[foo]",
            "[day bar]",
            "[]",
            "[ignore]",
            "[optional]",
            "[day padding:zero padding:zero]",
            "[month repr:numerical case_sensitive:false]",
        ];
        let invalid = descriptions
            .iter()
            .map(|description| parse_owned::<3>(description).unwrap_err())
            .chain([parse_strftime_owned("%Z").unwrap_err()]);
        for failure in invalid {
            let text = format!("{failure:?}");
            variants.insert(text.split([' ', '(']).next().unwrap().to_owned());
            cases.push((text, Failure::InvalidFormatDescription(failure)));
        }
        assert_eq!(variants.len(), 9, "every variant, {variants:?}");
        assert_eq!(cases.len(), 4 + 3 + 5 + 5 + 9);
        for (expected, failure) in cases {
            assert_eq!(debug_of_target(&failure), Some(expected));
        }
        assert_eq!(
            text_of("Error::DifferentVariant", &[]),
            Some(format!("{:?}", error::DifferentVariant))
        );
    }

    #[test]
    fn an_error_with_no_time_value_has_no_debug() {
        let text = || vec![Arg::Str("x".to_owned())];
        assert_eq!(text_of("Error", &text()), None);
        assert_eq!(text_of("Error::Format", &text()), None);
        assert_eq!(text_of("Error::Format::StdIo", &text()), None);
        assert_eq!(text_of("Error::Parse::TryFromParsed", &text()), None);
        assert_eq!(text_of("Error::ComponentRange", &text()), None);
        assert_eq!(text_of("Elsewhere::ComponentRange", &[]), None);
        let range = [Arg::Str("day".to_owned()), Arg::Bool(true)];
        assert_eq!(text_of("Error::ComponentRange::Nested", &range), None);
        assert!(debug_of("Error::ComponentRange", &range).is_some());
    }
}

// SPDX-SnippetEnd
