// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Identifier`, which holds a `KdlIdentifier`, and the functions
//! on it (kdl 6.7.1 `src/identifier.rs`).
//!
//! Nothing changes a native identifier once it is made: each function that
//! the crate spells `&mut self` answers a changed copy, and Ruby's
//! `KdlIdentifier` replaces the native value it holds, so a frozen native
//! value is shareable between Ractors and a Ruby `dup` shares it safely
//! (`doc/contributors/design/gems/kdl.md`, "Identifiers").
//!
//! A parse answers the identifier, or `[input, diagnostics]` for the
//! `KdlError` kdl returns in `Err`, as `document.rs` does. It runs on a thread
//! with a large stack, since a parse that fails to find the end of an
//! identifier recurses over a comment after it
//! (`doc/contributors/design/gems/kdl.md`, "Identifiers").

use kdl::{KdlError, KdlIdentifier};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

use crate::document::failure;
use crate::{capture, digest, gvl, stack, Panic};

/// An identifier. kdl's is `Send` and `Sync`, so a frozen one is shareable.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Identifier",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Identifier(pub KdlIdentifier);

/// Fails to compile if kdl's identifier stops being `Send` and `Sync`,
/// which `frozen_shareable` relies on.
const fn assert_send_and_sync<T: Send + Sync>() {}
const _: () = assert_send_and_sync::<KdlIdentifier>();

/// Raises a caught panic as the gem's base `Error`.
fn raised<T>(ruby: &Ruby, outcome: Result<T, Panic>) -> Result<T, Error> {
    outcome.map_err(|panic| panic.into_error(ruby))
}

/// Runs a call into kdl, raising a caught panic as the gem's base `Error`.
fn guarded<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    raised(ruby, capture(call))
}

/// The identifier `From<String>` makes (`src/identifier.rs:150-159`).
fn from(ruby: &Ruby, text: String) -> Result<Identifier, Error> {
    guarded(ruby, || Identifier(KdlIdentifier::from(text)))
}

/// Parses `text` with `parser`, without the GVL, on a large stack.
fn parse_with(
    ruby: &Ruby,
    text: String,
    parser: fn(&str) -> Result<KdlIdentifier, KdlError>,
) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || stack::deep(|| parser(&text)))?
        .and_then(|outcome| outcome)
        .map_err(|panic| panic.into_error(ruby))?;
    Ok(match outcome {
        Ok(identifier) => ruby.obj_wrap(Identifier(identifier)).as_value(),
        Err(error) => failure(ruby, &error),
    })
}

fn parse_text(text: &str) -> Result<KdlIdentifier, KdlError> {
    KdlIdentifier::parse(text)
}

fn from_str_text(text: &str) -> Result<KdlIdentifier, KdlError> {
    text.parse()
}

/// `KdlIdentifier::parse` (`src/identifier.rs:97`).
fn parse(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_text)
}

/// `KdlIdentifier`'s `FromStr` (`src/identifier.rs:167-173`).
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, from_str_text)
}

/// `value` (`src/identifier.rs:34`).
fn value(ruby: &Ruby, identifier: &Identifier) -> Result<String, Error> {
    guarded(ruby, || identifier.0.value().to_owned())
}

/// `repr` (`src/identifier.rs:60`).
fn repr(ruby: &Ruby, identifier: &Identifier) -> Result<Option<String>, Error> {
    guarded(ruby, || identifier.0.repr().map(str::to_owned))
}

/// `span` (`src/identifier.rs:49`), as the offset and the length miette's
/// `SourceSpan` holds.
fn span(ruby: &Ruby, identifier: &Identifier) -> Result<(usize, usize), Error> {
    guarded(ruby, || {
        let span = identifier.0.span();
        (span.offset(), span.len())
    })
}

/// `len` (`src/identifier.rs:70`).
fn len(ruby: &Ruby, identifier: &Identifier) -> Result<usize, Error> {
    guarded(ruby, || identifier.0.len())
}

/// `is_empty` (`src/identifier.rs:75`).
fn is_empty(ruby: &Ruby, identifier: &Identifier) -> Result<bool, Error> {
    guarded(ruby, || identifier.0.is_empty())
}

/// `Display` (`src/identifier.rs:129-137`).
fn to_s(ruby: &Ruby, identifier: &Identifier) -> Result<String, Error> {
    guarded(ruby, || identifier.0.to_string())
}

/// `Debug` (`src/identifier.rs:9`).
fn debug(ruby: &Ruby, identifier: &Identifier) -> Result<String, Error> {
    guarded(ruby, || format!("{:?}", identifier.0))
}

/// `PartialEq` (`src/identifier.rs:17-22`), which leaves the span out.
fn eq(ruby: &Ruby, left: &Identifier, right: &Identifier) -> Result<bool, Error> {
    guarded(ruby, || left.0 == right.0)
}

/// `Hash` (`src/identifier.rs:24-30`), which leaves the span out.
fn hash(ruby: &Ruby, identifier: &Identifier) -> Result<i64, Error> {
    guarded(ruby, || digest(&identifier.0))
}

/// A copy of `identifier` that `change` has changed, as `&mut self` would
/// change it.
fn changed(
    ruby: &Ruby,
    identifier: &Identifier,
    change: impl FnOnce(&mut KdlIdentifier),
) -> Result<Identifier, Error> {
    guarded(ruby, || {
        let mut copy = identifier.0.clone();
        change(&mut copy);
        Identifier(copy)
    })
}

/// `set_value` (`src/identifier.rs:39`).
fn set_value(ruby: &Ruby, identifier: &Identifier, text: String) -> Result<Identifier, Error> {
    changed(ruby, identifier, |copy| copy.set_value(text))
}

/// `set_repr` (`src/identifier.rs:65`).
fn set_repr(ruby: &Ruby, identifier: &Identifier, text: String) -> Result<Identifier, Error> {
    changed(ruby, identifier, |copy| copy.set_repr(text))
}

/// `clear_format` (`src/identifier.rs:82`).
fn clear_format(ruby: &Ruby, identifier: &Identifier) -> Result<Identifier, Error> {
    changed(ruby, identifier, KdlIdentifier::clear_format)
}

/// `autoformat` (`src/identifier.rs:87`).
fn autoformat(ruby: &Ruby, identifier: &Identifier) -> Result<Identifier, Error> {
    changed(ruby, identifier, KdlIdentifier::autoformat)
}

/// The text miette's `RangeInclusive<usize>` conversion panics with
/// (miette 7.6.0 `src/protocol.rs:621-623`) for `0..=usize::MAX`.
const INCLUSIVE_RANGE_OVERFLOW: &str = "length of inclusive range should fit in a usize";

/// How `set_span` reads its two numbers.
const OFFSET_AND_LENGTH: usize = 0;
const EXCLUSIVE_RANGE: usize = 1;
const INCLUSIVE_RANGE: usize = 2;

/// `set_span` (`src/identifier.rs:55`), with the `impl Into<SourceSpan>`
/// argument as miette converts it: `(offset, length)`, `Range<usize>`, or
/// `RangeInclusive<usize>`, which `shape` names. An inclusive range over
/// every `usize` is refused with the text miette panics with.
fn set_span(
    ruby: &Ruby,
    identifier: &Identifier,
    first: usize,
    second: usize,
    shape: usize,
) -> Result<Identifier, Error> {
    if shape == INCLUSIVE_RANGE && first == 0 && second == usize::MAX {
        return Err(Error::new(
            ruby.exception_range_error(),
            INCLUSIVE_RANGE_OVERFLOW,
        ));
    }
    changed(ruby, identifier, |copy| match shape {
        OFFSET_AND_LENGTH => copy.set_span((first, second)),
        EXCLUSIVE_RANGE => copy.set_span(first..second),
        _ => copy.set_span(first..=second),
    })
}

/// Defines `Native::Identifier` and the functions on `Native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby never allocates an identifier: `from` and `parse` make one.
    native
        .define_class("Identifier", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (doc/contributors/design/gems/kdl.md, "Ractors").
    let _ = <Identifier as magnus::TypedData>::class(ruby);
    native.define_singleton_method("identifier_from", function!(from, 1))?;
    native.define_singleton_method("identifier_parse", function!(parse, 1))?;
    native.define_singleton_method("identifier_from_str", function!(from_str, 1))?;
    native.define_singleton_method("identifier_value", function!(value, 1))?;
    native.define_singleton_method("identifier_repr", function!(repr, 1))?;
    native.define_singleton_method("identifier_span", function!(span, 1))?;
    native.define_singleton_method("identifier_len", function!(len, 1))?;
    native.define_singleton_method("identifier_is_empty", function!(is_empty, 1))?;
    native.define_singleton_method("identifier_to_s", function!(to_s, 1))?;
    native.define_singleton_method("identifier_debug", function!(debug, 1))?;
    native.define_singleton_method("identifier_eq", function!(eq, 2))?;
    native.define_singleton_method("identifier_hash", function!(hash, 1))?;
    native.define_singleton_method("identifier_set_value", function!(set_value, 2))?;
    native.define_singleton_method("identifier_set_repr", function!(set_repr, 2))?;
    native.define_singleton_method("identifier_set_span", function!(set_span, 4))?;
    native.define_singleton_method("identifier_clear_format", function!(clear_format, 1))?;
    native.define_singleton_method("identifier_autoformat", function!(autoformat, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::panic::{self, AssertUnwindSafe};

    use kdl::KdlIdentifier;

    use super::INCLUSIVE_RANGE_OVERFLOW;
    use crate::panic_of;

    /// The crate's `parsing` test (`src/identifier.rs:179-213`) reads an
    /// identifier whose span the gem reports as offset and length.
    #[test]
    fn a_parsed_identifier_has_its_span() {
        let parsed: KdlIdentifier = "foo".parse().unwrap();
        assert_eq!((parsed.span().offset(), parsed.span().len()), (0, 3));
    }

    /// `set_span` takes a pair, a `Range<usize>`, or a `RangeInclusive<usize>`,
    /// as miette converts each.
    #[test]
    fn set_span_converts_pairs_and_ranges_as_miette_does() {
        let mut identifier = KdlIdentifier::from("a");
        let spans =
            |identifier: &KdlIdentifier| (identifier.span().offset(), identifier.span().len());
        identifier.set_span((3, 4));
        assert_eq!(spans(&identifier), (3, 4));
        identifier.set_span(2..5);
        assert_eq!(spans(&identifier), (2, 3));
        identifier.set_span(2..=5);
        assert_eq!(spans(&identifier), (2, 4));
        let (start, end) = (std::hint::black_box(5_usize), std::hint::black_box(2_usize));
        identifier.set_span(start..end);
        assert_eq!(spans(&identifier), (5, 0));
        identifier.set_span(start..=end);
        assert_eq!(spans(&identifier), (5, 0));
        identifier.set_span(7_usize);
        assert_eq!(spans(&identifier), (7, 0));
    }

    /// An inclusive range over every `usize` panics, which `set_span` refuses
    /// first with the panic's text.
    #[test]
    fn an_inclusive_range_over_every_usize_panics_with_the_text_refused() {
        let outcome = panic::catch_unwind(AssertUnwindSafe(|| {
            KdlIdentifier::from("a").set_span(0..=usize::MAX);
        }));
        let payload = outcome.unwrap_err();
        assert_eq!(panic_of(&payload).0, INCLUSIVE_RANGE_OVERFLOW);
    }
}
