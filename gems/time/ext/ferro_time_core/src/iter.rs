// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `iter` module does without calling Ruby.

use std::fmt::{self, Debug};
use std::sync::{Mutex, MutexGuard, PoisonError};

use time::iter::{MonthIter, Rev, WeekdayIter};
use time::Month;

use crate::values::weekday_number;
use crate::Failure;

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
    pub fn new(inner: T) -> Self {
        Self {
            start: inner.clone(),
            state: State::Live(inner),
        }
    }
}

/// A native value behind a lock, cloned out and written back whole, or
/// taken out once by a method that consumes it.
pub trait Held {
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
    #[must_use]
    fn consumed(by: &str) -> Failure {
        Failure::Io(format!("{} consumed by {}#{by}", Self::CLASS, Self::SHORT))
    }

    /// A copy of the iterator held, or `IOError` once it is used up.
    ///
    /// # Errors
    ///
    /// `IOError` once the iterator is used up.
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
    ///
    /// # Errors
    ///
    /// `IOError` once the iterator is used up.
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
    ///
    /// # Errors
    ///
    /// `IOError` once the iterator is used up.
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

/// The `'static` name of a method that takes `self`, as `State` keeps it.
///
/// # Errors
///
/// `TypeError` for a name no method that takes `self` has.
pub fn consuming(name: &str) -> Result<&'static str, Failure> {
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

/// time's two `Rev` types, which Ruby holds in one class.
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
#[must_use]
pub fn infinite_message(name: &str, method: Infinite) -> String {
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

    /// `max`, `min`, and `is_sorted`, which only month iterators have,
    /// since `Weekday` has no order.
    fn ordered(&self) -> Option<Ordered>;
}

/// What time's `max`, `min`, and `is_sorted` answer for a month iterator.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Ordered {
    /// `max`, as a month number.
    pub max: u8,
    /// `min`, as a month number.
    pub min: u8,
    /// `is_sorted`.
    pub is_sorted: bool,
}

/// The `Ordered` answers of a month iterator, through time's own methods.
pub fn ordered_months(iter: impl Iterator<Item = Month> + Clone) -> Option<Ordered> {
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

/// A method name the Ruby side never passes.
#[must_use]
pub fn unknown(type_name: &str, name: &str) -> Failure {
    Failure::Argument(format!("unknown {type_name} method: {name}"))
}

#[cfg(test)]
mod tests {
    use time::iter::{MonthIter, WeekdayIter};
    use time::{Month, Weekday};

    use super::{infinite_message, Cycle, Held, Infinite, Iterating, Reversed};
    use crate::{capture, Failure, Panic};
    use std::sync::Mutex;

    /// A holder of a `MonthIter`, as the extension's native object is one.
    struct Holder(Mutex<Iterating<MonthIter>>);

    impl Held for Holder {
        type Inner = MonthIter;

        const CLASS: &'static str = "Ferro::Time::Iter::MonthIter";

        const SHORT: &'static str = "MonthIter";

        fn cell(&self) -> &Mutex<Iterating<MonthIter>> {
            &self.0
        }
    }

    /// A method that takes `self` moves the iterator out once; every read
    /// after it, and a second move, fail with the first method's name
    /// (`docs/contributors/design/translation.md`).
    #[test]
    fn a_consuming_method_takes_the_iterator_once() {
        let held = Holder(Mutex::new(Iterating::new(MonthIter::new(Month::January))));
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
