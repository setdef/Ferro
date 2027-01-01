// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! The numbers and texts the gem's Ruby asks tao's types for. The tagged
//! Arrays that events and control flows cross as are the library's
//! (`ferro_tao_dylib`'s `raw.rs`).

use std::time::Instant;

use ferro_tao_core::raw::line_delta_debug;
use ferro_tao_dylib::raw::control_flow_from;
use magnus::{prelude::*, Error, Ruby, Value};

/// `Native.f32`: `value` rounded to an `f32`, as magnus converts a Float
/// to one (magnus 0.10.0 `src/try_convert.rs:181-186`), and widened back.
const fn f32_of(value: f32) -> f32 {
    value
}

/// `Native.u16`: `value` as a `u16`, converted by magnus, which raises
/// `RangeError` outside it: `MouseButton::Other`'s field (tao 0.38.0
/// `src/event.rs:998-1003`).
const fn u16_of(value: u16) -> u16 {
    value
}

/// `Native.control_flow_debug`: tao's `Debug` text of a `ControlFlow`.
fn control_flow_debug(ruby: &Ruby, value: Value) -> Result<String, Error> {
    Ok(format!(
        "{:?}",
        control_flow_from(ruby, value, Instant::now())?
    ))
}

/// Defines the native functions over tagged Arrays.
pub fn define(native: magnus::RModule) -> Result<(), Error> {
    native.define_singleton_method(
        "control_flow_debug",
        magnus::function!(control_flow_debug, 1),
    )?;
    native.define_singleton_method("f32", magnus::function!(f32_of, 1))?;
    native.define_singleton_method("u16", magnus::function!(u16_of, 1))?;
    native.define_singleton_method("line_delta_debug", magnus::function!(line_delta_debug, 2))?;
    Ok(())
}
