// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `format` module does without calling Ruby.

use std::io;

use time::format_description::well_known::{Rfc2822, Rfc3339};
use time::format_description::{FormatDescriptionV3, OwnedFormatItem};
use time::formatting::Formattable;
use time::parsing::Parsed;
use time::{error, Date, OffsetDateTime, PlainDateTime, Time, Timestamp, UtcDateTime, UtcOffset};

use crate::iso8601::{self, Parts};
use crate::Failure;

/// A description, as `format` and `parse` take it.
pub enum Description {
    /// A version 3 format description.
    V3(FormatDescriptionV3<'static>),
    /// `Rfc2822`.
    Rfc2822,
    /// `Rfc3339`.
    Rfc3339,
    /// `Iso8601` with these settings.
    Iso8601(Parts),
    /// An `OwnedFormatItem`.
    Item(OwnedFormatItem),
    /// A slice of them, `[OwnedFormatItem]`.
    Items(Vec<OwnedFormatItem>),
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the compile-time assertions of time 0.3.55's RFC 2822
//   and RFC 3339 formatters (src/formatting/formattable.rs:702-708, :808-814)

/// time's assertion when a type cannot be formatted with RFC 2822.
pub const RFC2822_NEEDS: &str =
    "Rfc2822 requires date, time, and offset components, but not all can be provided by this type";

/// time's assertion when a type cannot be formatted with RFC 3339.
pub const RFC3339_NEEDS: &str =
    "Rfc3339 requires date, time, and offset components, but not all can be provided by this type";

// SPDX-SnippetEnd

/// What every formattable and parsable type answers.
pub trait Formatted: Sized + Copy {
    /// The date, time, and offset the value holds, for ISO 8601.
    fn parts(self) -> (Option<Date>, Option<Time>, Option<UtcOffset>);
    /// `format_into` with a version 3 description or format items.
    ///
    /// # Errors
    ///
    /// time's error from formatting `self`.
    fn with<D: Formattable + ?Sized, W: io::Write + ?Sized>(
        self,
        description: &D,
        out: &mut W,
    ) -> Result<usize, error::Format>;
    /// `format_into` with RFC 2822, or time's assertion for a type that
    /// cannot provide every component.
    ///
    /// # Errors
    ///
    /// time's error from formatting, or the failure time's assertion names
    /// for a type
    /// that lacks a component.
    fn rfc2822<W: io::Write + ?Sized>(self, out: &mut W) -> Result<usize, Failure>;
    /// `format_into` with RFC 3339, likewise.
    ///
    /// # Errors
    ///
    /// time's error from formatting, or the failure time's assertion names
    /// for a type
    /// that lacks a component.
    fn rfc3339<W: io::Write + ?Sized>(self, out: &mut W) -> Result<usize, Failure>;
    /// `parse` with each description.
    ///
    /// # Errors
    ///
    /// time's error from parsing `input`.
    fn parse(input: &str, description: &Description) -> Result<Self, error::Parse>;
    /// `parse_with_defaults` with each description.
    ///
    /// # Errors
    ///
    /// time's error from parsing `input`.
    fn parse_with_defaults(
        input: &[u8],
        description: &Description,
        defaults: Parsed,
    ) -> Result<Self, error::Parse>;
}

macro_rules! formatted {
    ($inner:ty, |$value:ident| $parts:expr, rfc: $rfc:tt) => {
        impl Formatted for $inner {
            fn parts(self) -> (Option<Date>, Option<Time>, Option<UtcOffset>) {
                let $value = self;
                $parts
            }

            fn with<D: Formattable + ?Sized, W: io::Write + ?Sized>(self, description: &D, out: &mut W) -> Result<usize, error::Format> {
                self.format_into(out, description)
            }

            formatted!(@rfc $rfc);

            fn parse(input: &str, description: &Description) -> Result<Self, error::Parse> {
                match description {
                    Description::V3(description) => Self::parse(input, description),
                    Description::Rfc2822 => Self::parse(input, &Rfc2822),
                    Description::Rfc3339 => Self::parse(input, &Rfc3339),
                    Description::Iso8601(_) => Self::parse(input, &iso8601::PARSER),
                    Description::Item(item) => Self::parse(input, item),
                    Description::Items(items) => Self::parse(input, items.as_slice()),
                }
            }

            fn parse_with_defaults(input: &[u8], description: &Description, defaults: Parsed) -> Result<Self, error::Parse> {
                match description {
                    Description::V3(description) => Self::parse_with_defaults(input, description, defaults),
                    Description::Rfc2822 => Self::parse_with_defaults(input, &Rfc2822, defaults),
                    Description::Rfc3339 => Self::parse_with_defaults(input, &Rfc3339, defaults),
                    Description::Iso8601(_) => Self::parse_with_defaults(input, &iso8601::PARSER, defaults),
                    Description::Item(item) => Self::parse_with_defaults(input, item, defaults),
                    Description::Items(items) => Self::parse_with_defaults(input, items.as_slice(), defaults),
                }
            }
        }
    };
    (@rfc full) => {
        fn rfc2822<W: io::Write + ?Sized>(self, out: &mut W) -> Result<usize, Failure> {
            Ok(self.format_into(out, &Rfc2822)?)
        }

        fn rfc3339<W: io::Write + ?Sized>(self, out: &mut W) -> Result<usize, Failure> {
            Ok(self.format_into(out, &Rfc3339)?)
        }
    };
    (@rfc partial) => {
        fn rfc2822<W: io::Write + ?Sized>(self, _: &mut W) -> Result<usize, Failure> {
            Err(Failure::Type(RFC2822_NEEDS.to_owned()))
        }

        fn rfc3339<W: io::Write + ?Sized>(self, _: &mut W) -> Result<usize, Failure> {
            Err(Failure::Type(RFC3339_NEEDS.to_owned()))
        }
    };
}

formatted!(Date, |v| (Some(v), None, None), rfc: partial);
formatted!(Time, |v| (None, Some(v), None), rfc: partial);
formatted!(UtcOffset, |v| (None, None, Some(v)), rfc: partial);
formatted!(PlainDateTime, |v| (Some(v.date()), Some(v.time()), None), rfc: partial);
formatted!(UtcDateTime, |v| (Some(v.date()), Some(v.time()), Some(UtcOffset::UTC)), rfc: full);
formatted!(Timestamp, |v| (Some(v.date()), Some(v.time()), Some(UtcOffset::UTC)), rfc: full);
formatted!(OffsetDateTime, |v| (Some(v.date()), Some(v.time()), Some(v.offset())), rfc: full);

/// What time wrote, call by call.
///
/// What time wrote to its writer, and where each of its `write` calls
/// ended, which the tests compare with what the gem hands Ruby for each
/// `write` call (`memory::written_pieces`). time writes each part of a format
/// with `write_all`, and `Write::write_all` makes one `write` call for what
/// it is given, so a piece is what one `write_all` wrote. A `write_all` of no
/// bytes never calls `write`, for any writer.
#[cfg(test)]
#[derive(Debug, Default)]
pub struct Pieces {
    /// Every byte written, in order.
    pub bytes: Vec<u8>,
    /// For each `write` call, the length of `bytes` after it.
    pub ends: Vec<usize>,
}

#[cfg(test)]
impl io::Write for Pieces {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> {
        self.bytes.extend_from_slice(buf);
        self.ends.push(self.bytes.len());
        Ok(buf.len())
    }

    fn flush(&mut self) -> io::Result<()> {
        Ok(())
    }
}

/// Formats `value` into `out` with `description`, keeping in `out` what
/// time wrote before a failure, as its writer would.
///
/// # Errors
///
/// The failure time's formatting or its assertion gives.
pub fn write<T: Formatted, W: io::Write + ?Sized>(
    value: T,
    description: &Description,
    out: &mut W,
) -> Result<usize, Failure> {
    match description {
        Description::V3(description) => Ok(value.with(description, out)?),
        Description::Item(item) => Ok(value.with(item, out)?),
        Description::Items(items) => Ok(value.with(items.as_slice(), out)?),
        Description::Rfc2822 => value.rfc2822(out),
        Description::Rfc3339 => value.rfc3339(out),
        Description::Iso8601(parts) => {
            let (date, time, offset) = value.parts();
            iso8601::format(*parts, date, time, offset, out)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{write, Description, Pieces, RFC2822_NEEDS, RFC3339_NEEDS};
    use crate::Failure;
    use time::format_description::{self, well_known::Rfc3339};
    use time::{Date, Month, OffsetDateTime};

    #[test]
    fn a_failed_format_keeps_what_time_wrote() {
        let description = format_description::parse_owned::<3>("[year]-[month]-[hour]").unwrap();
        let date = Date::from_calendar_date(2020, Month::March, 4).unwrap();
        let mut out = Vec::new();
        let failure = write(date, &Description::V3(description.clone()), &mut out).unwrap_err();
        assert!(matches!(
            failure,
            Failure::Format(time::error::Format::InsufficientTypeInformation { .. })
        ));
        let mut theirs = Vec::new();
        let result = date.format_into(&mut theirs, &description);
        assert!(result.is_err());
        assert_eq!(out, theirs);
        assert_eq!(String::from_utf8(out).unwrap(), "2020-03-");
    }

    /// What a `write_all` is given reaches the writer as one `write` call,
    /// and time makes one `write_all` for each part of what it formats, so
    /// a sink Ruby calls once for each piece sees the calls time made
    /// (src/formatting/mod.rs:62-92).
    #[test]
    fn the_pieces_are_the_write_calls_of_time() {
        use std::io::Write;
        let description = format_description::parse_owned::<3>("[year]-[month]").unwrap();
        let date = Date::from_calendar_date(2020, Month::March, 4).unwrap();
        let mut out = Pieces::default();
        write(date, &Description::V3(description), &mut out).unwrap();
        assert_eq!(out.bytes, b"2020-03");
        assert_eq!(out.ends.last(), Some(&out.bytes.len()));
        assert!(out.ends.windows(2).all(|pair| pair[0] < pair[1]));
        let mut start = 0;
        let pieces: Vec<&[u8]> = out
            .ends
            .iter()
            .map(|&end| {
                let piece = &out.bytes[start..end];
                start = end;
                piece
            })
            .collect();
        assert!(pieces.len() > 2);
        assert!(pieces.contains(&b"-".as_slice()));

        let mut empty = Pieces::default();
        empty.write_all(b"").unwrap();
        assert_eq!(empty.ends, Vec::<usize>::new());
    }

    #[test]
    #[allow(deprecated)]
    fn a_literal_that_is_not_utf8_formats_as_time_formats_it() {
        use time::format_description::OwnedFormatItem;
        let item = OwnedFormatItem::Literal(Box::new(*b"a\xFFb"));
        let mut out = Vec::new();
        write(Date::MIN, &Description::Item(item.clone()), &mut out).unwrap();
        assert_eq!(
            String::from_utf8_lossy(&out),
            Date::MIN.format(&item).unwrap()
        );
        assert_eq!(Date::MIN.format(&item).unwrap(), "a\u{FFFD}b");
    }

    #[test]
    fn the_rfc_assertions_read_as_times() {
        // The texts are time's const assertions, joined as Rust joins a
        // string literal continued with a backslash.
        assert!(RFC2822_NEEDS.starts_with("Rfc2822 requires date, time, and offset components"));
        assert!(RFC3339_NEEDS.ends_with("but not all can be provided by this type"));
        let date = Date::from_calendar_date(2020, Month::March, 4).unwrap();
        assert!(matches!(
            write(date, &Description::Rfc3339, &mut Vec::new()),
            Err(Failure::Type(message)) if message == RFC3339_NEEDS
        ));
        let mut out = Vec::new();
        write(OffsetDateTime::UNIX_EPOCH, &Description::Rfc3339, &mut out).unwrap();
        assert_eq!(
            out,
            OffsetDateTime::UNIX_EPOCH
                .format(&Rfc3339)
                .unwrap()
                .into_bytes()
        );
    }
}
