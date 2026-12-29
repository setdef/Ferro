// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! How a native object holds a place in a tree
//! (`gems/kdl/docs/contributors/design.md`, "Readers" and "Changes"), with
//! each fault raised as the Ruby exception for it.

pub use ferro_kdl_core::place::{Fault, Held, Loan, Reach, Spot};
use kdl::{KdlDocument, KdlEntry, KdlNode};
use magnus::{Error, Ruby, TypedData};

use crate::raise::Raise;

/// A native class that holds a place: `Native::Document`, `Native::Node`,
/// or `Native::Entry`.
pub trait Holder: TypedData + Default + Sized {
    /// The class's full name.
    const CLASS: &'static str;

    /// The place the object holds.
    fn held(&self) -> &Held;

    /// An object that holds `spot`.
    fn holding(spot: Spot) -> Self;
}

/// The calls on `Held` that answer a fault as the Ruby exception for it.
pub trait HeldExt {
    /// The place, as it is now: a clone of the `Arc` and the path. A change
    /// never alters the tree a clone points to, so a reader, or a print
    /// that runs without the GVL, keeps reading the value it started with.
    ///
    /// # Errors
    ///
    /// `TypeError` for an object Ruby allocated and never gave a value.
    fn spot(&self, ruby: &Ruby) -> Result<Spot, Error>;

    /// Runs `change` on the document this object holds.
    ///
    /// # Errors
    ///
    /// The exception for the fault that kept `change` from running, or for
    /// its panic.
    fn change_document<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlDocument) -> R + Send,
    ) -> Result<R, Error>;

    /// Runs `change` on the node this object holds.
    ///
    /// # Errors
    ///
    /// As `change_document`'s.
    fn change_node<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlNode) -> R + Send,
    ) -> Result<R, Error>;

    /// Runs `change` on the entry this object holds.
    ///
    /// # Errors
    ///
    /// As `change_document`'s.
    fn change_entry<R: Send>(
        &self,
        ruby: &Ruby,
        loan: Loan,
        change: impl FnOnce(&mut KdlEntry) -> R + Send,
    ) -> Result<R, Error>;
}

impl HeldExt for Held {
    fn spot(&self, ruby: &Ruby) -> Result<Spot, Error> {
        self.place().map_err(|fault| fault.into_error(ruby))
    }

    fn change_document<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlDocument) -> R + Send,
    ) -> Result<R, Error> {
        self.document_changed(reach, loan, change)
            .map_err(|fault| fault.into_error(ruby))
    }

    fn change_node<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlNode) -> R + Send,
    ) -> Result<R, Error> {
        self.node_changed(reach, loan, change)
            .map_err(|fault| fault.into_error(ruby))
    }

    fn change_entry<R: Send>(
        &self,
        ruby: &Ruby,
        loan: Loan,
        change: impl FnOnce(&mut KdlEntry) -> R + Send,
    ) -> Result<R, Error> {
        self.entry_changed(loan, change)
            .map_err(|fault| fault.into_error(ruby))
    }
}
