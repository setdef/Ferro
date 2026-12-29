// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! How a Ruby object holds one of usage's three builders (usage-lib 7.6.0
//! `src/spec/builder.rs`). Their methods are the extension's.

use std::sync::{Mutex, PoisonError};

use magnus::{Error, Ruby};
use usage::{SpecArgBuilder, SpecCommandBuilder, SpecFlagBuilder};

use crate::raise::on;

/// Where a builder is: made, used up by `build`, or allocated by Ruby and
/// never made (`dup`'s copy before `initialize_copy`).
#[derive(Default)]
pub enum Slot<B> {
    #[default]
    Empty,
    Ready(B),
    Built,
}

/// A builder of usage's, as a Ruby object holds it.
pub struct Builder<B>(Mutex<Slot<B>>);

impl<B> Default for Builder<B> {
    fn default() -> Self {
        Self(Mutex::new(Slot::Empty))
    }
}

impl<B: Clone> Builder<B> {
    pub const fn ready(builder: B) -> Self {
        Self(Mutex::new(Slot::Ready(builder)))
    }

    /// The builder, taken out.
    ///
    /// # Errors
    ///
    /// `IOError` for one that `build` used up, and `TypeError` for one Ruby
    /// allocated and never made.
    pub fn take(&self, ruby: &Ruby, class: &str) -> Result<B, Error> {
        let taken = std::mem::take(&mut *self.0.lock().unwrap_or_else(PoisonError::into_inner));
        match taken {
            Slot::Ready(builder) => Ok(builder),
            other => {
                let error = Self::refusal(ruby, class, &other);
                self.put(other);
                Err(error)
            }
        }
    }

    /// A copy of the builder, which stays as it is.
    ///
    /// The lock is held throughout, so a thread or a Ractor that
    /// copies at the same time never finds the slot empty, as it would
    /// between a `take` and a `put`.
    ///
    /// # Errors
    ///
    /// As `take`'s.
    pub fn copy(&self, ruby: &Ruby, class: &str) -> Result<B, Error> {
        match &*self.0.lock().unwrap_or_else(PoisonError::into_inner) {
            Slot::Ready(builder) => Ok(builder.clone()),
            other => Err(Self::refusal(ruby, class, other)),
        }
    }

    pub fn refusal(ruby: &Ruby, class: &str, slot: &Slot<B>) -> Error {
        match slot {
            Slot::Built => Error::new(
                ruby.exception_io_error(),
                format!("{class} consumed by build"),
            ),
            _ => Error::new(
                ruby.exception_type_error(),
                format!("uninitialized {class}"),
            ),
        }
    }

    /// The builder `build` turns into a value. An unfrozen builder is taken,
    /// so `build` uses it up. A frozen one is copied and stays as it was,
    /// since a frozen object cannot record that it was used
    /// (`docs/contributors/design/translation.md`, the consumed-value row).
    ///
    /// # Errors
    ///
    /// As `take`'s.
    pub fn finish(&self, ruby: &Ruby, class: &str, frozen: bool) -> Result<B, Error> {
        if frozen {
            return self.copy(ruby, class);
        }
        let builder = self.take(ruby, class)?;
        self.put(Slot::Built);
        Ok(builder)
    }

    pub fn put(&self, slot: Slot<B>) {
        *self.0.lock().unwrap_or_else(PoisonError::into_inner) = slot;
    }

    /// Runs one of the builder's methods, under `catch_unwind`. A panic
    /// leaves the builder as it was.
    ///
    /// # Errors
    ///
    /// As `take`'s, and `Ferro::UsageLib::Error` for a panic.
    pub fn run(&self, ruby: &Ruby, class: &str, method: impl FnOnce(B) -> B) -> Result<(), Error> {
        let builder = self.take(ruby, class)?;
        let kept = builder.clone();
        match on(ruby, move || method(builder)) {
            Ok(next) => {
                self.put(Slot::Ready(next));
                Ok(())
            }
            Err(error) => {
                self.put(Slot::Ready(kept));
                Err(error)
            }
        }
    }
}

/// `Ferro::UsageLib::SpecFlagBuilder` (src/spec/builder.rs:47-514).
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecFlagBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RFlagBuilder(pub Builder<SpecFlagBuilder>);

impl RFlagBuilder {
    /// The class's full name.
    pub const CLASS: &'static str = "Ferro::UsageLib::SpecFlagBuilder";

    /// Runs one builder method. The caller refuses a frozen builder.
    ///
    /// # Errors
    ///
    /// As `Builder::run`'s.
    pub fn step(
        &self,
        ruby: &Ruby,
        method: impl FnOnce(SpecFlagBuilder) -> SpecFlagBuilder,
    ) -> Result<(), Error> {
        self.0.run(ruby, Self::CLASS, method)
    }
}

/// `Ferro::UsageLib::SpecArgBuilder` (src/spec/builder.rs:522-851).
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecArgBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RArgBuilder(pub Builder<SpecArgBuilder>);

impl RArgBuilder {
    /// The class's full name.
    pub const CLASS: &'static str = "Ferro::UsageLib::SpecArgBuilder";

    /// Runs one builder method. The caller refuses a frozen builder.
    ///
    /// # Errors
    ///
    /// As `Builder::run`'s.
    pub fn step(
        &self,
        ruby: &Ruby,
        method: impl FnOnce(SpecArgBuilder) -> SpecArgBuilder,
    ) -> Result<(), Error> {
        self.0.run(ruby, Self::CLASS, method)
    }
}

/// `Ferro::UsageLib::SpecCommandBuilder` (src/spec/builder.rs:859-1155).
#[derive(Default)]
#[magnus::wrap(
    class = "Ferro::UsageLib::SpecCommandBuilder",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct RCommandBuilder(pub Builder<SpecCommandBuilder>);

impl RCommandBuilder {
    /// The class's full name.
    pub const CLASS: &'static str = "Ferro::UsageLib::SpecCommandBuilder";

    /// Runs one builder method. The caller refuses a frozen builder.
    ///
    /// # Errors
    ///
    /// As `Builder::run`'s.
    pub fn step(
        &self,
        ruby: &Ruby,
        method: impl FnOnce(SpecCommandBuilder) -> SpecCommandBuilder,
    ) -> Result<(), Error> {
        self.0.run(ruby, Self::CLASS, method)
    }
}
