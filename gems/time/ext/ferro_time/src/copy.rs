// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The copy another Ractor gets of a mutable value, `Parsed` or an
//! iterator.
//!
//! Ruby 4.0 copies an unshareable object for another Ractor with `clone`,
//! which runs `initialize_copy` (Ruby v4.0.9 `ractor.c`, `copy_enter`).
//! Ruby 4.1 calls no `clone`: it copies a typed data object only through
//! its Marshal hooks, `_dump_data` on the sender's object and `_load_data`
//! on one it allocates for the receiver, and refuses one that has neither
//! (Ruby v4.1.0-preview1 `ractor.c`, `courier_hook_of`,
//! `courier_capture_hooked`, and `rb_ractor_courier_materialize`). So each
//! mutable class defines the two, privately: `Parsed`, each native object
//! an iterator holds, and, in Ruby, each iterator, an `Enumerator` that
//! Ruby 4.1 copies through its hooks and then copies its instance
//! variables. `_dump_data` answers a `Snapshot`, a frozen, shareable clone
//! of the value, which Ruby hands to the receiver as it is, since it is
//! shareable, and `_load_data` clones it into the new object, as
//! `initialize_copy` does. A snapshot holds Rust's value rather than
//! what the public API reads of it, since time keeps the iterators' fields
//! private and a `DateIter` that `nth` ran past its end has a state no
//! constructor makes.
//!
//! Marshal calls the same hooks, and time has no format of its own for
//! these values, so a `Snapshot` refuses Marshal in the words Ruby used
//! before the hooks existed (`no _dump_data is defined for class ...`,
//! `marshal.c`, `w_object`), and `Marshal.load` cannot make a `Snapshot`,
//! which has no allocator.

use std::any::Any;

use magnus::{method, prelude::*, typed_data::Obj, Error, RClass, RModule, Ruby, Value};

use crate::frozen;

/// `Ferro::Time::Native::Snapshot`: a clone of one mutable value, never
/// changed once made, so frozen and shareable.
#[magnus::wrap(
    class = "Ferro::Time::Native::Snapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Snapshot {
    /// The name of the copied object's class, the only class whose
    /// objects it loads into.
    class: String,
    /// The clone.
    value: Box<dyn Any + Send + Sync>,
}

/// The name of `object`'s class, as Ruby's `Object#class` answers it,
/// without a singleton class.
fn class_name(object: Value) -> Result<String, Error> {
    Ok(object.funcall::<_, _, RClass>("class", ())?.to_string())
}

impl Snapshot {
    /// A frozen `Snapshot` of `value`, which `original` holds.
    pub fn wrap<T: Any + Send + Sync>(
        ruby: &Ruby,
        original: Value,
        value: T,
    ) -> Result<Obj<Self>, Error> {
        let class = class_name(original)?;
        Ok(frozen(
            ruby,
            Self {
                class,
                value: Box::new(value),
            },
        ))
    }

    /// A clone of the value held, for `copy`, an object of the class the
    /// value was taken from, or `TypeError` for an object of another.
    pub fn value<T: Any + Clone>(&self, ruby: &Ruby, copy: Value) -> Result<T, Error> {
        let class = class_name(copy)?;
        match self.value.downcast_ref::<T>() {
            Some(value) if class == self.class => Ok(value.clone()),
            _ => Err(Error::new(
                ruby.exception_type_error(),
                format!("a snapshot of {} cannot load into {class}", self.class),
            )),
        }
    }
}

/// `Snapshot#_dump_data`, which Marshal calls: `TypeError`, in Ruby's own
/// words for the class copied.
fn refuse_marshal(ruby: &Ruby, snapshot: &Snapshot) -> Result<Value, Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        format!("no _dump_data is defined for class {}", snapshot.class),
    ))
}

/// Defines `Native::Snapshot`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Snapshot", ruby.class_object())?;
    class.undef_default_alloc_func();
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no Ractor
    // races for it (docs/contributors/design/translation.md,
    // "Ractors").
    let _ = <Snapshot as magnus::TypedData>::class(ruby);
    class.define_private_method("_dump_data", method!(refuse_marshal, 0))?;
    Ok(())
}
