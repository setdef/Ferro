// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The format-item tree: components, their modifiers, and the borrowed and
//! owned items of versions 1 and 2 and `strftime` descriptions (time 0.3.55
//! `src/format_description/component.rs`, `modifier.rs`,
//! `borrowed_format_item.rs`, `owned_format_item.rs`).
//!
//! Ruby owns the tree as `Data` values. It crosses as nested Arrays: an
//! item is `[tag, payload]`, its tag the variant's place in time's enum
//! (`Literal` 0 to `First` 5), and a component is its variant's name
//! and then its modifier's fields in time's order,
//! an enum as its variant's place, a `bool` as itself, and `Ignore`'s
//! count as an Integer.
//!
//! Rust rebuilds a modifier only through time's public `default` (or
//! `Ignore::count`) and `with_*` builders. It reads one back without
//! touching its `pub(crate)` fields: `modifier.with_field(v) == modifier`
//! holds exactly when the field is `v`, since each builder sets one field
//! and `PartialEq` is derived.

#![allow(deprecated)]

use crate::Raise;

use magnus::{
    function, prelude::*, Error, Integer, RArray, RModule, RString, Ruby, Symbol, TryConvert, Value,
};
use time::format_description::modifier::{
    MonthRepr, Padding, SubsecondDigits, TrailingInput, UnixTimestampPrecision, WeekNumberRepr,
    WeekdayRepr, YearRange, YearRepr,
};
use time::format_description::{Component, OwnedFormatItem};

use crate::integer::Int;
use crate::memory;
use crate::{debug_text, guarded};
pub use ferro_time_core::items::*;

/// A modifier field as magnus reads and writes it.
trait Crossing: Sized {
    /// The field Ruby sent.
    fn from_value(value: Value) -> Result<Self, Error>;

    /// The field as Ruby reads it.
    fn into_value(self, ruby: &Ruby) -> Value;
}

impl Crossing for Encoded {
    /// The field Ruby sent: an Integer, or `true` or `false` (magnus
    /// reads any other value as its truthiness, and the gem's Ruby sends
    /// only these).
    fn from_value(value: Value) -> Result<Self, Error> {
        if let Some(integer) = Integer::from_value(value) {
            return Ok(Self::Int(integer.to_u64()?));
        }
        Ok(Self::Bool(bool::try_convert(value)?))
    }

    /// The field as Ruby reads it.
    fn into_value(self, ruby: &Ruby) -> Value {
        match self {
            Self::Int(number) => ruby.integer_from_u64(number).as_value(),
            Self::Bool(true) => ruby.qtrue().as_value(),
            Self::Bool(false) => ruby.qfalse().as_value(),
        }
    }
}

/// The component Ruby encoded as `value`: its name, then its fields.
fn component_value(ruby: &Ruby, value: Value) -> Result<Component, Error> {
    let array = RArray::try_convert(value)?;
    let name = memory::owned_text(ruby, RString::try_convert(array.entry(0)?)?)?;
    let fields = (1..array.len())
        .map(|index| Encoded::from_value(array.entry(index.cast_signed())?))
        .collect::<Result<Vec<_>, _>>()?;
    build(&name, &fields).map_err(|failure| failure.into_error(ruby))
}

/// `component` as Ruby reads it: its name, then its fields.
fn component_to(ruby: &Ruby, component: Component) -> Result<RArray, Error> {
    let (name, fields) = fields_of(component).map_err(|failure| failure.into_error(ruby))?;
    memory::array_of(ruby, fields.len() + 1, 0..=fields.len(), |at| {
        at.checked_sub(1).map_or_else(
            || memory::utf8_str(ruby, name).map(RString::as_value),
            |field| Ok(fields[field].into_value(ruby)),
        )
    })
}
/// The owned item Ruby encoded as `value`, `depth` levels down the tree.
pub fn item_from(ruby: &Ruby, value: Value, depth: usize) -> Result<OwnedFormatItem, Error> {
    if depth > MAX_DEPTH {
        return Err(Error::new(
            ruby.exception_arg_error(),
            format!("format items nested more than {MAX_DEPTH} levels deep"),
        ));
    }
    let array = RArray::try_convert(value)?;
    let tag = u8::try_convert(array.entry(0)?)?;
    let payload: Value = array.entry(1)?;
    Ok(match tag {
        0 => OwnedFormatItem::Literal(
            memory::owned_bytes(ruby, RString::try_convert(payload)?)?.into(),
        ),
        1 => OwnedFormatItem::StringLiteral(
            memory::owned_text(ruby, RString::try_convert(payload)?)?.into(),
        ),
        2 => OwnedFormatItem::Component(component_value(ruby, payload)?),
        3 => OwnedFormatItem::Compound(items_from(ruby, payload, depth + 1)?.into()),
        4 => OwnedFormatItem::Optional(Box::new(item_from(ruby, payload, depth + 1)?)),
        5 => OwnedFormatItem::First(items_from(ruby, payload, depth + 1)?.into()),
        other => {
            return Err(Error::new(
                ruby.exception_type_error(),
                format!("no format item variant {other}"),
            ))
        }
    })
}

/// The owned items Ruby encoded as the Array `value`, `depth` levels down.
pub fn items_from(ruby: &Ruby, value: Value, depth: usize) -> Result<Vec<OwnedFormatItem>, Error> {
    let array = RArray::try_convert(value)?;
    (0..array.len())
        .map(|index| item_from(ruby, array.entry(index.cast_signed())?, depth))
        .collect()
}

/// `item` as Ruby reads it.
fn item_to(ruby: &Ruby, item: &OwnedFormatItem) -> Result<RArray, Error> {
    let (tag, payload): (u8, Value) = match item {
        OwnedFormatItem::Literal(bytes) => (0, memory::binary_str(ruby, bytes)?.as_value()),
        OwnedFormatItem::StringLiteral(text) => (1, memory::utf8_str(ruby, text)?.as_value()),
        OwnedFormatItem::Component(component) => (2, component_to(ruby, *component)?.as_value()),
        OwnedFormatItem::Compound(items) => (3, items_to(ruby, items)?.as_value()),
        OwnedFormatItem::Optional(inner) => (4, item_to(ruby, inner)?.as_value()),
        OwnedFormatItem::First(items) => (5, items_to(ruby, items)?.as_value()),
        _ => return Err(unknown("format item").into_error(ruby)),
    };
    memory::array(ruby, &[ruby.into_value(tag), payload])
}

/// `items` as Ruby reads them.
pub fn items_to(ruby: &Ruby, items: &[OwnedFormatItem]) -> Result<RArray, Error> {
    memory::array_of(ruby, items.len(), items, |item| {
        item_to(ruby, item).map(RArray::as_value)
    })
}

/// `parse_borrowed::<1>` or `::<2>`
/// (`src/format_description/parse/mod.rs:124-153`), encoded for Ruby.
fn format_description_items(
    ruby: &Ruby,
    Int(version): Int<u8>,
    input: RString,
) -> Result<RArray, Error> {
    use time::format_description::parse_borrowed;
    let input = memory::owned_text(ruby, input)?;
    let items = guarded(ruby, move || {
        v1_v2(
            version,
            || Ok(owned_items(&parse_borrowed::<1>(&input)?)),
            || Ok(owned_items(&parse_borrowed::<2>(&input)?)),
        )
    })?;
    items_to(ruby, &items)
}

/// `parse_owned::<1>` or `::<2>`
/// (`src/format_description/parse/mod.rs:155-187`), encoded for Ruby.
fn format_description_item(
    ruby: &Ruby,
    Int(version): Int<u8>,
    input: RString,
) -> Result<RArray, Error> {
    use time::format_description::parse_owned;
    let input = memory::owned_text(ruby, input)?;
    let item = guarded(ruby, move || {
        v1_v2(
            version,
            || Ok(parse_owned::<1>(&input)?),
            || Ok(parse_owned::<2>(&input)?),
        )
    })?;
    item_to(ruby, &item)
}

/// `parse_strftime_borrowed` (`src/format_description/parse/strftime.rs:12-29`),
/// encoded for Ruby.
fn format_description_strftime_items(ruby: &Ruby, input: RString) -> Result<RArray, Error> {
    use time::format_description::parse_strftime_borrowed;
    let input = memory::owned_text(ruby, input)?;
    let items = guarded(ruby, move || {
        Ok(owned_items(&parse_strftime_borrowed(&input)?))
    })?;
    items_to(ruby, &items)
}

/// `parse_strftime_owned` (`src/format_description/parse/strftime.rs:31-40`),
/// encoded for Ruby.
fn format_description_strftime_item(ruby: &Ruby, input: RString) -> Result<RArray, Error> {
    use time::format_description::parse_strftime_owned;
    let input = memory::owned_text(ruby, input)?;
    let item = guarded(ruby, move || Ok(parse_strftime_owned(&input)?))?;
    item_to(ruby, &item)
}

/// time's `Debug` for what Ruby encoded: an item (`kind` 0), a component
/// (1), or a component's modifier (2) (`borrowed_format_item.rs:44-57`,
/// `owned_format_item.rs:42-55`, and the derived `Debug`s).
fn format_item_debug(ruby: &Ruby, kind: u8, value: Value) -> Result<RString, Error> {
    if kind == 0 {
        return debug_text(ruby, &item_from(ruby, value, 0)?);
    }
    let component = component_value(ruby, value)?;
    if kind == 1 {
        debug_text(ruby, &component)
    } else {
        debug_text(ruby, &guarded(ruby, || modifier_of(component))?)
    }
}

/// A description made of items as magnus reads it.
pub trait ItemsFromRuby: Sized {
    /// The items Ruby encoded, or `None` when `value` encodes none.
    fn from_value(ruby: &Ruby, value: Value) -> Result<Option<Self>, Error>;
}

impl ItemsFromRuby for Items {
    /// The items Ruby encoded as `[:item, item]` or `[:items, [item, ...]]`,
    /// or `None` when `value` is no such Array.
    fn from_value(ruby: &Ruby, value: Value) -> Result<Option<Self>, Error> {
        let Ok(array) = RArray::try_convert(value) else {
            return Ok(None);
        };
        let Ok(kind) = Symbol::try_convert(array.entry::<Value>(0)?) else {
            return Ok(None);
        };
        let payload: Value = array.entry(1)?;
        match kind.name()?.as_ref() {
            "item" => Ok(Some(Self::One(item_from(ruby, payload, 0)?))),
            "items" => Ok(Some(Self::Many(items_from(ruby, payload, 0)?))),
            _ => Ok(None),
        }
    }
}

/// time's derived `Debug` for the variant at `index` of the modifier enum
/// named `name` (`src/format_description/modifier.rs`), so a variant's
/// `debug` is Rust's text (`docs/contributors/design/translation.md`).
fn modifier_enum_debug(ruby: &Ruby, name: Symbol, index: u64) -> Result<RString, Error> {
    let name = name.name()?;
    let variant = guarded(ruby, || match name.as_ref() {
        "Padding" => variant_of::<Padding>(index),
        "SubsecondDigits" => variant_of::<SubsecondDigits>(index),
        "TrailingInput" => variant_of::<TrailingInput>(index),
        "MonthRepr" => variant_of::<MonthRepr>(index),
        "WeekdayRepr" => variant_of::<WeekdayRepr>(index),
        "WeekNumberRepr" => variant_of::<WeekNumberRepr>(index),
        "YearRepr" => variant_of::<YearRepr>(index),
        "YearRange" => variant_of::<YearRange>(index),
        "UnixTimestampPrecision" => variant_of::<UnixTimestampPrecision>(index),
        _ => Err(unknown("modifier enum")),
    })?;
    debug_text(ruby, &variant)
}

/// `TrailingInput::X as u8` for the variant at `index`
/// (`src/format_description/modifier.rs:1145-1152`): the one modifier enum
/// that is exhaustive and fieldless, so Rust may cast it, and `to_i` binds
/// the cast (`docs/contributors/design/translation.md`).
fn trailing_input_to_i(ruby: &Ruby, index: u64) -> Result<u8, Error> {
    guarded(ruby, || {
        TrailingInput::decode(Encoded::Int(index))
            .map(|value| value as u8)
            .ok_or_else(|| unknown("modifier variant"))
    })
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("modifier_enum_debug", function!(modifier_enum_debug, 2))?;
    native.define_singleton_method("trailing_input_to_i", function!(trailing_input_to_i, 1))?;
    native.define_singleton_method(
        "format_description_items",
        function!(format_description_items, 2),
    )?;
    native.define_singleton_method(
        "format_description_item",
        function!(format_description_item, 2),
    )?;
    native.define_singleton_method(
        "format_description_strftime_items",
        function!(format_description_strftime_items, 1),
    )?;
    native.define_singleton_method(
        "format_description_strftime_item",
        function!(format_description_strftime_item, 1),
    )?;
    native.define_singleton_method("format_item_debug", function!(format_item_debug, 2))?;
    Ok(())
}
