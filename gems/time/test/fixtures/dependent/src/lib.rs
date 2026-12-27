// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The extension `test/test_sharing.rb` builds. Ruby calls `Init_dependent`
//! when it loads it, which defines `FerroTimeDependent` with magnus's code.
//! Its functions take and make time's `Date` as the Ruby object ferro-time's
//! library wraps, and call time's code, so the extension imports both from
//! the shared libraries by name.

// rustc links a crate only where the code names it, so naming the dylib
// crates is what makes rustc take rb-sys, bytes, and magnus from the
// shared libraries.
use ferro_bytes_dylib as _;
use ferro_magnus_dylib as _;
use ferro_rb_sys_dylib as _;
use ferro_time_dylib::NDate;
use magnus::{function, prelude::*, typed_data::Obj, Error, Ruby};
use time::{Date, Month};

/// The day after `date`, by time's code, made by this extension as a frozen
/// Ruby `Date`, as ferro-time makes each one.
fn day_after(ruby: &Ruby, date: &NDate) -> Obj<NDate> {
    let after = ruby.obj_wrap(NDate(date.0.next_day().unwrap_or(Date::MAX)));
    after.freeze();
    after
}

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), Error> {
    let module = ruby.define_module("FerroTimeDependent")?;
    // The last year of the time this extension runs, which large-dates
    // moves, and a day time's code names.
    module.const_set("MAX_YEAR", Date::MAX.year())?;
    let new_year = Date::from_calendar_date(2027, Month::January, 1).map(|date| date.to_julian_day());
    module.const_set("NEW_YEAR_JULIAN_DAY", new_year.unwrap_or_default())?;
    module.define_singleton_method("day_after", function!(day_after, 1))?;
    Ok(())
}
