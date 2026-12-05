// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! The argument of every `set_span`, an `impl Into<SourceSpan>`, as Ruby
//! passes it (`docs/contributors/design/gems/kdl.md`, "Conversions").
//!
//! miette's `SourceSpan` has no class in Ruby, since kdl does not re-export
//! it, so Ruby passes two numbers and which of miette's three conversions
//! makes the span from them (miette 7.6.0 `src/protocol.rs:585-640`): a
//! pair of an offset and a length, a `Range<usize>`, or a
//! `RangeInclusive<usize>`. The gem names no miette type, so `set_span!`
//! hands the crate's `set_span` the Rust value miette converts.

use magnus::{Error, Ruby};
use miette::SourceSpan;

/// The text miette's `RangeInclusive<usize>` conversion panics with
/// (miette 7.6.0 `src/protocol.rs:621-623`) for `0..=usize::MAX`.
pub const INCLUSIVE_RANGE_OVERFLOW: &str = "length of inclusive range should fit in a usize";

/// How Ruby passes the two numbers of a span.
const OFFSET_AND_LENGTH: usize = 0;
const EXCLUSIVE_RANGE: usize = 1;

/// A span, as one of the three values miette converts into a `SourceSpan`.
#[derive(Clone, Copy)]
pub enum Span {
    /// `(offset, length)`.
    Pair(usize, usize),
    /// `start..end`.
    Exclusive(usize, usize),
    /// `start..=end`.
    Inclusive(usize, usize),
}

impl Span {
    /// The span Ruby's two numbers and `shape` stand for. An inclusive range
    /// over every `usize` is refused with `RangeError` and the text miette
    /// panics with.
    pub fn of(ruby: &Ruby, first: usize, second: usize, shape: usize) -> Result<Self, Error> {
        Ok(match shape {
            OFFSET_AND_LENGTH => Self::Pair(first, second),
            EXCLUSIVE_RANGE => Self::Exclusive(first, second),
            _ if first == 0 && second == usize::MAX => {
                return Err(Error::new(
                    ruby.exception_range_error(),
                    INCLUSIVE_RANGE_OVERFLOW,
                ))
            }
            _ => Self::Inclusive(first, second),
        })
    }

    /// The `SourceSpan` miette makes from this span (miette 7.6.0
    /// `src/protocol.rs:585-640`). An inclusive range over every `usize`
    /// never gets here, since `of` refuses it.
    pub fn source_span(self) -> SourceSpan {
        match self {
            Self::Pair(offset, length) => SourceSpan::from((offset, length)),
            Self::Exclusive(start, end) => SourceSpan::from(start..end),
            Self::Inclusive(start, end) => SourceSpan::from(start..=end),
        }
    }
}

/// Calls `$target.set_span` with the Rust value `$span` stands for, so the
/// crate's own conversion through miette makes the `SourceSpan`.
macro_rules! set_span {
    ($target:expr, $span:expr) => {
        match $span {
            $crate::span::Span::Pair(offset, length) => $target.set_span((offset, length)),
            $crate::span::Span::Exclusive(start, end) => $target.set_span(start..end),
            $crate::span::Span::Inclusive(start, end) => $target.set_span(start..=end),
        }
    };
}
pub(crate) use set_span;

#[cfg(test)]
mod tests {
    use std::panic::{self, AssertUnwindSafe};

    use kdl::KdlIdentifier;

    use super::{Span, INCLUSIVE_RANGE_OVERFLOW};
    use crate::panic_of;

    fn spans(identifier: &KdlIdentifier) -> (usize, usize) {
        (identifier.span().offset(), identifier.span().len())
    }

    /// `set_span` takes a pair, a `Range<usize>`, or a `RangeInclusive<usize>`,
    /// as miette converts each.
    #[test]
    fn set_span_converts_pairs_and_ranges_as_miette_does() {
        let mut identifier = KdlIdentifier::from("a");
        set_span!(identifier, Span::Pair(3, 4));
        assert_eq!(spans(&identifier), (3, 4));
        set_span!(identifier, Span::Exclusive(2, 5));
        assert_eq!(spans(&identifier), (2, 3));
        set_span!(identifier, Span::Inclusive(2, 5));
        assert_eq!(spans(&identifier), (2, 4));
        set_span!(identifier, Span::Exclusive(5, 2));
        assert_eq!(spans(&identifier), (5, 0));
        set_span!(identifier, Span::Inclusive(5, 2));
        assert_eq!(spans(&identifier), (5, 0));
        identifier.set_span(7_usize);
        assert_eq!(spans(&identifier), (7, 0));
    }

    /// An inclusive range over every `usize` panics, which `Span::of`
    /// refuses first with the panic's text.
    #[test]
    fn an_inclusive_range_over_every_usize_panics_with_the_text_refused() {
        let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            KdlIdentifier::from("a").set_span(0..=usize::MAX);
        }));
        let payload = outcome.unwrap_err();
        assert_eq!(panic_of(&payload).0, INCLUSIVE_RANGE_OVERFLOW);
    }
}
