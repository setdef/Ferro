// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time as a Rust shared library, the one copy that every Ferro gem's
//! extension in a process uses, with the Ruby objects that stand for its
//! values (`gems/time/docs/contributors/design.md`, "The crates").
//!
//! rustc links time, and time-core, deranged, `num-conv`, powerfmt,
//! `num_threads`, and the patched time-macros, which only time uses, into
//! this library, and exports their public symbols. A crate that depends on
//! this one, and on time, finds time already in a shared library, so rustc
//! links its code against this library rather than copying time into the
//! crate.
//!
//! magnus takes a Ruby object as a wrapped type only where the object's
//! type record is the one that type's `TypedData` answers (magnus 0.10.0
//! `src/r_typed_data.rs:363-403`). The record is a static of the crate
//! that wraps the type, so every wrapped type is here, in the one copy of
//! the library in a process: every Ferro gem's extension that takes or
//! makes one of time's values then shares its record
//! (`docs/contributors/adr/010.md`). The methods of each class are the
//! extension's.

pub use time;

use std::sync::{Mutex, PoisonError};

use ferro_time_core::iter::{Held, Iterating, Reversed};
use time::format_description::FormatDescriptionV3;
use time::iter::{DateIter, MonthIter, WeekdayIter};
use time::parsing::Parsed;
use time::{
    Date, Month, OffsetDateTime, PlainDateTime, SignedDuration, Time, Timestamp, UtcDateTime,
    UtcOffset, Weekday,
};

// The crates below time that other gems hold as shared libraries. rustc
// takes a crate from its shared library only where the code refers to the
// library's crate, and would otherwise build it into this one.
use ferro_libc_dylib as _;
use ferro_magnus_dylib as _;
use ferro_proc_macro2_dylib as _;

/// `Ferro::Time::Date`, holding a `time::Date`.
#[magnus::wrap(class = "Ferro::Time::Date", free_immediately, size, frozen_shareable)]
pub struct NDate(pub Date);

/// `Ferro::Time::Time`, holding a `time::Time`.
#[magnus::wrap(class = "Ferro::Time::Time", free_immediately, size, frozen_shareable)]
pub struct NTime(pub Time);

/// `Ferro::Time::PlainDateTime`, holding a `time::PlainDateTime`.
#[magnus::wrap(
    class = "Ferro::Time::PlainDateTime",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NPlain(pub PlainDateTime);

/// `Ferro::Time::UtcDateTime`, holding a `time::UtcDateTime`.
#[magnus::wrap(
    class = "Ferro::Time::UtcDateTime",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NUtc(pub UtcDateTime);

/// `Ferro::Time::OffsetDateTime`, holding a `time::OffsetDateTime`.
#[magnus::wrap(
    class = "Ferro::Time::OffsetDateTime",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NOffsetDateTime(pub OffsetDateTime);

/// `Ferro::Time::Timestamp`, holding a `time::Timestamp`.
#[magnus::wrap(
    class = "Ferro::Time::Timestamp",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NTimestamp(pub Timestamp);

/// `Ferro::Time::UtcOffset`, holding a `time::UtcOffset`.
#[magnus::wrap(
    class = "Ferro::Time::UtcOffset",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NUtcOffset(pub UtcOffset);

/// `Ferro::Time::SignedDuration`, holding a `time::SignedDuration`.
#[magnus::wrap(
    class = "Ferro::Time::SignedDuration",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NDuration(pub SignedDuration);

/// `Ferro::Time::FormatDescription::FormatDescriptionV3`, holding time's
/// opaque version 3 description (`src/format_description/format_description_v3.rs:11-51`).
#[magnus::wrap(
    class = "Ferro::Time::FormatDescription::FormatDescriptionV3",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct NFormat(pub FormatDescriptionV3<'static>);

/// `Ferro::Time::Parsing::Parsed`, holding a `time::parsing::Parsed`.
#[magnus::wrap(class = "Ferro::Time::Parsing::Parsed", free_immediately, size)]
#[derive(Default)]
pub struct NParsed(Mutex<Parsed>);

impl From<Parsed> for NParsed {
    fn from(parsed: Parsed) -> Self {
        Self(Mutex::new(parsed))
    }
}

impl NParsed {
    /// A copy of the value held.
    #[must_use]
    pub fn get(&self) -> Parsed {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Replaces the value held.
    pub fn set(&self, parsed: Parsed) {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner) = parsed;
    }
}

macro_rules! held {
    ($($wrapper:ident($inner:ty) => $native:literal, $class:literal, $short:literal, $placeholder:expr;)+) => {$(
        #[doc = concat!("`", $native, "`, holding the `", stringify!($inner), "` of a `", $class, "`.")]
        #[magnus::wrap(class = $native, free_immediately, size)]
        pub struct $wrapper(Mutex<Iterating<$inner>>);

        impl $wrapper {
            /// An object holding `inner`, which starts there.
            pub fn live(inner: $inner) -> Self {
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
