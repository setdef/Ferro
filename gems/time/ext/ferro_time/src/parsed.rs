// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! `parsing::Parsed`, time's parser state, and every `parse_with_defaults`
//! and `TryFrom<Parsed>` (time 0.3.55 `src/parsing/parsed.rs`).
//!
//! A Ruby `Parsed` is mutable, as Rust's `&mut self` setters make it, so the
//! native value sits behind a `Mutex`. The lock is held only to copy the
//! `Copy` value out or back: every crate call works on a copy, so no Ruby
//! code, and no crate code, runs under it
//! (`gems/url/docs/contributors/design.md`,
//! "Nothing of Ruby's under a Url's lock").

use crate::format::FromRuby;
use crate::items::ItemsFromRuby;
use crate::Raise;
use std::num::NonZero;
use std::sync::{Mutex, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RClass, RModule, RString, Ruby, Value,
};
use time::parsing::Parsed;
use time::{Month, Weekday};

use crate::copy::Snapshot;
use crate::format::Description;
use crate::integer::{integer, Int};
use crate::items::Items;
use crate::memory;
use crate::values::{
    self, NDate, NOffsetDateTime, NPlain, NTime, NTimestamp, NUtc, NUtcOffset, Wrapped,
};
use crate::{debug_text, frozen, guarded};
pub use ferro_time_core::parsed::*;

/// `Ferro::Time::Parsing::Parsed`, holding a `time::parsing::Parsed`.
#[magnus::wrap(class = "Ferro::Time::Parsing::Parsed", free_immediately, size)]
#[derive(Default)]
pub struct NParsed(Mutex<Parsed>);

impl NParsed {
    /// A copy of the value held.
    pub fn get(&self) -> Parsed {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Replaces the value held.
    fn set(&self, parsed: Parsed) {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner) = parsed;
    }
}

/// A value as a `Parsed` component takes it from Ruby and gives it back.
trait Component: Copy {
    /// What Ruby passes and receives.
    type Ruby: magnus::TryConvert + magnus::IntoValue;

    /// The component Ruby passed, or `RangeError` in magnus's words for a
    /// zero where Rust takes a `NonZero`.
    fn from_ruby(ruby: &Ruby, value: Self::Ruby) -> Result<Self, Error>;

    /// What Ruby passed, as `Self::Ruby`. An integer crosses through
    /// `integer`, which refuses a Float or a Rational.
    fn arg(value: Value) -> Result<Self::Ruby, Error>;

    /// The component as Ruby reads it.
    fn to_ruby(self) -> Self::Ruby;
}

macro_rules! plain {
    ($($type:ty),+) => {$(
        impl Component for $type {
            type Ruby = $type;

            fn from_ruby(_: &Ruby, value: $type) -> Result<Self, Error> {
                Ok(value)
            }

            fn arg(value: Value) -> Result<$type, Error> {
                integer(value)
            }

            fn to_ruby(self) -> $type {
                self
            }
        }
    )+};
}

plain!(i8, i16, i32, u8, u32, i128);

impl Component for bool {
    type Ruby = Self;

    fn from_ruby(_: &Ruby, value: Self) -> Result<Self, Error> {
        Ok(value)
    }

    fn arg(value: Value) -> Result<Self, Error> {
        Self::try_convert(value)
    }

    fn to_ruby(self) -> Self {
        self
    }
}

macro_rules! nonzero {
    ($($type:ty => $name:literal),+) => {$(
        impl Component for NonZero<$type> {
            type Ruby = $type;

            fn from_ruby(ruby: &Ruby, value: $type) -> Result<Self, Error> {
                Self::new(value).ok_or_else(|| {
                    Error::new(
                        ruby.exception_range_error(),
                        concat!("integer 0 too small to convert into `", $name, "`"),
                    )
                })
            }

            fn arg(value: Value) -> Result<$type, Error> {
                integer(value)
            }

            fn to_ruby(self) -> $type {
                self.get()
            }
        }
    )+};
}

nonzero!(u8 => "NonZero<u8>", u16 => "NonZero<u16>");

impl Component for Month {
    type Ruby = u8;

    fn from_ruby(ruby: &Ruby, value: u8) -> Result<Self, Error> {
        values::month(value).map_err(|failure| failure.into_error(ruby))
    }

    fn arg(value: Value) -> Result<u8, Error> {
        integer(value)
    }

    fn to_ruby(self) -> u8 {
        self.into()
    }
}

impl Component for Weekday {
    type Ruby = u8;

    fn from_ruby(ruby: &Ruby, value: u8) -> Result<Self, Error> {
        values::weekday(value).map_err(|failure| failure.into_error(ruby))
    }

    fn arg(value: Value) -> Result<u8, Error> {
        integer(value)
    }

    fn to_ruby(self) -> u8 {
        values::weekday_number(self)
    }
}

macro_rules! accessors {
    ($($get:ident, $set:ident, $with:ident: $type:ty;)+) => {
        $(
            /// The getter of the same name (`src/parsing/parsed.rs:619-812`).
            fn $get(ruby: &Ruby, parsed: &NParsed) -> Result<Option<<$type as Component>::Ruby>, Error> {
                let value = parsed.get();
                guarded(ruby, || Ok(value.$get().map(Component::to_ruby)))
            }

            /// The setter of the same name (`src/parsing/parsed.rs:814-928`):
            /// `true` when time set the value, `nil` when it refused. A
            /// frozen `Parsed` raises Ruby's `FrozenError` first.
            fn $set(ruby: &Ruby, parsed: Obj<NParsed>, value: Value) -> Result<Option<bool>, Error> {
                parsed.check_frozen()?;
                let value = <$type as Component>::from_ruby(ruby, <$type as Component>::arg(value)?)?;
                let mut copy = parsed.get();
                let set = guarded(ruby, || Ok(copy.$set(value)))?;
                parsed.set(copy);
                Ok(set.map(|()| true))
            }

            /// The builder of the same name (`src/parsing/parsed.rs:930-1137`):
            /// a new `Parsed`, or `nil` when time refused.
            fn $with(ruby: &Ruby, parsed: &NParsed, value: Value) -> Result<Option<Obj<NParsed>>, Error> {
                let value = <$type as Component>::from_ruby(ruby, <$type as Component>::arg(value)?)?;
                let copy = parsed.get();
                let built = guarded(ruby, || Ok(copy.$with(value)))?;
                Ok(built.map(|built| ruby.obj_wrap(NParsed(Mutex::new(built)))))
            }
        )+

        /// Defines the accessors on `Native`.
        fn define_accessors(native: RModule) -> Result<(), Error> {
            $(
                native.define_singleton_method(concat!("parsed_", stringify!($get)), function!($get, 1))?;
                native.define_singleton_method(concat!("parsed_", stringify!($set)), function!($set, 2))?;
                native.define_singleton_method(concat!("parsed_", stringify!($with)), function!($with, 2))?;
            )+
            Ok(())
        }
    };
}

accessors! {
    year, set_year, with_year: i32;
    year_last_two, set_year_last_two, with_year_last_two: u8;
    iso_year, set_iso_year, with_iso_year: i32;
    iso_year_last_two, set_iso_year_last_two, with_iso_year_last_two: u8;
    month, set_month, with_month: Month;
    sunday_week_number, set_sunday_week_number, with_sunday_week_number: u8;
    monday_week_number, set_monday_week_number, with_monday_week_number: u8;
    iso_week_number, set_iso_week_number, with_iso_week_number: NonZero<u8>;
    weekday, set_weekday, with_weekday: Weekday;
    ordinal, set_ordinal, with_ordinal: NonZero<u16>;
    day, set_day, with_day: NonZero<u8>;
    hour_24, set_hour_24, with_hour_24: u8;
    hour_12, set_hour_12, with_hour_12: NonZero<u8>;
    hour_12_is_pm, set_hour_12_is_pm, with_hour_12_is_pm: bool;
    minute, set_minute, with_minute: u8;
    second, set_second, with_second: u8;
    subsecond, set_subsecond, with_subsecond: u32;
    offset_hour, set_offset_hour, with_offset_hour: i8;
    offset_minute_signed, set_offset_minute_signed, with_offset_minute_signed: i8;
    offset_second_signed, set_offset_second_signed, with_offset_second_signed: i8;
    unix_timestamp_nanos, set_unix_timestamp_nanos, with_unix_timestamp_nanos: i128;
}

macro_rules! centuries {
    ($($get:ident, $negative:ident, $set:ident, $with:ident;)+) => {
        $(
            /// The getter of the same name (`src/parsing/parsed.rs:631-682`).
            fn $get(ruby: &Ruby, parsed: &NParsed) -> Result<Option<i16>, Error> {
                let value = parsed.get();
                guarded(ruby, || Ok(value.$get()))
            }

            /// The getter of the same name (`src/parsing/parsed.rs:640-680`).
            fn $negative(ruby: &Ruby, parsed: &NParsed) -> Result<Option<bool>, Error> {
                let value = parsed.get();
                guarded(ruby, || Ok(value.$negative()))
            }

            /// The setter of the same name, whose sign comes from
            /// `is_negative` only when `value` is zero
            /// (`src/parsing/parsed.rs:838-875`). A frozen `Parsed` raises
            /// Ruby's `FrozenError` first.
            fn $set(ruby: &Ruby, parsed: Obj<NParsed>, Int(value): Int<i16>, is_negative: bool) -> Result<Option<bool>, Error> {
                parsed.check_frozen()?;
                let mut copy = parsed.get();
                let set = guarded(ruby, || Ok(copy.$set(value, is_negative)))?;
                parsed.set(copy);
                Ok(set.map(|()| true))
            }

            /// The builder of the same name (`src/parsing/parsed.rs:941-982`).
            fn $with(ruby: &Ruby, parsed: &NParsed, Int(value): Int<i16>, is_negative: bool) -> Result<Option<Obj<NParsed>>, Error> {
                let copy = parsed.get();
                let built = guarded(ruby, || Ok(copy.$with(value, is_negative)))?;
                Ok(built.map(|built| ruby.obj_wrap(NParsed(Mutex::new(built)))))
            }
        )+

        /// Defines the century accessors on `Native`.
        fn define_centuries(native: RModule) -> Result<(), Error> {
            $(
                native.define_singleton_method(concat!("parsed_", stringify!($get)), function!($get, 1))?;
                native.define_singleton_method(concat!("parsed_", stringify!($negative)), function!($negative, 1))?;
                native.define_singleton_method(concat!("parsed_", stringify!($set)), function!($set, 3))?;
                native.define_singleton_method(concat!("parsed_", stringify!($with)), function!($with, 3))?;
            )+
            Ok(())
        }
    };
}

centuries! {
    year_century, year_century_is_negative, set_year_century, with_year_century;
    iso_year_century, iso_year_century_is_negative, set_iso_year_century, with_iso_year_century;
}

/// What a `parse_*` method of `Parsed` leaves: the rest of `input`, a
/// binary String, as Rust returns the rest of its `&[u8]`. `rest` is the
/// length of what is left, which is the end of `input`, so Ruby makes the
/// String from `input` itself and Rust holds no second copy of it.
fn remaining(ruby: &Ruby, input: &[u8], rest: usize) -> Result<Value, Error> {
    memory::binary_str(ruby, &input[input.len() - rest..]).map(RString::as_value)
}

/// `Parsed::parse_item` or `parse_items` (`src/parsing/parsed.rs:548-581`),
/// with the item or items Ruby encoded. A frozen `Parsed` raises Ruby's
/// `FrozenError` first.
fn parse_items(
    ruby: &Ruby,
    parsed: Obj<NParsed>,
    input: RString,
    items: Value,
) -> Result<Value, Error> {
    parsed.check_frozen()?;
    let input = memory::owned_bytes(ruby, input)?;
    let items = Items::from_value(ruby, items)?
        .ok_or_else(|| Error::new(ruby.exception_type_error(), "no format items"))?;
    let mut copy = parsed.get();
    let rest = guarded(ruby, || {
        let rest = match &items {
            Items::One(item) => copy.parse_item(&input, item),
            Items::Many(items) => copy.parse_items(&input, items),
        };
        Ok(rest.map(<[u8]>::len)?)
    })?;
    parsed.set(copy);
    remaining(ruby, &input, rest)
}

/// `Parsed::parse_literal` (`src/parsing/parsed.rs:583-591`).
fn parse_literal(ruby: &Ruby, input: RString, literal: RString) -> Result<Value, Error> {
    let (input, literal) = (
        memory::owned_bytes(ruby, input)?,
        memory::owned_bytes(ruby, literal)?,
    );
    let rest = guarded(ruby, || {
        Ok(Parsed::parse_literal(&input, &literal).map(<[u8]>::len)?)
    })?;
    remaining(ruby, &input, rest)
}

/// `Parsed::parse_component` (`src/parsing/parsed.rs:593-616`), with the
/// component Ruby encoded as an item. A frozen `Parsed` raises Ruby's
/// `FrozenError` first.
fn parse_component(
    ruby: &Ruby,
    parsed: Obj<NParsed>,
    input: RString,
    item: Value,
) -> Result<Value, Error> {
    parsed.check_frozen()?;
    let Some(Items::One(time::format_description::OwnedFormatItem::Component(component))) =
        Items::from_value(ruby, item)?
    else {
        return Err(Error::new(ruby.exception_type_error(), "no component"));
    };
    let input = memory::owned_bytes(ruby, input)?;
    let mut copy = parsed.get();
    let rest = guarded(ruby, || {
        Ok(copy.parse_component(&input, component).map(<[u8]>::len)?)
    })?;
    parsed.set(copy);
    remaining(ruby, &input, rest)
}

/// `Parsed`'s derived `Debug`.
fn debug(ruby: &Ruby, parsed: &NParsed) -> Result<RString, Error> {
    debug_text(ruby, &parsed.get())
}

/// `Clone`, for `dup` and `clone`: `initialize_copy` copies the value,
/// refusing to overwrite a frozen `Parsed` as Ruby's own
/// `initialize_copy` refuses (`rb_obj_init_copy` in Ruby's `object.c`).
fn initialize_copy(copy: Obj<NParsed>, original: &NParsed) -> Result<(), Error> {
    copy.check_frozen()?;
    copy.set(original.get());
    Ok(())
}

/// `_dump_data`, which Ruby 4.1 calls to copy a `Parsed` for another
/// Ractor: a frozen, shareable `Snapshot` of it (`copy.rs`).
fn dump_data(ruby: &Ruby, parsed: Obj<NParsed>) -> Result<Obj<Snapshot>, Error> {
    Snapshot::wrap(ruby, parsed.as_value(), parsed.get())
}

/// `_load_data`, which Ruby 4.1 calls on the copy it allocates: the value
/// `snapshot` holds, as `initialize_copy` copies it, refusing a frozen
/// copy.
fn load_data(ruby: &Ruby, copy: Obj<NParsed>, snapshot: &Snapshot) -> Result<(), Error> {
    let value = snapshot.value(ruby, copy.as_value())?;
    copy.check_frozen()?;
    copy.set(value);
    Ok(())
}

/// `TryFrom<Parsed>` for a date or time type (`src/parsing/parsed.rs:1139-1393`).
fn try_from_parsed<W: Wrapped>(ruby: &Ruby, parsed: &NParsed) -> Result<Obj<W>, Error>
where
    W::Inner: Checked,
{
    let value = parsed.get();
    let converted = guarded(ruby, || W::Inner::checked_try_from(value))?;
    Ok(frozen(ruby, W::new(converted)))
}

/// `parse_with_defaults` (`src/date.rs:1511-1533` and each type's).
fn parse_with_defaults<W: Wrapped>(
    ruby: &Ruby,
    input: RString,
    description: Value,
    defaults: &NParsed,
) -> Result<Obj<W>, Error>
where
    W::Inner: Checked,
{
    let input = memory::owned_bytes(ruby, input)?;
    let description = Description::from_value(description)?;
    let defaults = defaults.get();
    let parsed = guarded(ruby, move || {
        W::Inner::checked_parse_with_defaults(&input, &description, defaults)
    })?;
    Ok(frozen(ruby, W::new(parsed)))
}

macro_rules! per_type {
    ($native:ident, $($prefix:literal => $wrapper:ty),+ $(,)?) => {$(
        $native.define_singleton_method(
            concat!($prefix, "_try_from_parsed"),
            function!(try_from_parsed::<$wrapper>, 1),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_parse_with_defaults"),
            function!(parse_with_defaults::<$wrapper>, 3),
        )?;
    )+};
}

/// Defines `Parsing::Parsed` and the functions on `Native`.
pub fn define(ruby: &Ruby, time: RModule, native: RModule) -> Result<(), Error> {
    let class: RClass = time
        .define_module("Parsing")?
        .define_class("Parsed", ruby.class_object())?;
    class.define_alloc_func::<NParsed>();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no Ractor
    // races for it (docs/contributors/design/translation.md,
    // "Ractors").
    let _ = <NParsed as magnus::TypedData>::class(ruby);
    class.define_method("initialize_copy", method!(initialize_copy, 1))?;
    class.define_private_method("_dump_data", method!(dump_data, 0))?;
    class.define_private_method("_load_data", method!(load_data, 1))?;
    define_accessors(native)?;
    define_centuries(native)?;
    native.define_singleton_method("parsed_parse_items", function!(parse_items, 3))?;
    native.define_singleton_method("parsed_parse_literal", function!(parse_literal, 2))?;
    native.define_singleton_method("parsed_parse_component", function!(parse_component, 3))?;
    native.define_singleton_method("parsed_debug", function!(debug, 1))?;
    per_type!(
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
