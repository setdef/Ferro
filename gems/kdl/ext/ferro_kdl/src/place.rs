// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Places in a `Tree`, and how a native object holds one
//! (`gems/kdl/docs/contributors/design.md`, "Readers" and "Changes").
//!
//! A reader answers its value's place in the tree it came from, a shared
//! `Arc` and a path, instead of a clone. A path is the index of a node in
//! each document on the way down, and the children of the node a path leads
//! to are the document at that path:
//!
//! - In a tree that holds a document, the document at `[]` is that
//!   document, and the node at `[i, j]` is node `j` of the children of node
//!   `i`.
//! - In a tree that holds a node, the node at `[]` is that node, and the
//!   document at `[]` is its children.
//!
//! An entry's place adds its index among the node's entries, or none for
//! the entry a tree holds.
//!
//! Nothing changes a tree that more than one place holds. A change runs on
//! the value of a tree its object holds alone, at the top: when the tree is
//! shared, or the object's place is inside it, the change first copies the
//! value at the place into a tree of its own (`Held::change`). So what a
//! reader answered keeps the value it read, and a print that runs without
//! the GVL, which holds the tree's `Arc` too, never sees a change.

use crate::base_error;
use crate::Raise;
use ferro_kdl_core::place::lent_message;
pub use ferro_kdl_core::place::{Fault, Held, Loan, Reach, Spot};
use kdl::{KdlDocument, KdlEntry, KdlNode};
use magnus::{method, prelude::*, typed_data::Obj, Error, RModule, Ruby, TypedData, Value};

/// The error for a place its tree does not have. The gem makes every path
/// from a tree that does not change, so no call raises it.
pub fn lost(ruby: &Ruby) -> Error {
    match base_error(ruby) {
        Ok(class) => Error::new(class, "ferro-kdl found no value at a place in its tree"),
        Err(error) => error,
    }
}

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

/// `Ferro::Kdl::Native::Snapshot`: the place a native object held when
/// Ruby 4.1 copied it for another Ractor. Nothing changes a tree that two
/// places hold (`Held::change`), so it is frozen and shareable, and Ruby
/// hands it to the receiver as it is. It names the class it was taken from,
/// which the copy must have.
#[magnus::wrap(
    class = "Ferro::Kdl::Native::Snapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Snapshot {
    class: &'static str,
    spot: Spot,
}

/// `initialize_copy`, which `dup` and `clone` run on the object Ruby
/// allocated for a copy, and which Ruby 4.0 runs for another Ractor's copy
/// of an unfrozen object: the copy holds the original's place, and the two
/// share its tree until either changes (`Held::change`). It refuses a
/// frozen copy and an original of another class, as Ruby's own
/// `initialize_copy` does, in its words (`rb_obj_init_copy`, `object.c`).
pub fn initialize_copy<T: Holder>(
    ruby: &Ruby,
    copy: Obj<T>,
    original: Obj<T>,
) -> Result<(), Error> {
    copy.check_frozen()?;
    if !copy.class().equal(original.class())? {
        return Err(Error::new(
            ruby.exception_type_error(),
            "initialize_copy should take same class object",
        ));
    }
    copy.held().set(original.held().spot(ruby)?);
    Ok(())
}

/// `_dump_data`, which Ruby 4.1 calls to copy an unfrozen native value for
/// another Ractor: a frozen, shareable `Snapshot` of its place.
pub fn dump_data<T: Holder>(ruby: &Ruby, native: Obj<T>) -> Result<Obj<Snapshot>, Error> {
    let snapshot = ruby.obj_wrap(Snapshot {
        class: T::CLASS,
        spot: native.held().spot(ruby)?,
    });
    snapshot.freeze();
    Ok(snapshot)
}

/// `_load_data`, which Ruby 4.1 calls on the copy it allocated for another
/// Ractor: the place `snapshot` holds, as `initialize_copy` copies it,
/// refusing a frozen copy and a snapshot of another class.
pub fn load_data<T: Holder>(ruby: &Ruby, copy: Obj<T>, snapshot: &Snapshot) -> Result<(), Error> {
    if snapshot.class != T::CLASS {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!(
                "a snapshot of {} cannot load into {}",
                snapshot.class,
                T::CLASS
            ),
        ));
    }
    copy.check_frozen()?;
    copy.held().set(snapshot.spot.clone());
    Ok(())
}

/// `Snapshot#_dump_data`, which `Marshal.dump` calls on the snapshot the
/// native value's hook answered: `TypeError`, in the words Ruby used for
/// the native class before it had the hook (`marshal.c`, `w_object`),
/// since kdl has no format of its own for a tree but its text.
fn refuse_marshal(ruby: &Ruby, snapshot: &Snapshot) -> Result<Value, Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        format!("no _dump_data is defined for class {}", snapshot.class),
    ))
}

/// Defines `Native::Snapshot`, which Ruby never allocates.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Snapshot", ruby.class_object())?;
    class.undef_default_alloc_func();
    class.define_private_method("_dump_data", method!(refuse_marshal, 0))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <Snapshot as TypedData>::class(ruby);
    Ok(())
}

/// Gives `$class`, which wraps a `$native`, an allocator, the
/// `initialize_copy` that `dup`, `clone`, and Ruby 4.0's copy for another
/// Ractor run, and the two hooks Ruby 4.1 copies an object with for another
/// Ractor. A macro, since `method!` defines a function of its own, which
/// cannot name a type parameter of the one around it.
macro_rules! define_copies {
    ($class:expr, $native:ty) => {{
        let class: magnus::RClass = $class;
        class.define_alloc_func::<$native>();
        class.define_private_method(
            "initialize_copy",
            magnus::method!($crate::place::initialize_copy::<$native>, 1),
        )?;
        class.define_private_method(
            "_dump_data",
            magnus::method!($crate::place::dump_data::<$native>, 0),
        )?;
        class.define_private_method(
            "_load_data",
            magnus::method!($crate::place::load_data::<$native>, 1),
        )?;
    }};
}

pub(crate) use define_copies;

/// The calls on `Held` that answer a fault as the Ruby exception for it.
pub trait HeldExt {
    /// The place, as it is now: a clone of the `Arc` and the path. A change
    /// never alters the tree a clone points to, so a reader, or a print
    /// that runs without the GVL, keeps reading the value it started with.
    fn spot(&self, ruby: &Ruby) -> Result<Spot, Error>;

    /// Runs `change` on the document this object holds.
    fn change_document<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlDocument) -> R + Send,
    ) -> Result<R, Error>;

    /// Runs `change` on the node this object holds.
    fn change_node<R: Send>(
        &self,
        ruby: &Ruby,
        reach: Reach,
        loan: Loan,
        change: impl FnOnce(&mut KdlNode) -> R + Send,
    ) -> Result<R, Error>;

    /// Runs `change` on the entry this object holds.
    fn change_entry<R: Send>(
        &self,
        ruby: &Ruby,
        loan: Loan,
        change: impl FnOnce(&mut KdlEntry) -> R + Send,
    ) -> Result<R, Error>;
}

impl HeldExt for Held {
    /// The place, as it is now: a clone of the `Arc` and the path. A change
    /// never alters the tree a clone points to, so a reader, or a print
    /// that runs without the GVL, keeps reading the value it started with.
    fn spot(&self, ruby: &Ruby) -> Result<Spot, Error> {
        self.place().map_err(|fault| fault.into_error(ruby))
    }

    /// Runs `change` on the document this object holds.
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

    /// Runs `change` on the node this object holds.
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

    /// Runs `change` on the entry this object holds.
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

impl Raise for Fault {
    /// The Ruby exception for this fault.
    fn into_error(self, ruby: &Ruby) -> Error {
        match self {
            Self::Panic(panic) => panic.into_error(ruby),
            Self::Lost => lost(ruby),
            Self::Uninitialized => {
                Error::new(ruby.exception_type_error(), "uninitialized ferro-kdl value")
            }
            Self::Lent(method) => Error::new(ruby.exception_runtime_error(), lent_message(&method)),
        }
    }
}
