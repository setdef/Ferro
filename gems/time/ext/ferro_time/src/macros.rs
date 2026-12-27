// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's macros (time 0.3.55 `src/macros.rs`), run on a Ruby String by
//! time-macros 0.2.32's own parsers, patched in `vendor/time_macros_time`
//! (`gems/time/docs/contributors/design.md`, "Macros"). `date!` to
//! `timestamp!` answer the numbers the macro's expansion hands time's
//! constructors, and the Ruby side builds the value from them.
//! `format_description!` answers the items of a version 1 or 2 expansion,
//! encoded as `items.rs` encodes them, or the version 3 description itself,
//! built as the expansion builds it.

use magnus::{function, prelude::*, Error, IntoValue, RModule, RString, Ruby, Value};
use time_macros::ferro::{self, Description, Text};

use crate::format::NFormat;
use crate::items::items_to;
use crate::memory;
use crate::{frozen, guarded, quietly, Failure};
pub use ferro_time_core::macros::*;

fn macro_date(ruby: &Ruby, input: RString) -> Result<Date, Error> {
    let input = memory::owned_text(ruby, input)?;
    guarded(ruby, || {
        ferro::date(&input).map_err(|refusal| refused(&refusal))
    })
}

fn macro_time(ruby: &Ruby, input: RString) -> Result<Time, Error> {
    let input = memory::owned_text(ruby, input)?;
    guarded(ruby, || {
        ferro::time(&input).map_err(|refusal| refused(&refusal))
    })
}

fn macro_offset(ruby: &Ruby, input: RString) -> Result<Offset, Error> {
    let input = memory::owned_text(ruby, input)?;
    guarded(ruby, || {
        ferro::offset(&input).map_err(|refusal| refused(&refusal))
    })
}

/// `datetime!`: the date, the time, and the offset or `nil`.
fn macro_datetime(ruby: &Ruby, input: RString) -> Result<(Date, Time, Option<Offset>), Error> {
    let input = memory::owned_text(ruby, input)?;
    guarded(ruby, || {
        let value = ferro::datetime(&input).map_err(|refusal| refused(&refusal))?;
        Ok((value.date, value.time, value.offset))
    })
}

fn macro_utc_datetime(ruby: &Ruby, input: RString) -> Result<(Date, Time), Error> {
    let input = memory::owned_text(ruby, input)?;
    guarded(ruby, || {
        ferro::utc_datetime(&input).map_err(|refusal| refused(&refusal))
    })
}

fn macro_timestamp(ruby: &Ruby, input: RString) -> Result<(i64, u32), Error> {
    let input = memory::owned_text(ruby, input)?;
    guarded(ruby, || {
        ferro::timestamp(&input).map_err(|refusal| refused(&refusal))
    })
}

/// `format_description!(version = <version>, <text>)`: the encoded items
/// of a version 1 or 2 expansion, or a version 3 `FormatDescriptionV3`.
/// `bytes` makes the text a byte string literal.
fn macro_format_description(
    ruby: &Ruby,
    version: RString,
    text: RString,
    bytes: bool,
) -> Result<Value, Error> {
    let version = memory::owned_text(ruby, version)?;
    let (raw, string) = if bytes {
        (memory::owned_bytes(ruby, text)?, None)
    } else {
        (Vec::new(), Some(memory::owned_text(ruby, text)?))
    };
    let description = guarded(ruby, || {
        let text = string.as_deref().map_or(Text::Bytes(&raw), Text::Str);
        // time-macros' own panics come back as a refusal; `quietly` keeps
        // the hook from printing the one it catches.
        let expanded = quietly(|| ferro::format_description(&version, text))
            .map_err(|panic| Failure::Panic(panic.0))?;
        match expanded.map_err(|refusal| refused(&refusal))? {
            Description::Items(items) => Ok(Err(owned_items(&items)?)),
            Description::V3(item) => Ok(Ok(v3_item(&item)?.into_opaque())),
        }
    })?;
    match description {
        Ok(v3) => Ok(frozen(ruby, NFormat(v3)).as_value()),
        Err(items) => Ok(items_to(ruby, &items)?.into_value_with(ruby)),
    }
}

/// Defines the macro functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("macro_date", function!(macro_date, 1))?;
    native.define_singleton_method("macro_time", function!(macro_time, 1))?;
    native.define_singleton_method("macro_offset", function!(macro_offset, 1))?;
    native.define_singleton_method("macro_datetime", function!(macro_datetime, 1))?;
    native.define_singleton_method("macro_utc_datetime", function!(macro_utc_datetime, 1))?;
    native.define_singleton_method("macro_timestamp", function!(macro_timestamp, 1))?;
    native.define_singleton_method(
        "macro_format_description",
        function!(macro_format_description, 3),
    )?;
    Ok(())
}
