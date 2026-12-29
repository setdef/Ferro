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

pub use crate::native::NativeSnapshot as Snapshot;
pub use ferro_kdl_dylib::place::{HeldExt, Holder, Loan, Reach, Spot};
pub use ferro_kdl_dylib::raise::lost;
use magnus::{method, prelude::*, typed_data::Obj, Error, RModule, Ruby, TypedData, Value};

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
