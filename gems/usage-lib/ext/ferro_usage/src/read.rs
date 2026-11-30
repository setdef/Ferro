// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT

//! The values of the spec model that the renderers and generators read:
//! each as the `Arc` its Ruby object holds now (`held.rs`). Every one of
//! them reads a spec, a command, a flag, or an argument through these, and
//! takes the `Arc` before any work, so a later write to the Ruby object
//! changes nothing a render has begun. Only the Markdown renderer reads a
//! command, a flag, or an argument alone, so those exist where it does.

use std::sync::Arc;

use magnus::{prelude::*, Error, Ruby, Value};
use usage::Spec;
#[cfg(feature = "markdown")]
use usage::{SpecArg, SpecCommand, SpecFlag};

#[cfg(feature = "markdown")]
use crate::model::{RArg, RCommand, RFlag};
use crate::spec::RSpec;

/// The spec `value` holds, or `TypeError`.
pub fn spec_of(ruby: &Ruby, value: Value) -> Result<Arc<Spec>, Error> {
    <&RSpec>::try_convert(value)?.0.get(ruby)
}

/// The command `value` holds, or `TypeError`.
#[cfg(feature = "markdown")]
pub fn command_of(ruby: &Ruby, value: Value) -> Result<Arc<SpecCommand>, Error> {
    <&RCommand>::try_convert(value)?.0.get(ruby)
}

/// The flag `value` holds, or `TypeError`.
#[cfg(feature = "markdown")]
pub fn flag_of(ruby: &Ruby, value: Value) -> Result<Arc<SpecFlag>, Error> {
    <&RFlag>::try_convert(value)?.0.get(ruby)
}

/// The argument `value` holds, or `TypeError`.
#[cfg(feature = "markdown")]
pub fn arg_of(ruby: &Ruby, value: Value) -> Result<Arc<SpecArg>, Error> {
    <&RArg>::try_convert(value)?.0.get(ruby)
}
