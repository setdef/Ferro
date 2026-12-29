// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `usage::Spec`, as a Ruby object holds it.

use magnus::{Error, Ruby, Value};
use usage::Spec;

use crate::from_ruby::FromRuby;
use crate::held::{cloned, Held, Named};
use crate::native::{value_of, Wraps};
use crate::to_ruby::{frozen, ToRuby};

/// `Ferro::UsageLib::Spec`, holding a `usage::Spec`
/// (`gems/usage_lib/docs/contributors/design.md`, "Owned values"; `held.rs`). A
/// frozen one is shareable, and its writers raise `FrozenError`.
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::Spec",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RSpec(pub Held<Spec>);

impl Named for Spec {
    const CLASS: &'static str = "Ferro::UsageLib::Spec";
}

impl Wraps for RSpec {
    type Value = Spec;

    fn held(&self) -> &Held<Spec> {
        &self.0
    }

    fn wrap(value: Held<Spec>) -> Self {
        Self(value)
    }
}

impl FromRuby for Spec {
    fn from_ruby(ruby: &Ruby, value: Value) -> Result<Self, Error> {
        value_of::<RSpec>(ruby, value)
    }
}

impl ToRuby for Spec {
    fn to_ruby(&self, ruby: &Ruby) -> Result<Value, Error> {
        Ok(frozen(ruby, RSpec(Held::new(cloned(ruby, self)?))))
    }
}
