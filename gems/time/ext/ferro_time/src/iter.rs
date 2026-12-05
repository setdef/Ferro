// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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

use std::fmt::{self, Debug};
use std::sync::{Mutex, MutexGuard, PoisonError};

use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RModule, Ruby, Symbol, TypedData, Value,
};
use time::iter::{DateIter, MonthIter, Rev, WeekdayIter};
use time::{Date, Month, Weekday};

use crate::copy::Snapshot;
use crate::integer::Int;
use crate::values::{month, weekday, weekday_number, NDate};
use crate::{frozen_option, guarded, Failure};

/// A native iterator, or, once a method that takes `self` used it up, the
/// name of that method (`docs/contributors/design/translation.md`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum State<T> {
    /// The iterator, live.
    Live(T),
    /// Used up by the method named.
    Consumed(&'static str),
}

/// A native iterator as its Ruby object holds it: where it stands, and
/// where `rewind` takes it back to, the place it stood when it was made or
/// copied (`gems/time/docs/contributors/design.md`, "Iterators").
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Iterating<T> {
    /// Where the iterator stood when it was made or copied.
    start: T,
    /// Where it stands now.
    state: State<T>,
}

impl<T: Clone> Iterating<T> {
    /// An iterator that starts, and stands, at `inner`.
    fn new(inner: T) -> Self {
        Self {
            start: inner.clone(),
            state: State::Live(inner),
        }
    }
}

/// A native value behind a lock, cloned out and written back whole, or
/// taken out once by a method that consumes it.
pub trait Held: TypedData {
    /// time's iterator.
    type Inner: Clone + PartialEq + Debug;

    /// The public Ruby class's name, which an `IOError` names.
    const CLASS: &'static str;

    /// The type's short name, which an `IOError` names with the method.
    const SHORT: &'static str;

    /// The lock around it.
    fn cell(&self) -> &Mutex<Iterating<Self::Inner>>;

    /// The lock, taken; a panic while it was held left nothing half
    /// written, since every write replaces a whole value.
    fn lock(&self) -> MutexGuard<'_, Iterating<Self::Inner>> {
        self.cell().lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Ruby's `IOError` for an iterator `by` used up, worded as the gem's
    /// other consumed values word it: `Ferro::Time::Iter::MonthIter
    /// consumed by MonthIter#rev`.
    fn consumed(by: &str) -> Failure {
        Failure::Io(format!("{} consumed by {}#{by}", Self::CLASS, Self::SHORT))
    }

    /// A copy of the iterator held, or `IOError` once it is used up.
    fn get(&self) -> Result<Self::Inner, Failure> {
        match &self.lock().state {
            State::Live(inner) => Ok(inner.clone()),
            State::Consumed(by) => Err(Self::consumed(by)),
        }
    }

    /// Replaces where the iterator stands, live again.
    fn set(&self, inner: Self::Inner) {
        self.lock().state = State::Live(inner);
    }

    /// Starts the iterator over at `inner`, which `rewind` then returns to.
    fn reset(&self, inner: Self::Inner) {
        *self.lock() = Iterating::new(inner);
    }

    /// Takes the iterator back to where it started, or `IOError` once it
    /// is used up, as Rust cannot reuse a value it moved.
    fn rewind(&self) -> Result<(), Failure> {
        let consumed = {
            let mut iterating = self.lock();
            match iterating.state {
                State::Consumed(by) => Some(by),
                State::Live(_) => {
                    iterating.state = State::Live(iterating.start.clone());
                    None
                }
            }
        };
        consumed.map_or(Ok(()), |by| Err(Self::consumed(by)))
    }

    /// The iterator held, which `by`, a method that takes `self`, uses
    /// up: Rust's move. `IOError` if it is already used up.
    fn take(&self, by: &'static str) -> Result<Self::Inner, Failure> {
        let previous = {
            let mut iterating = self.lock();
            let previous = std::mem::replace(&mut iterating.state, State::Consumed(by));
            if let State::Consumed(earlier) = previous {
                iterating.state = State::Consumed(earlier);
            }
            previous
        };
        match previous {
            State::Live(inner) => Ok(inner),
            State::Consumed(earlier) => Err(Self::consumed(earlier)),
        }
    }
}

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
            /// builds (`gems/time/docs/contributors/design.md`,
            /// "Mutable values").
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

/// The `'static` name of a method that takes `self`, as `State` keeps it.
fn consuming(name: &str) -> Result<&'static str, Failure> {
    Ok(match name {
        "rev" => "rev",
        "count" => "count",
        "last" => "last",
        "max" => "max",
        "min" => "min",
        "is_sorted" => "is_sorted",
        other => return Err(unknown("Iterator", other)),
    })
}

/// time's two `Rev` types, which Ruby holds in one class
/// (`gems/time/docs/contributors/design.md`, "Rev").
#[derive(Clone, PartialEq, Eq)]
pub enum Reversed {
    /// `Rev<MonthIter>`.
    Month(Rev<MonthIter>),
    /// `Rev<WeekdayIter>`.
    Weekday(Rev<WeekdayIter>),
}

impl Debug for Reversed {
    /// The `Debug` of the `Rev` held, as time derives it.
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Month(rev) => rev.fmt(f),
            Self::Weekday(rev) => rev.fmt(f),
        }
    }
}

/// Which of the two methods that panic on an infinite iterator.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Infinite {
    /// `count`.
    Count,
    /// `last`.
    Last,
}

/// time's panic message for `count` or `last` on the infinite iterator
/// `name` (`src/iter/month_iter.rs:73-79`, `:136-142`;
/// `src/iter/weekday_iter.rs:72-78`, `:119-125`).
fn infinite_message(name: &str, method: Infinite) -> String {
    match method {
        Infinite::Count => format!("`{name}` is infinite and cannot be counted"),
        Infinite::Last => format!("`{name}` is infinite and has no last element"),
    }
}

/// One of time's four infinite iterators, its items as the numbers that
/// cross to Ruby.
pub trait Cycle: Clone + PartialEq + Debug {
    /// The type name time's panics use.
    fn name(&self) -> &'static str;

    /// `Iterator::next`, which never ends.
    fn next_number(&mut self) -> u8;

    /// `Iterator::nth`, which never ends.
    fn nth_number(&mut self, n: usize) -> u8;

    /// `Iterator::size_hint`.
    fn hint(&self) -> (usize, Option<usize>);

    /// `Iterator::all`, over the numbers.
    fn all_numbers(&mut self, f: &mut dyn FnMut(u8) -> bool) -> bool;

    /// `Iterator::any`, over the numbers.
    fn any_numbers(&mut self, f: &mut dyn FnMut(u8) -> bool) -> bool;

    /// `max`, `min`, and `is_sorted`, which only month iterators have
    /// (`gems/time/docs/contributors/design.md`, "Rev").
    fn ordered(&self) -> Option<Ordered>;
}

/// What time's `max`, `min`, and `is_sorted` answer for a month iterator.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Ordered {
    /// `max`, as a month number.
    max: u8,
    /// `min`, as a month number.
    min: u8,
    /// `is_sorted`.
    is_sorted: bool,
}

/// The `Ordered` answers of a month iterator, through time's own methods.
fn ordered_months(iter: impl Iterator<Item = Month> + Clone) -> Option<Ordered> {
    Some(Ordered {
        max: u8::from(iter.clone().max()?),
        min: u8::from(iter.clone().min()?),
        is_sorted: iter.is_sorted(),
    })
}

macro_rules! cycle {
    ($($type:ty => $name:literal, $number:expr, $ordered:expr;)+) => {$(
        impl Cycle for $type {
            fn name(&self) -> &'static str {
                $name
            }

            fn next_number(&mut self) -> u8 {
                self.next().map_or(0, $number)
            }

            fn nth_number(&mut self, n: usize) -> u8 {
                self.nth(n).map_or(0, $number)
            }

            fn hint(&self) -> (usize, Option<usize>) {
                self.size_hint()
            }

            fn all_numbers(&mut self, f: &mut dyn FnMut(u8) -> bool) -> bool {
                self.all(|item| f($number(item)))
            }

            fn any_numbers(&mut self, f: &mut dyn FnMut(u8) -> bool) -> bool {
                self.any(|item| f($number(item)))
            }

            fn ordered(&self) -> Option<Ordered> {
                $ordered(self)
            }
        }
    )+};
}

cycle! {
    MonthIter => "MonthIter", u8::from, |iter: &MonthIter| ordered_months(iter.clone());
    Rev<MonthIter> => "Rev<MonthIter>", u8::from, |iter: &Rev<MonthIter>| ordered_months(iter.clone());
    WeekdayIter => "WeekdayIter", weekday_number, |_: &WeekdayIter| None;
    Rev<WeekdayIter> => "Rev<WeekdayIter>", weekday_number, |_: &Rev<WeekdayIter>| None;
}

impl Cycle for Reversed {
    fn name(&self) -> &'static str {
        match self {
            Self::Month(rev) => rev.name(),
            Self::Weekday(rev) => rev.name(),
        }
    }

    fn next_number(&mut self) -> u8 {
        match self {
            Self::Month(rev) => rev.next_number(),
            Self::Weekday(rev) => rev.next_number(),
        }
    }

    fn nth_number(&mut self, n: usize) -> u8 {
        match self {
            Self::Month(rev) => rev.nth_number(n),
            Self::Weekday(rev) => rev.nth_number(n),
        }
    }

    fn hint(&self) -> (usize, Option<usize>) {
        match self {
            Self::Month(rev) => rev.hint(),
            Self::Weekday(rev) => rev.hint(),
        }
    }

    fn all_numbers(&mut self, f: &mut dyn FnMut(u8) -> bool) -> bool {
        match self {
            Self::Month(rev) => rev.all_numbers(f),
            Self::Weekday(rev) => rev.all_numbers(f),
        }
    }

    fn any_numbers(&mut self, f: &mut dyn FnMut(u8) -> bool) -> bool {
        match self {
            Self::Month(rev) => rev.any_numbers(f),
            Self::Weekday(rev) => rev.any_numbers(f),
        }
    }

    fn ordered(&self) -> Option<Ordered> {
        match self {
            Self::Month(rev) => rev.ordered(),
            Self::Weekday(rev) => rev.ordered(),
        }
    }
}

/// Starts `held` over at `inner`, refusing a frozen one with Ruby's own
/// `FrozenError`, for `initialize_copy` and `_load_data`.
fn replace<H: Held>(held: Obj<H>, inner: H::Inner) -> Result<(), Error> {
    held.check_frozen()?;
    held.reset(inner);
    Ok(())
}

/// A copy of `held`'s iterator, or Ruby's `IOError` once it is used up.
fn live<H: Held>(ruby: &Ruby, held: &H) -> Result<H::Inner, Error> {
    held.get().map_err(|failure| failure.into_error(ruby))
}

/// `held`'s iterator, which the method `name` takes by value and so uses
/// up, or Ruby's `IOError` if something already did.
fn take<H: Held>(ruby: &Ruby, held: &H, name: &str) -> Result<H::Inner, Error> {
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
fn cycle_step<H: Held>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<u8, Error>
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
fn cycle_nth<H: Held>(ruby: &Ruby, iter: &H, Int(n): Int<usize>) -> Result<u8, Error>
where
    H::Inner: Cycle,
{
    let mut copy = live(ruby, iter)?;
    let number = guarded(ruby, || Ok(copy.nth_number(n)))?;
    iter.set(copy);
    Ok(number)
}

/// `size_hint` on one of the infinite iterators.
fn cycle_size_hint<H: Held>(ruby: &Ruby, iter: &H) -> Result<(usize, Option<usize>), Error>
where
    H::Inner: Cycle,
{
    let copy = live(ruby, iter)?;
    guarded(ruby, || Ok(copy.hint()))
}

/// `count` or `last` on one of the infinite iterators: each takes the
/// iterator by value, so it is used up, and then time panics, so the gem
/// refuses with `RangeError` and time's message, never calling it
/// (`gems/time/docs/contributors/design.md`,
/// "Methods that take the iterator by value").
fn cycle_infinite<H: Held>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<(), Error>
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
/// and resumes in Ruby once this returns
/// (`gems/time/docs/contributors/design.md`, "all and any"). time's overrides
/// leave the iterator unchanged, so nothing is written back.
fn cycle_test<H: Held>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<bool, Error>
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
fn cycle_ordered<H: Held>(ruby: &Ruby, iter: &H, name: Symbol) -> Result<Option<Value>, Error>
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
fn rewind<H: Held>(ruby: &Ruby, iter: &H) -> Result<(), Error> {
    iter.rewind().map_err(|failure| failure.into_error(ruby))
}

/// time's derived `PartialEq`; `IOError` if either side is used up, as
/// Rust cannot compare a value it moved.
fn eq<H: Held>(ruby: &Ruby, left: &H, right: &H) -> Result<bool, Error> {
    let (left, right) = (live(ruby, left)?, live(ruby, right)?);
    guarded(ruby, || Ok(left == right))
}

/// time's derived `Debug`.
fn debug<H: Held>(ruby: &Ruby, iter: &H) -> Result<String, Error> {
    let copy = live(ruby, iter)?;
    guarded(ruby, || Ok(format!("{copy:?}")))
}

/// `Clone`, for `dup` and `clone` of the native object: `initialize_copy`
/// copies the iterator where it stands, which the copy's `rewind` returns
/// to, refusing to overwrite a frozen object as Ruby's own
/// `initialize_copy` refuses (`rb_obj_init_copy` in Ruby's `object.c`),
/// and to copy one that is used up, as a closed IO refuses `dup`.
fn initialize_copy<H: Held>(ruby: &Ruby, copy: Obj<H>, original: &H) -> Result<(), Error> {
    replace(copy, live(ruby, original)?)
}

/// A frozen, shareable `Snapshot` of where `iter` stands, labeled with the
/// class of `owner`, or `IOError` once it is used up, as `dup` refuses one
/// (`copy.rs`). `owner` is the native object itself for its own
/// `_dump_data`, or the public iterator holding it for that one's.
fn snapshot<H: Held>(ruby: &Ruby, iter: &H, owner: Value) -> Result<Obj<Snapshot>, Error>
where
    H::Inner: Send + Sync + 'static,
{
    Snapshot::wrap(ruby, owner, live(ruby, iter)?)
}

/// `_dump_data` of the native object, which Ruby 4.1 calls to copy it
/// for another Ractor, as the public iterator's instance variable.
fn dump_data<H: Held>(ruby: &Ruby, iter: Obj<H>) -> Result<Obj<Snapshot>, Error>
where
    H::Inner: Send + Sync + 'static,
{
    snapshot(ruby, &*iter, iter.as_value())
}

/// `_load_data` of the native object, which Ruby 4.1 calls on the copy it
/// allocates: the iterator `snapshot` holds, as `initialize_copy` copies
/// it, refusing a frozen copy and a snapshot of another class.
fn load_data<H: Held>(ruby: &Ruby, copy: Obj<H>, snapshot: &Snapshot) -> Result<(), Error>
where
    H::Inner: 'static,
{
    replace(copy, snapshot.value(ruby, copy.as_value())?)
}

/// A new native object holding the iterator `snapshot` holds, for the
/// public iterator `owner`'s `_load_data`: `TypeError` for a snapshot of
/// another class, so a `Rev::Weekdays` never holds a `Rev<MonthIter>`.
fn restore<H: Held + Default>(ruby: &Ruby, snapshot: &Snapshot, owner: Value) -> Result<H, Error>
where
    H::Inner: 'static,
{
    let held = H::default();
    held.reset(snapshot.value(ruby, owner)?);
    Ok(held)
}

/// A method name the Ruby side never passes.
fn unknown(type_name: &str, name: &str) -> Failure {
    Failure::Argument(format!("unknown {type_name} method: {name}"))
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
        // Ractor races for it (gems/time/docs/contributors/design.md, "The GVL
        // and Ractors").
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

#[cfg(test)]
mod tests {
    use time::iter::{MonthIter, WeekdayIter};
    use time::{Month, Weekday};

    use super::{infinite_message, Cycle, Held, Infinite, NMonthIter, Reversed};
    use crate::{capture, Failure, Panic};

    /// A method that takes `self` moves the iterator out once; every read
    /// after it, and a second move, fail with the first method's name
    /// (`docs/contributors/design/translation.md`).
    #[test]
    fn a_consuming_method_takes_the_iterator_once() {
        let held = NMonthIter::default();
        assert_eq!(held.take("rev").ok(), Some(MonthIter::new(Month::January)));
        let message = "Ferro::Time::Iter::MonthIter consumed by MonthIter#rev".to_owned();
        assert!(matches!(held.get(), Err(Failure::Io(text)) if text == message));
        assert!(matches!(held.take("count"), Err(Failure::Io(text)) if text == message));
        held.set(MonthIter::new(Month::May));
        assert_eq!(held.get().ok(), Some(MonthIter::new(Month::May)));
    }

    #[test]
    fn the_refusals_carry_times_panic_messages() {
        fn month() -> MonthIter {
            MonthIter::new(Month::March)
        }
        fn weekday() -> WeekdayIter {
            WeekdayIter::new(Weekday::Friday)
        }
        // Each name is the one the gem's refusal uses (`Cycle::name`),
        // compared with the real panic, and with the name time's panic
        // spells out.
        /// The name the gem uses, the name time spells, the method, and
        /// the call that panics.
        type Case = (&'static str, &'static str, Infinite, fn());
        let cases: [Case; 8] = [
            (month().name(), "MonthIter", Infinite::Count, || {
                let _ = month().count();
            }),
            (month().name(), "MonthIter", Infinite::Last, || {
                let _ = month().last();
            }),
            (
                month().rev().name(),
                "Rev<MonthIter>",
                Infinite::Count,
                || {
                    let _ = month().rev().count();
                },
            ),
            (
                Reversed::Month(month().rev()).name(),
                "Rev<MonthIter>",
                Infinite::Last,
                || {
                    let _ = month().rev().last();
                },
            ),
            (weekday().name(), "WeekdayIter", Infinite::Count, || {
                let _ = weekday().count();
            }),
            (weekday().name(), "WeekdayIter", Infinite::Last, || {
                let _ = weekday().last();
            }),
            (
                weekday().rev().name(),
                "Rev<WeekdayIter>",
                Infinite::Count,
                || {
                    let _ = weekday().rev().count();
                },
            ),
            (
                Reversed::Weekday(weekday().rev()).name(),
                "Rev<WeekdayIter>",
                Infinite::Last,
                || {
                    let _ = weekday().rev().last();
                },
            ),
        ];
        for (name, spelled, method, call) in cases {
            assert_eq!(name, spelled);
            assert_eq!(
                capture(call),
                Err(Panic(infinite_message(name, method))),
                "{name} {method:?}"
            );
        }
    }
}
