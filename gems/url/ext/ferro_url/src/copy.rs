// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The copy another Ractor gets of a native `Url` or `Parse`
//! (`gems/url/docs/contributors/design.md`, "Ractors").
//!
//! Ruby 4.0 copies an unshareable object for another Ractor with `clone`
//! (Ruby v4.0.9 `ractor.c`, `copy_enter`), which runs the Ruby class's
//! `initialize_copy`, and then the same for each instance variable of the
//! clone, so for the native value inside it, whose class needs an
//! `initialize_copy` of its own once it has an allocator. Ruby 4.1 calls no
//! `clone`: it copies a typed data object only through its Marshal hooks,
//! `_dump_data` on the sender's object and `_load_data` on one it allocates
//! for the receiver, and refuses one that has neither (Ruby v4.1.0-preview1
//! `ractor.c`, `courier_hook_of`, `courier_capture_hooked`, and
//! `rb_ractor_courier_materialize`). The `Ferro::Url::Url` a caller holds is
//! a plain Ruby object, whose instance variables Ruby copies itself, so
//! only the native values inside need the hooks. Each answers `_dump_data`
//! with a `Snapshot`, a frozen, shareable clone of the Rust value, which
//! Ruby hands to the receiver as it is, and `_load_data` clones it into the
//! new object, as `initialize_copy` does.
//!
//! Marshal calls the same hooks, and url has no format of its own for
//! these values, so a `Snapshot` refuses Marshal in the words Ruby used
//! before the hooks existed (`no _dump_data is defined for class ...`,
//! `marshal.c`, `w_object`), and `Marshal.load` cannot make a `Snapshot`,
//! which has no allocator.

use std::any::Any;

use ferro_magnus_dylib::magnus;
use magnus::{method, prelude::*, typed_data::Obj, Error, RClass, RModule, Ruby, TypedData, Value};

use crate::Raise;

use ferro_url_core::{cloned, Failure};

/// A native value Ruby copies for another Ractor through a `Snapshot`.
pub trait Copied: TypedData + Default + 'static {
    /// The Rust value a copy holds.
    type Value: Clone + Send + Sync + 'static;

    /// A clone of the value, taken under its lock.
    fn dump(&self) -> Result<Self::Value, Failure>;

    /// Replaces the value with `value`, under its lock.
    fn load(&self, value: Self::Value);
}

/// `Ferro::Url::Native::Snapshot`: a clone of one native value, never
/// changed once made, so frozen and shareable.
#[magnus::wrap(
    class = "Ferro::Url::Native::Snapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Snapshot {
    /// The name of the copied object's class, which its copy has.
    class: String,
    /// The clone.
    value: Box<dyn Any + Send + Sync>,
}

/// The name of `object`'s class, as Ruby's `Object#class` answers it.
fn class_name(object: Value) -> Result<String, Error> {
    Ok(object.funcall::<_, _, RClass>("class", ())?.to_string())
}

impl Snapshot {
    /// A frozen `Snapshot` of `value`, which `original` holds.
    fn wrap<V: Any + Send + Sync>(
        ruby: &Ruby,
        original: Value,
        value: V,
    ) -> Result<Obj<Self>, Error> {
        let class = class_name(original)?;
        let snapshot = ruby.obj_wrap(Self {
            class,
            value: Box::new(value),
        });
        snapshot.freeze();
        Ok(snapshot)
    }

    /// A clone of the value held, for `copy`, an object of the class the
    /// value was taken from, or `TypeError` for anything else. A panic in the
    /// value's `Clone` raises `Error`.
    fn value<V: Any + Clone>(&self, ruby: &Ruby, copy: Value) -> Result<V, Error> {
        let class = class_name(copy)?;
        match self.value.downcast_ref::<V>() {
            Some(value) if class == self.class => {
                cloned(value).map_err(|panic| panic.into_error(ruby))
            }
            _ => Err(Error::new(
                ruby.exception_type_error(),
                format!("a snapshot of {} cannot load into {class}", self.class),
            )),
        }
    }
}

/// `_dump_data`, which Ruby 4.1 calls to copy a native value for another
/// Ractor: a frozen, shareable `Snapshot` of it.
pub fn dump_data<T: Copied>(ruby: &Ruby, native: Obj<T>) -> Result<Obj<Snapshot>, Error> {
    let value = native.dump().map_err(|failure| failure.into_error(ruby))?;
    Snapshot::wrap(ruby, native.as_value(), value)
}

/// `_load_data`, which Ruby 4.1 calls on the copy it allocates: the value
/// `snapshot` holds, as `initialize_copy` copies it, refusing a frozen copy
/// and a snapshot of another class.
pub fn load_data<T: Copied>(ruby: &Ruby, copy: Obj<T>, snapshot: &Snapshot) -> Result<(), Error> {
    let value = snapshot.value(ruby, copy.as_value())?;
    copy.check_frozen()?;
    copy.load(value);
    Ok(())
}

/// `initialize_copy`, which `clone` and `dup` run on the object Ruby
/// allocated for the copy, and which Ruby 4.0 runs for another Ractor's
/// copy (`copy_enter`): the value `original` holds, refusing a frozen copy
/// as Ruby's own `initialize_copy` does (`rb_obj_init_copy`, `object.c`)
/// and an original of another class, in its words.
pub fn initialize_copy<T: Copied>(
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
    let value = original
        .dump()
        .map_err(|failure| failure.into_error(ruby))?;
    copy.load(value);
    Ok(())
}

/// `Snapshot#_dump_data`, which Marshal calls: `TypeError`, in Ruby's own
/// words for the class copied.
fn refuse_marshal(ruby: &Ruby, snapshot: &Snapshot) -> Result<Value, Error> {
    Err(Error::new(
        ruby.exception_type_error(),
        format!("no _dump_data is defined for class {}", snapshot.class),
    ))
}

/// Gives `$class`, which wraps a `$native`, an allocator, the
/// `initialize_copy` that Ruby 4.0's `clone` runs, and the two hooks Ruby
/// 4.1 copies its objects with for another Ractor. Ruby 4.0 never calls the
/// hooks for a Ractor, and Ruby 4.1 never calls `initialize_copy` for one,
/// so the Ruby tests drive each directly, on every Ruby. A macro,
/// since `method!` defines a function of its own, which cannot name a type
/// parameter of the one around it.
macro_rules! define_hooks {
    ($class:expr, $native:ty) => {{
        let class: magnus::RClass = $class;
        class.define_alloc_func::<$native>();
        class.define_private_method(
            "initialize_copy",
            magnus::method!($crate::copy::initialize_copy::<$native>, 1),
        )?;
        class.define_private_method(
            "_dump_data",
            magnus::method!($crate::copy::dump_data::<$native>, 0),
        )?;
        class.define_private_method(
            "_load_data",
            magnus::method!($crate::copy::load_data::<$native>, 1),
        )?;
    }};
}
pub(crate) use define_hooks;

/// Defines `Native::Snapshot`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("Snapshot", ruby.class_object())?;
    class.undef_default_alloc_func();
    class.define_private_method("_dump_data", method!(refuse_marshal, 0))?;
    Ok(())
}
