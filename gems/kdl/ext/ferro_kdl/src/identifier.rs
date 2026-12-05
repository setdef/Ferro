// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `Native::Identifier`, which holds a `KdlIdentifier`, and the functions
//! on it (kdl 6.7.1 `src/identifier.rs`).
//!
//! Nothing changes a native identifier once it is made: each function that
//! the crate spells `&mut self` answers a changed copy, and Ruby's
//! `KdlIdentifier` replaces the native value it holds, so a frozen native
//! value is shareable between Ractors and a Ruby `dup` shares it safely
//! (`gems/kdl/docs/contributors/design.md`, "Identifiers").
//!
//! A parse answers the identifier, or `[input, diagnostics]` for the
//! `KdlError` kdl returns in `Err`, as `document.rs` does. It runs on a thread
//! with a large stack, since a parse that fails to find the end of an
//! identifier recurses over a comment after it
//! (`gems/kdl/docs/contributors/design.md`, "Identifiers").

use kdl::{KdlError, KdlIdentifier};
use magnus::{function, prelude::*, Error, RModule, Ruby, Value};

use crate::document::failure;
use crate::span::{set_span, Span};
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

/// `KdlIdentifier::parse_v1` (`src/identifier.rs:109-114`).
#[cfg(feature = "v1")]
fn parse_v1_text(text: &str) -> Result<KdlIdentifier, KdlError> {
    KdlIdentifier::parse_v1(text)
}

/// `KdlIdentifier.parse_v1`, only in a build with `v1`.
#[cfg(feature = "v1")]
fn parse_v1(ruby: &Ruby, text: String) -> Result<Value, Error> {
    parse_with(ruby, text, parse_v1_text)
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

/// `set_span` (`src/identifier.rs:55`), with the `impl Into<SourceSpan>`
/// argument as miette converts it (`span.rs`).
fn set_span(
    ruby: &Ruby,
    identifier: &Identifier,
    first: usize,
    second: usize,
    shape: usize,
) -> Result<Identifier, Error> {
    let span = Span::of(ruby, first, second, shape)?;
    changed(ruby, identifier, |copy| set_span!(copy, span))
}

/// Defines `Native::Identifier` and the functions on `Native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    // Ruby never allocates an identifier: `from` and `parse` make one.
    native
        .define_class("Identifier", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <Identifier as magnus::TypedData>::class(ruby);
    native.define_singleton_method("identifier_from", function!(from, 1))?;
    native.define_singleton_method("identifier_parse", function!(parse, 1))?;
    native.define_singleton_method("identifier_from_str", function!(from_str, 1))?;
    #[cfg(feature = "v1")]
    native.define_singleton_method("identifier_parse_v1", function!(parse_v1, 1))?;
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
    use kdl::KdlIdentifier;

    /// `parse_v1` reads KDL version 1 (`src/identifier.rs:109-114`).
    #[cfg(feature = "v1")]
    #[test]
    fn parse_v1_reads_kdl_1() {
        let parsed = super::parse_v1_text("\"foo bar\"").unwrap();
        assert_eq!(parsed.value(), "foo bar");
    }

    /// Without `v1-fallback`, `KdlIdentifier::parse` and its `FromStr` read
    /// KDL 2 only (`src/identifier.rs:91-107`, `:167-173`), and KDL 2 has no
    /// `#` in an identifier.
    #[cfg(not(feature = "v1-fallback"))]
    #[test]
    fn kdl_1_is_no_identifier_without_the_v1_fallback() {
        assert!(super::parse_text("foo#bar").is_err());
        assert!(super::from_str_text("foo#bar").is_err());
    }

    /// With `v1-fallback`, `parse` tries KDL 2 and then KDL 1
    /// (`src/identifier.rs:97-107`), and `FromStr` calls it (`:167-173`); an
    /// identifier that is neither raises KDL 2's errors.
    #[cfg(feature = "v1-fallback")]
    #[test]
    fn parse_and_from_str_fall_back_to_kdl_1() {
        assert_eq!(
            super::parse_text("foo#bar"),
            super::parse_v1_text("foo#bar")
        );
        assert!(super::parse_text("foo#bar").is_ok());
        assert_eq!(
            super::from_str_text("foo#bar"),
            super::parse_text("foo#bar")
        );
        assert_eq!(super::parse_text("foo"), super::from_str_text("foo"));
        assert!(super::parse_text("1.").is_err());
        assert_eq!(super::parse_text("1."), super::from_str_text("1."));
        assert_ne!(super::parse_text("1."), super::parse_v1_text("1."));
    }

    /// The crate's `parsing` test (`src/identifier.rs:179-213`) reads an
    /// identifier whose span the gem reports as offset and length.
    #[test]
    fn a_parsed_identifier_has_its_span() {
        let parsed: KdlIdentifier = "foo".parse().unwrap();
        assert_eq!((parsed.span().offset(), parsed.span().len()), (0, 3));
    }
}
