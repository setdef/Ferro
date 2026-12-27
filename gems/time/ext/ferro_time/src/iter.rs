// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's `iter` module: `DateIter`, `MonthIter`, `WeekdayIter`, and
//! `Rev` (time 0.3.55 `src/iter/*.rs`;
//! `gems/time/docs/contributors/design.md`, "Iterators").
//!
//! Each public iterator is a Ruby subclass of `Enumerator`, whose own
//! methods read only Enumerator's data, so the Rust iterator lives in a
//! private object the Ruby one holds: `Native::DateIter`, `Native::MonthIter`,
//! `Native::WeekdayIter`, or `Native::Rev`. An iterator advances through
//! `&mut self`, so that object is mutable and its value sits behind a
//! `Mutex`, as `Parsed`'s does. The lock is held only to clone the iterator
//! out or write it back: every crate call works on the copy, so no Ruby
//! code, and no crate code, runs under it
//! (`gems/url/docs/contributors/design.md`,
//! "Nothing of Ruby's under a Url's lock"). A month crosses as its number and
//! a weekday as its days from Monday, as everywhere in the gem.

use crate::Raise;
use std::sync::Mutex;

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RModule, RString, Ruby, Symbol,
    TypedData, Value,
};
use time::iter::{DateIter, MonthIter, WeekdayIter};
use time::{Date, Month, Weekday};

use crate::copy::Snapshot;
use crate::integer::Int;
use crate::values::{month, weekday, NDate};
use crate::{debug_text, frozen_option, guarded, Failure};
pub use ferro_time_core::iter::*;

macro_rules! held {
    ($($wrapper:ident($inner:ty) => $native:literal, $class:literal, $short:literal, $placeholder:expr;)+) => {$(
        #[doc = concat!("`", $native, "`, holding the `", stringify!($inner), "` of a `", $class, "`.")]
        #[magnus::wrap(class = $native, free_immediately, size)]
        pub struct $wrapper(Mutex<Iterating<$inner>>);

        impl $wrapper {
            /// An object holding `inner`, which starts there.
            fn live(inner: $inner) -> Self {
                Self(Mutex::new(Iterating::new(inner)))
            }
        }

        impl Default for $wrapper {
            /// What Ruby's allocator makes before `initialize_copy` or
            /// `_load_data` replaces it: a value time's public API also
            /// builds.
            fn default() -> Self {
                Self::live($placeholder)
            }
        }

        impl Held for $wrapper {
            type Inner = $inner;

            const CLASS: &'static str = $class;

            const SHORT: &'static str = $short;

            fn cell(&self) -> &Mutex<Iterating<$inner>> {
                &self.0
            }
        }
    )+};
}

held! {
    NDateIter(DateIter) => "Ferro::Time::Native::DateIter", "Ferro::Time::Iter::DateIter", "DateIter", DateIter::new(Date::MAX, Date::MIN);
    NMonthIter(MonthIter) => "Ferro::Time::Native::MonthIter", "Ferro::Time::Iter::MonthIter", "MonthIter", MonthIter::new(Month::January);
    NWeekdayIter(WeekdayIter) => "Ferro::Time::Native::WeekdayIter", "Ferro::Time::Iter::WeekdayIter", "WeekdayIter", WeekdayIter::new(Weekday::Monday);
    NRev(Reversed) => "Ferro::Time::Native::Rev", "Ferro::Time::Iter::Rev", "Rev", Reversed::Month(MonthIter::new(Month::January).rev());
}

/// Starts `held` over at `inner`, refusing a frozen one with Ruby's own
/// `FrozenError`, for `initialize_copy` and `_load_data`.
fn replace<H: Held + TypedData>(held: Obj<H>, inner: H::Inner) -> Result<(), Error> {
    held.check_frozen()?;
    held.reset(inner);
    Ok(())
}

/// A copy of `held`'s iterator, or Ruby's `IOError` once it is used up.
fn live<H: Held + TypedData>(ruby: &Ruby, held: &H) -> Result<H::Inner, Error> {
    held.get().map_err(|failure| failure.into_error(ruby))
}

/// `held`'s iterator, which the method `name` takes by value and so uses
/// up, or Ruby's `IOError` if something already did.
fn take<H: Held + TypedData>(ruby: &Ruby, held: &H, name: &str) -> Result<H::Inner, Error> {
    consuming(name)
        .and_then(|by| held.take(by))
        .map_err(|failure| failure.into_error(ruby))
}

/// `DateIter::new(start, end)` (`src/iter/date_iter.rs:16-40`), for
/// `initialize`.
fn date_iter_new(start: &NDate, end: &NDate) -> NDateIter {
    NDateIter::live(DateIter::new(start.0, end.0))
}

/// `next` or `next_back` (`src/iter/date_iter.rs:69-82`, `:157-169`), or
/// `peek`, which is `next` on a clone, so the iterator stays where it is.
fn date_iter_step(ruby: &Ruby, iter: &NDateIter, name: Symbol) -> Result<Value, Error> {
    let name = name.name()?;
    let mut copy = live(ruby, iter)?;
    let item = guarded(ruby, || match name.as_ref() {
        "next" | "peek" => Ok(copy.next()),
        "next_back" => Ok(copy.next_back()),
        other => Err(unknown("DateIter", other)),
    })?;
    if name != "peek" {
        iter.set(copy);
    }
    Ok(frozen_option(ruby, item.map(NDate)))
}

/// `nth` or `nth_back` (`src/iter/date_iter.rs:100-138`, `:171-204`).
fn date_iter_nth(
    ruby: &Ruby,
    iter: &NDateIter,
    name: Symbol,
    Int(n): Int<usize>,
) -> Result<Value, Error> {
    let name = name.name()?;
    let mut copy = live(ruby, iter)?;
    let item = guarded(ruby, || match name.as_ref() {
        "nth" => Ok(copy.nth(n)),
        "nth_back" => Ok(copy.nth_back(n)),
        other => Err(unknown("DateIter", other)),
    })?;
    iter.set(copy);
    Ok(frozen_option(ruby, item.map(NDate)))
}

/// `len` (`src/iter/date_iter.rs:207-216`), on a copy, or `count`
/// (`:90-93`), which takes the iterator by value and uses it up.
fn date_iter_count(ruby: &Ruby, iter: &NDateIter, name: Symbol) -> Result<usize, Error> {
    let name = name.name()?;
    if name == "len" {
        let copy = live(ruby, iter)?;
        return guarded(ruby, || Ok(copy.len()));
    }
    let owned = take(ruby, iter, &name)?;
    guarded(ruby, || match name.as_ref() {
        "count" => Ok(owned.count()),
        other => Err(unknown("DateIter", other)),
    })
}

/// `last`, `max`, or `min` (`src/iter/date_iter.rs:95-98`, `:140-148`),
/// each taking the iterator by value and using it up.
fn date_iter_end(ruby: &Ruby, iter: &NDateIter, name: Symbol) -> Result<Value, Error> {
    let name = name.name()?;
    let owned = take(ruby, iter, &name)?;
    let item = guarded(ruby, || match name.as_ref() {
        "last" => Ok(owned.last()),
        "max" => Ok(owned.max()),
        "min" => Ok(owned.min()),
        other => Err(unknown("DateIter", other)),
    })?;
    Ok(frozen_option(ruby, item.map(NDate)))
}

/// `size_hint` (`src/iter/date_iter.rs:84-88`).
fn date_iter_size_hint(ruby: &Ruby, iter: &NDateIter) -> Result<(usize, Option<usize>), Error> {
    let copy = live(ruby, iter)?;
    guarded(ruby, || Ok(copy.size_hint()))
}

/// `is_sorted` (`src/iter/date_iter.rs:150-153`), which takes the iterator
/// by value and uses it up.
fn date_iter_is_sorted(ruby: &Ruby, iter: &NDateIter) -> Result<bool, Error> {
    let owned = take(ruby, iter, "is_sorted")?;
    guarded(ruby, || Ok(owned.is_sorted()))
}

/// `MonthIter::new(start)` (`src/iter/month_iter.rs:21-34`), for
/// `initialize`.
fn month_iter_new(ruby: &Ruby, number: u8) -> Result<NMonthIter, Error> {
    let start = month(number).map_err(|failure| failure.into_error(ruby))?;
    Ok(NMonthIter::live(MonthIter::new(start)))
}

/// `WeekdayIter::new(start)` (`src/iter/weekday_iter.rs:20-33`), for
/// `initialize`.
fn weekday_iter_new(ruby: &Ruby, days: u8) -> Result<NWeekdayIter, Error> {
    let start = weekday(days).map_err(|failure| failure.into_error(ruby))?;
    Ok(NWeekdayIter::live(WeekdayIter::new(start)))
}

/// `MonthIter::rev` (`src/iter/month_iter.rs:36-48`), which takes the
/// iterator by value and uses it up.
fn month_iter_rev(ruby: &Ruby, iter: &NMonthIter) -> Result<NRev, Error> {
    let owned = take(ruby, iter, "rev")?;
    Ok(NRev::live(Reversed::Month(owned.rev())))
}

/// `WeekdayIter::rev` (`src/iter/weekday_iter.rs:35-47`), which takes the
/// iterator by value and uses it up.
fn weekday_iter_rev(ruby: &Ruby, iter: &NWeekdayIter) -> Result<NRev, Error> {
    let owned = take(ruby, iter, "rev")?;
    Ok(NRev::live(Reversed::Weekday(owned.rev())))
}

/// `next` on one of the infinite iterators, or `peek`, which is `next` on a
/// clone, so the iterator stays where it is.
fn cycle_step<H: Held + TypedData>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<u8, Error>
where
    H::Inner: Cycle,
{
    let name = name.name()?;
    let peek = match name.as_ref() {
        "next" => false,
        "peek" => true,
        other => return Err(unknown("Iterator", other).into_error(ruby)),
    };
    let mut copy = live(ruby, iter)?;
    let number = guarded(ruby, || Ok(copy.next_number()))?;
    if !peek {
        iter.set(copy);
    }
    Ok(number)
}

/// `nth` on one of the infinite iterators.
fn cycle_nth<H: Held + TypedData>(ruby: &Ruby, iter: &H, Int(n): Int<usize>) -> Result<u8, Error>
where
    H::Inner: Cycle,
{
    let mut copy = live(ruby, iter)?;
    let number = guarded(ruby, || Ok(copy.nth_number(n)))?;
    iter.set(copy);
    Ok(number)
}

/// `size_hint` on one of the infinite iterators.
fn cycle_size_hint<H: Held + TypedData>(
    ruby: &Ruby,
    iter: &H,
) -> Result<(usize, Option<usize>), Error>
where
    H::Inner: Cycle,
{
    let copy = live(ruby, iter)?;
    guarded(ruby, || Ok(copy.hint()))
}

/// `count` or `last` on one of the infinite iterators: each takes the
/// iterator by value, so it is used up, and then time panics, so the gem
/// refuses with `RangeError` and time's message, never calling it
/// (`gems/time/docs/contributors/design.md`, "Panics").
fn cycle_infinite<H: Held + TypedData>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<(), Error>
where
    H::Inner: Cycle,
{
    let name = name.name()?;
    let method = match name.as_ref() {
        "count" => Infinite::Count,
        "last" => Infinite::Last,
        other => return Err(unknown("Iterator", other).into_error(ruby)),
    };
    let owned = take(ruby, iter, &name)?;
    guarded(ruby, || {
        Err(Failure::Range(infinite_message(owned.name(), method)))
    })
}

/// `all` or `any` on one of the infinite iterators, through time's own
/// overrides (`src/iter/month_iter.rs:81-95`), yielding each item's number
/// to the block. `yield_value` runs the block under `rb_protect`, so an
/// exception or a `break` comes back as an `Err`, which stops time's loop
/// and resumes in Ruby once this returns. time's overrides
/// leave the iterator unchanged, so nothing is written back.
fn cycle_test<H: Held + TypedData>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<bool, Error>
where
    H::Inner: Cycle,
{
    let name = name.name()?;
    let all = match name.as_ref() {
        "all" => true,
        "any" => false,
        other => return Err(unknown("Iterator", other).into_error(ruby)),
    };
    let mut copy = live(ruby, iter)?;
    let mut stopped: Option<Error> = None;
    let mut test = |number: u8| match ruby.yield_value::<u8, Value>(number) {
        Ok(answer) => answer.to_bool(),
        Err(error) => {
            stopped = Some(error);
            !all
        }
    };
    let answer = guarded(ruby, || {
        Ok(if all {
            copy.all_numbers(&mut test)
        } else {
            copy.any_numbers(&mut test)
        })
    })?;
    stopped.map_or(Ok(answer), Err)
}

/// `max`, `min`, or `is_sorted` on a month iterator (`src/iter/month_iter.rs:97-111`,
/// `:160-173`), each taking the iterator by value and using it up; `nil`
/// for a weekday iterator, which has none and which the Ruby side never
/// asks.
fn cycle_ordered<H: Held + TypedData>(
    ruby: &Ruby,
    iter: &H,
    name: Symbol,
) -> Result<Option<Value>, Error>
where
    H::Inner: Cycle,
{
    let name = name.name()?;
    let owned = take(ruby, iter, &name)?;
    let ordered = guarded(ruby, || Ok(owned.ordered()))?;
    let Some(ordered) = ordered else {
        return Ok(None);
    };
    Ok(Some(match name.as_ref() {
        "max" => ruby.into_value(ordered.max),
        "min" => ruby.into_value(ordered.min),
        "is_sorted" => ruby.into_value(ordered.is_sorted),
        other => return Err(unknown(owned.name(), other).into_error(ruby)),
    }))
}

/// Takes the iterator back to where it was made or copied, for `rewind`;
/// `IOError` once it is used up.
fn rewind<H: Held + TypedData>(ruby: &Ruby, iter: &H) -> Result<(), Error> {
    iter.rewind().map_err(|failure| failure.into_error(ruby))
}

/// time's derived `PartialEq`; `IOError` if either side is used up, as
/// Rust cannot compare a value it moved.
fn eq<H: Held + TypedData>(ruby: &Ruby, left: &H, right: &H) -> Result<bool, Error> {
    let (left, right) = (live(ruby, left)?, live(ruby, right)?);
    guarded(ruby, || Ok(left == right))
}

/// time's derived `Debug`.
fn debug<H: Held + TypedData>(ruby: &Ruby, iter: &H) -> Result<RString, Error> {
    let copy = live(ruby, iter)?;
    debug_text(ruby, &copy)
}

/// `Clone`, for `dup` and `clone` of the native object: `initialize_copy`
/// copies the iterator where it stands, which the copy's `rewind` returns
/// to, refusing to overwrite a frozen object as Ruby's own
/// `initialize_copy` refuses (`rb_obj_init_copy` in Ruby's `object.c`),
/// and to copy one that is used up, as a closed IO refuses `dup`.
fn initialize_copy<H: Held + TypedData>(
    ruby: &Ruby,
    copy: Obj<H>,
    original: &H,
) -> Result<(), Error> {
    replace(copy, live(ruby, original)?)
}

/// A frozen, shareable `Snapshot` of where `iter` stands, labeled with the
/// class of `owner`, or `IOError` once it is used up, as `dup` refuses one
/// (`copy.rs`). `owner` is the native object itself for its own
/// `_dump_data`, or the public iterator holding it for that one's.
fn snapshot<H: Held + TypedData>(
    ruby: &Ruby,
    iter: &H,
    owner: Value,
) -> Result<Obj<Snapshot>, Error>
where
    H::Inner: Send + Sync + 'static,
{
    Snapshot::wrap(ruby, owner, live(ruby, iter)?)
}

/// `_dump_data` of the native object, which Ruby 4.1 calls to copy it
/// for another Ractor, as the public iterator's instance variable.
fn dump_data<H: Held + TypedData>(ruby: &Ruby, iter: Obj<H>) -> Result<Obj<Snapshot>, Error>
where
    H::Inner: Send + Sync + 'static,
{
    snapshot(ruby, &*iter, iter.as_value())
}

/// `_load_data` of the native object, which Ruby 4.1 calls on the copy it
/// allocates: the iterator `snapshot` holds, as `initialize_copy` copies
/// it, refusing a frozen copy and a snapshot of another class.
fn load_data<H: Held + TypedData>(
    ruby: &Ruby,
    copy: Obj<H>,
    snapshot: &Snapshot,
) -> Result<(), Error>
where
    H::Inner: 'static,
{
    replace(copy, snapshot.value(ruby, copy.as_value())?)
}

/// A new native object holding the iterator `snapshot` holds, for the
/// public iterator `owner`'s `_load_data`: `TypeError` for a snapshot of
/// another class, so a `Rev::Weekdays` never holds a `Rev<MonthIter>`.
fn restore<H: Held + TypedData + Default>(
    ruby: &Ruby,
    snapshot: &Snapshot,
    owner: Value,
) -> Result<H, Error>
where
    H::Inner: 'static,
{
    let held = H::default();
    held.reset(snapshot.value(ruby, owner)?);
    Ok(held)
}

/// Defines one native class under `Native`, with an allocator, which
/// `dup` and Ruby 4.1's copy for another Ractor need, `initialize_copy`,
/// and the hooks Ruby 4.1 copies it with, and the functions every
/// iterator's Ruby class calls: `<prefix>_rewind`, `_eq`, `_debug`,
/// `_dump`, which snapshots it for the public iterator's `_dump_data`, and
/// `_load`, which restores one for its `_load_data`.
macro_rules! native_class {
    ($ruby:ident, $native:ident, $name:literal, $prefix:literal, $wrapper:ty) => {
        let class = $native.define_class($name, $ruby.class_object())?;
        class.define_alloc_func::<$wrapper>();
        // Resolve magnus's lazy class lookup now, on the main Ractor, so no
        // Ractor races for it (docs/contributors/design/translation.md,
        // "Ractors").
        let _ = <$wrapper as magnus::TypedData>::class($ruby);
        class.define_method("initialize_copy", method!(initialize_copy::<$wrapper>, 1))?;
        class.define_private_method("_dump_data", method!(dump_data::<$wrapper>, 0))?;
        class.define_private_method("_load_data", method!(load_data::<$wrapper>, 1))?;
        $native.define_singleton_method(
            concat!($prefix, "_rewind"),
            function!(rewind::<$wrapper>, 1),
        )?;
        $native.define_singleton_method(concat!($prefix, "_eq"), function!(eq::<$wrapper>, 2))?;
        $native
            .define_singleton_method(concat!($prefix, "_debug"), function!(debug::<$wrapper>, 1))?;
        $native.define_singleton_method(
            concat!($prefix, "_dump"),
            function!(snapshot::<$wrapper>, 2),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_load"),
            function!(restore::<$wrapper>, 2),
        )?;
    };
}

/// Defines the methods one infinite iterator's Ruby class calls on
/// `Native`.
macro_rules! cyclic {
    ($native:ident, $prefix:literal, $wrapper:ty) => {
        $native.define_singleton_method(
            concat!($prefix, "_step"),
            function!(cycle_step::<$wrapper>, 2),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_nth"),
            function!(cycle_nth::<$wrapper>, 2),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_size_hint"),
            function!(cycle_size_hint::<$wrapper>, 1),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_infinite"),
            function!(cycle_infinite::<$wrapper>, 2),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_test"),
            function!(cycle_test::<$wrapper>, 2),
        )?;
        $native.define_singleton_method(
            concat!($prefix, "_ordered"),
            function!(cycle_ordered::<$wrapper>, 2),
        )?;
    };
}

/// Defines the native iterator classes and the functions the public
/// iterators, which `lib/ferro/time/iter.rb` defines, call.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native_class!(ruby, native, "DateIter", "date_iter", NDateIter);
    native_class!(ruby, native, "MonthIter", "month_iter", NMonthIter);
    native_class!(ruby, native, "WeekdayIter", "weekday_iter", NWeekdayIter);
    native_class!(ruby, native, "Rev", "rev", NRev);
    native.define_singleton_method("date_iter_new", function!(date_iter_new, 2))?;
    native.define_singleton_method("date_iter_step", function!(date_iter_step, 2))?;
    native.define_singleton_method("date_iter_nth", function!(date_iter_nth, 3))?;
    native.define_singleton_method("date_iter_count", function!(date_iter_count, 2))?;
    native.define_singleton_method("date_iter_end", function!(date_iter_end, 2))?;
    native.define_singleton_method("date_iter_size_hint", function!(date_iter_size_hint, 1))?;
    native.define_singleton_method("date_iter_is_sorted", function!(date_iter_is_sorted, 1))?;
    native.define_singleton_method("month_iter_new", function!(month_iter_new, 1))?;
    native.define_singleton_method("month_iter_rev", function!(month_iter_rev, 1))?;
    native.define_singleton_method("weekday_iter_new", function!(weekday_iter_new, 1))?;
    native.define_singleton_method("weekday_iter_rev", function!(weekday_iter_rev, 1))?;
    cyclic!(native, "month_iter", NMonthIter);
    cyclic!(native, "weekday_iter", NWeekdayIter);
    cyclic!(native, "rev", NRev);
    Ok(())
}
