// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's extension traits (time 0.3.55 `src/ext/`), which Ruby brings in as
//! refinements (`docs/contributors/design/translation.md`): `NumericalDuration`
//! on `i64` and `f64`, `NumericalStdDuration` on `u64` and `f64`, and
//! `SystemTimeExt` on `SystemTime`, Ruby's `::Time`, and `InstantExt` on
//! std's `Instant`, Ruby's monotonic seconds.
//! `NumericalDuration`'s `i64` impl calls `SignedDuration`'s own constructors
//! (`src/ext/numerical_duration.rs:79-125`), so Ruby's Integer refinement
//! calls `Native.duration_unit`.

use std::time::Instant;

use magnus::{function, prelude::*, Error, RModule, Ruby, Symbol, Value};
use time::ext::{InstantExt, SystemTimeExt};

use crate::calendar::unknown;
use crate::system_time::{since_epoch, system_time};
use crate::values::NDuration;
use crate::{frozen, guarded};
pub use ferro_time_core::extension::*;

/// `NumericalDuration for f64`'s methods.
fn numerical_duration_float(ruby: &Ruby, name: Symbol, value: f64) -> Result<Value, Error> {
    let name = name.name()?;
    let duration = guarded(ruby, || float_duration(&name, value))?;
    Ok(frozen(ruby, NDuration(duration)).as_value())
}

/// `NumericalStdDuration for u64`'s methods, as whole nanoseconds.
fn numerical_std_integer(ruby: &Ruby, name: Symbol, value: u64) -> Result<u128, Error> {
    let name = name.name()?;
    guarded(ruby, || integer_std(&name, value).map(|std| std.as_nanos()))
}

/// `NumericalStdDuration for f64`'s methods, as whole nanoseconds.
fn numerical_std_float(ruby: &Ruby, name: Symbol, value: f64) -> Result<u128, Error> {
    let name = name.name()?;
    guarded(ruby, || float_std(&name, value).map(|std| std.as_nanos()))
}

/// `SystemTimeExt::checked_add_signed` or `checked_sub_signed`
/// (`src/ext/systemtime.rs:41-60`), on the `SystemTime` a Ruby `::Time`
/// names; `nil` where the result leaves `SystemTime`'s range.
fn system_time_checked_signed(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    name: Symbol,
    duration: &NDuration,
) -> Result<Option<(i64, u32)>, Error> {
    let name = name.name()?;
    let duration = duration.0;
    guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        let result = match name.as_ref() {
            "checked_add_signed" => time.checked_add_signed(duration),
            "checked_sub_signed" => time.checked_sub_signed(duration),
            other => return Err(unknown("SystemTimeExt", other)),
        };
        Ok(result.map(since_epoch))
    })
}

/// `SystemTimeExt::signed_duration_since` (`src/ext/systemtime.rs:62-75`),
/// which saturates rather than fails.
fn system_time_signed_duration_since(
    ruby: &Ruby,
    seconds: i64,
    nanoseconds: u32,
    earlier_seconds: i64,
    earlier_nanoseconds: u32,
) -> Result<Value, Error> {
    let duration = guarded(ruby, || {
        let time = system_time(seconds, nanoseconds)?;
        let earlier = system_time(earlier_seconds, earlier_nanoseconds)?;
        Ok(time.signed_duration_since(earlier))
    })?;
    Ok(frozen(ruby, NDuration(duration)).as_value())
}

/// `Native.instant_signed`: `instant_signed` from the `Instant` of now.
fn instant_signed_now(
    ruby: &Ruby,
    offset: i128,
    name: Symbol,
    duration: &NDuration,
) -> Result<Option<i128>, Error> {
    let name = name.name()?;
    let duration = duration.0;
    guarded(ruby, || {
        instant_signed(Instant::now(), offset, &name, duration)
    })
}

/// `InstantExt::signed_duration_since` (`src/ext/instant.rs:52-70`, `:99-113`)
/// between the `Instant`s `offset` and `earlier` nanoseconds from now,
/// which saturates rather than fails.
fn instant_signed_duration_since(ruby: &Ruby, offset: i128, earlier: i128) -> Result<Value, Error> {
    let duration = guarded(ruby, || {
        let base = Instant::now();
        Ok(instant_at(base, offset)?.signed_duration_since(instant_at(base, earlier)?))
    })?;
    Ok(frozen(ruby, NDuration(duration)).as_value())
}

/// Defines the functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "numerical_duration_float",
        function!(numerical_duration_float, 2),
    )?;
    native.define_singleton_method("numerical_std_integer", function!(numerical_std_integer, 2))?;
    native.define_singleton_method("numerical_std_float", function!(numerical_std_float, 2))?;
    native.define_singleton_method(
        "system_time_checked_signed",
        function!(system_time_checked_signed, 4),
    )?;
    native.define_singleton_method(
        "system_time_signed_duration_since",
        function!(system_time_signed_duration_since, 4),
    )?;
    native.define_singleton_method("instant_signed", function!(instant_signed_now, 3))?;
    native.define_singleton_method(
        "instant_signed_duration_since",
        function!(instant_signed_duration_since, 2),
    )?;
    Ok(())
}
