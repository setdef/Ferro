// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's `unit` module, which is time-core 0.1.9's (`src/unit.rs`,
//! re-exported at time 0.3.55 `src/lib.rs:139`;
//! `gems/time/docs/contributors/design.md`, "Units").
//!
//! Ruby holds the units and `Unit`'s variants as frozen values and passes
//! their names here; each function names time-core's own types and calls
//! its own `per`, `per_t`, `PartialEq`, and `PartialOrd` for them.

use magnus::{function, prelude::*, Error, RModule, Ruby, Symbol};

use crate::guarded;
pub use ferro_time_core::unit::*;

/// `small::per(large)` (`src/unit.rs:38-56`).
fn unit_per(ruby: &Ruby, small: Symbol, large: Symbol) -> Result<u64, Error> {
    let (small, large) = (small.name()?, large.name()?);
    guarded(ruby, || Ok(per_or_refuse(&small, &large)?.default))
}

/// `small::per_t::<u128>(large)` (`src/unit.rs:58-71`).
fn unit_per_integer(ruby: &Ruby, small: Symbol, large: Symbol) -> Result<u128, Error> {
    let (small, large) = (small.name()?, large.name()?);
    guarded(ruby, || Ok(per_or_refuse(&small, &large)?.integer))
}

/// `small::per_t::<f64>(large)` (`src/unit.rs:58-71`).
fn unit_per_float(ruby: &Ruby, small: Symbol, large: Symbol) -> Result<f64, Error> {
    let (small, large) = (small.name()?, large.name()?);
    guarded(ruby, || Ok(per_or_refuse(&small, &large)?.float))
}

/// `<=>` between two units or variants, as time-core's `PartialOrd`
/// answers it.
fn unit_cmp(
    ruby: &Ruby,
    left_variant: bool,
    left: u8,
    right_variant: bool,
    right: u8,
) -> Result<Option<i8>, Error> {
    guarded(ruby, || {
        let (_, ordering) = compare(side(left_variant, left)?, side(right_variant, right)?);
        Ok(ordering.map(|ordering| ordering as i8))
    })
}

/// Defines the unit functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("unit_n", function!(unit_n, 1))?;
    native.define_singleton_method("unit_per", function!(unit_per, 2))?;
    native.define_singleton_method("unit_per_integer", function!(unit_per_integer, 2))?;
    native.define_singleton_method("unit_per_float", function!(unit_per_float, 2))?;
    native.define_singleton_method("unit_cmp", function!(unit_cmp, 4))?;
    Ok(())
}
