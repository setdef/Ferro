// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! Format descriptions, and `format`, `format_into`, and `parse` on every
//! type (time 0.3.55 `src/format_description`, `src/formatting`,
//! `src/parsing`; `gems/time/docs/contributors/design.md`,
//! "Formatting and parsing").
//!
//! A description crosses from Ruby as one of four things: a wrapped
//! `FormatDescriptionV3`, the Symbol `:rfc2822` or `:rfc3339`, an
//! `Iso8601` configuration's seven settings in an Array, or format items
//! (`items::Items`).

use crate::items::ItemsFromRuby;
use crate::Raise;

use magnus::{
    function, prelude::*, Error, Exception, RArray, RModule, RString, Ruby, Symbol, Value,
};
use time::format_description::{self, FormatDescriptionV3};

use crate::integer::Int;
use crate::iso8601::{Described, Parts};
use crate::items::Items;
use crate::memory;
use crate::parsed::Checked;
use crate::values::{NDate, NOffsetDateTime, NPlain, NTime, NTimestamp, NUtc, NUtcOffset, Wrapped};
use crate::{debug_text, frozen, guarded, Failure};
pub use ferro_time_core::format::*;

/// `Ferro::Time::FormatDescription::FormatDescriptionV3`, holding time's
/// opaque version 3 description (`src/format_description/format_description_v3.rs:11-51`).
#[magnus::wrap(
    class = "Ferro::Time::FormatDescription::FormatDescriptionV3",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NFormat(pub FormatDescriptionV3<'static>);

/// What Ruby hands the native layer, as the Rust value it stands for.
pub trait FromRuby: Sized {
    /// The Rust value `value` holds.
    fn from_value(value: Value) -> Result<Self, Error>;
}

impl FromRuby for Description {
    /// The description `value` holds; the Ruby side has already refused
    /// anything else with `TypeError`.
    fn from_value(value: Value) -> Result<Self, Error> {
        if let Ok(v3) = <&NFormat>::try_convert(value) {
            return Ok(Self::V3(v3.0.clone()));
        }
        if let Ok(name) = Symbol::try_convert(value) {
            let ruby = Ruby::get_with(value);
            return match name.name()?.as_ref() {
                "rfc2822" => Ok(Self::Rfc2822),
                "rfc3339" => Ok(Self::Rfc3339),
                other => Err(Error::new(
                    ruby.exception_type_error(),
                    format!("no well-known format {other}"),
                )),
            };
        }
        match Items::from_value(&Ruby::get_with(value), value)? {
            Some(Items::One(item)) => return Ok(Self::Item(item)),
            Some(Items::Many(items)) => return Ok(Self::Items(items)),
            None => {}
        }
        let settings = <(u8, bool, bool, u8, u8, u8, u8)>::try_convert(value)?;
        Parts::new(settings)
            .map(Self::Iso8601)
            .map_err(|failure| failure.into_error(&Ruby::get_with(value)))
    }
}

/// `format` (`src/date.rs:1484-1489` and each type's): the bytes time
/// wrote, which Ruby holds as UTF-8 text and replaces the invalid bytes of
/// a deprecated `Literal` in, as time's `format` does
/// (`src/formatting/formattable.rs:291-313`).
fn format<W: Wrapped>(ruby: &Ruby, value: &W, description: Value) -> Result<RString, Error>
where
    W::Inner: Formatted,
{
    let description = Description::from_value(description)?;
    let value = value.inner();
    let (text, written) = memory::written_text(ruby, |out| {
        guarded(ruby, || Ok(write(value, &description, out)))
    })?;
    written?.map_err(|failure| failure.into_error(ruby))?;
    Ok(text)
}

/// What `format_into` hands Ruby: the bytes of each of time's `write` calls,
/// in order, and the count time returned or the failure it stopped with.
type Written = (RArray, Option<usize>, Option<Exception>);

/// `format_into` (`src/date.rs:1466-1482` and each type's): the bytes of each
/// `write` call time made, and the count time returned or the failure it
/// stopped with, unraised, so Ruby writes the pieces to its sink before it
/// raises (`gems/time/docs/contributors/design.md`, "Formatting and
/// parsing").
fn format_into<W: Wrapped>(ruby: &Ruby, value: &W, description: Value) -> Result<Written, Error>
where
    W::Inner: Formatted,
{
    let description = Description::from_value(description)?;
    let value = value.inner();
    let (pieces, result) = memory::written_pieces(ruby, |out| {
        guarded(ruby, || Ok(write(value, &description, out)))
    })?;
    let (count, exception) = match result? {
        Ok(count) => (Some(count), None),
        Err(failure) => (None, Some(failure.into_exception(ruby)?)),
    };
    Ok((pieces, count, exception))
}

/// `parse` (`src/date.rs:1491-1509` and each type's).
fn parse<W: Wrapped>(ruby: &Ruby, input: RString, description: Value) -> Result<Value, Error>
where
    W::Inner: Checked,
{
    let input = memory::owned_text(ruby, input)?;
    let description = Description::from_value(description)?;
    let parsed = guarded(ruby, move || W::Inner::checked_parse(&input, &description))?;
    Ok(frozen(ruby, W::new(parsed)).as_value())
}

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the version check of time 0.3.55's format
//   description parser (src/format_description/parse/mod.rs:17-23)

/// `parse_borrowed::<VERSION>` or `parse_owned::<VERSION>`
/// (`src/format_description/parse/mod.rs:116-187`) for any version but 1
/// and 2, whose items `items.rs` parses. Version 3 returns a
/// `FormatDescriptionV3`; any other fails time's `assert_version!`, which
/// Rust's compiler would refuse.
fn format_description_parse(
    ruby: &Ruby,
    Int(version): Int<u8>,
    owned: bool,
    input: RString,
) -> Result<Value, Error> {
    let input = memory::owned_text(ruby, input)?;
    let description = guarded(ruby, move || match version {
        3 if owned => Ok(format_description::parse_owned::<3>(&input)?),
        3 => Ok(format_description::parse_borrowed::<3>(&input)?.to_owned()),
        _ => Err(Failure::Type("invalid version provided".to_owned())),
    })?;
    Ok(frozen(ruby, NFormat(description)).as_value())
}

// SPDX-SnippetEnd

/// `FormatDescriptionV3`'s `Debug` (`format_description_v3.rs:28-33`).
fn format_description_debug(ruby: &Ruby, description: &NFormat) -> Result<RString, Error> {
    debug_text(ruby, &description.0)
}

/// `Iso8601`'s `Debug` for a configuration
/// (`src/format_description/well_known/iso8601.rs:34-41`).
fn iso8601_debug(
    ruby: &Ruby,
    settings: (u8, bool, bool, u8, u8, u8, u8),
) -> Result<RString, Error> {
    let parts = guarded(ruby, || Parts::new(settings))?;
    debug_text(ruby, &Described(parts))
}

/// `Config`'s derived `Debug` (`src/format_description/well_known/iso8601.rs:155-174`).
fn iso8601_config_debug(
    ruby: &Ruby,
    settings: (u8, bool, bool, u8, u8, u8, u8),
) -> Result<RString, Error> {
    let config = guarded(ruby, || Ok(Parts::new(settings)?.config()))?;
    debug_text(ruby, &config)
}

/// `Config::encode` (`src/format_description/well_known/iso8601/adt_hack.rs:51-87`).
fn iso8601_encode(ruby: &Ruby, settings: (u8, bool, bool, u8, u8, u8, u8)) -> Result<u128, Error> {
    guarded(ruby, || Ok(Parts::new(settings)?.config().encode()))
}

macro_rules! define_formatting {
    ($native:ident, $($prefix:literal => $wrapper:ty),+ $(,)?) => {$(
        $native.define_singleton_method(concat!($prefix, "_format"), function!(format::<$wrapper>, 2))?;
        $native.define_singleton_method(
            concat!($prefix, "_format_into"),
            function!(format_into::<$wrapper>, 2),
        )?;
        $native.define_singleton_method(concat!($prefix, "_parse"), function!(parse::<$wrapper>, 2))?;
    )+};
}

/// Defines `FormatDescription::FormatDescriptionV3` and the functions on
/// `Native`.
pub fn define(ruby: &Ruby, time: RModule, native: RModule) -> Result<(), Error> {
    time.define_module("FormatDescription")?
        .define_class("FormatDescriptionV3", ruby.class_object())?
        .undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no Ractor
    // races for it (docs/contributors/design/translation.md,
    // "Ractors").
    let _ = <NFormat as magnus::TypedData>::class(ruby);
    native.define_singleton_method(
        "format_description_parse",
        function!(format_description_parse, 3),
    )?;
    native.define_singleton_method(
        "format_description_debug",
        function!(format_description_debug, 1),
    )?;
    native.define_singleton_method("iso8601_debug", function!(iso8601_debug, 1))?;
    native.define_singleton_method("iso8601_encode", function!(iso8601_encode, 1))?;
    native.define_singleton_method("iso8601_config_debug", function!(iso8601_config_debug, 1))?;
    define_formatting!(
        native,
        "date" => NDate,
        "time" => NTime,
        "utc_offset" => NUtcOffset,
        "plain" => NPlain,
        "utc" => NUtc,
        "timestamp" => NTimestamp,
        "offset_date_time" => NOffsetDateTime,
    );
    Ok(())
}
