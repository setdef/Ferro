// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! The copy another Ractor gets of a native `Parse`
//! (`gems/form_urlencoded/docs/contributors/design.md`, "Ractors").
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
//! `rb_ractor_courier_materialize`). The `Ferro::FormUrlencoded::Parse` a
//! caller holds is a plain Ruby object, whose instance variables Ruby copies
//! itself, so only the native values inside need the hooks. `_dump_data`
//! answers a `Snapshot`, a frozen, shareable clone of the iterator, which
//! Ruby hands to the receiver as it is, and `_load_data` clones it into the
//! new object, as `initialize_copy` does.
//!
//! Marshal calls the same hooks, and `form_urlencoded` has no format of its
//! own for an iterator, so a `Snapshot` refuses Marshal in the words Ruby used
//! before the hooks existed (`no _dump_data is defined for class ...`,
//! `marshal.c`, `w_object`), and `Marshal.load` cannot make a `Snapshot`,
//! which has no allocator.

use ferro_form_urlencoded_core::capture;
use ferro_form_urlencoded_core::iter::Owned;
use ferro_form_urlencoded_dylib::form_urlencoded::Parse;
use ferro_form_urlencoded_dylib::NativeParse;
use ferro_magnus_dylib::magnus;
use magnus::{method, prelude::*, typed_data::Obj, Error, RClass, RModule, Ruby, Value};

use crate::error_of;

/// `Ferro::FormUrlencoded::Native::Snapshot`: a clone of one native `Parse`,
/// never changed once made, so frozen and shareable.
#[magnus::wrap(
    class = "Ferro::FormUrlencoded::Native::Snapshot",
    free_immediately,
    size,
    frozen_shareable
)]
pub struct Snapshot {
    /// The name of the copied object's class, which its copy has.
    class: String,
    /// The clone.
    parse: Owned<Parse<'static>>,
}

/// The name of `object`'s class, as Ruby's `Object#class` answers it.
fn class_name(object: Value) -> Result<String, Error> {
    Ok(object.funcall::<_, _, RClass>("class", ())?.to_string())
}

/// A copy of the iterator `native` holds, taken under its lock.
fn iterator_of(ruby: &Ruby, native: &NativeParse) -> Result<Owned<Parse<'static>>, Error> {
    capture(|| native.lock().clone()).map_err(|panic| error_of(ruby, &panic))
}

/// `_dump_data`, which Ruby 4.1 calls to copy a native `Parse` for another
/// Ractor: a frozen, shareable `Snapshot` of it.
fn dump_data(ruby: &Ruby, native: Obj<NativeParse>) -> Result<Obj<Snapshot>, Error> {
    let parse = iterator_of(ruby, &native)?;
    let class = class_name(native.as_value())?;
    let snapshot = ruby.obj_wrap(Snapshot { class, parse });
    snapshot.freeze();
    Ok(snapshot)
}

/// `_load_data`, which Ruby 4.1 calls on the copy it allocates: the iterator
/// `snapshot` holds, refusing a frozen copy and a snapshot of another class.
fn load_data(ruby: &Ruby, copy: Obj<NativeParse>, snapshot: &Snapshot) -> Result<(), Error> {
    let class = class_name(copy.as_value())?;
    if class != snapshot.class {
        return Err(Error::new(
            ruby.exception_type_error(),
            format!("a snapshot of {} cannot load into {class}", snapshot.class),
        ));
    }
    let parse = capture(|| snapshot.parse.clone()).map_err(|panic| error_of(ruby, &panic))?;
    copy.check_frozen()?;
    *copy.lock() = parse;
    Ok(())
}

/// `initialize_copy`, which `clone` and `dup` run on the object Ruby
/// allocated for the copy, and which Ruby 4.0 runs for another Ractor's
/// copy (`copy_enter`): the iterator `original` holds, refusing a frozen copy
/// as Ruby's own `initialize_copy` does (`rb_obj_init_copy`, `object.c`)
/// and an original of another class, in its words.
fn initialize_copy(
    ruby: &Ruby,
    copy: Obj<NativeParse>,
    original: Obj<NativeParse>,
) -> Result<(), Error> {
    copy.check_frozen()?;
    if !copy.class().equal(original.class())? {
        return Err(Error::new(
            ruby.exception_type_error(),
            "initialize_copy should take same class object",
        ));
    }
    let parse = iterator_of(ruby, &original)?;
    *copy.lock() = parse;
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

/// Defines `Native::Snapshot`, and gives `Native::Parse` an allocator, the
/// `initialize_copy` that Ruby 4.0's `clone` runs, and the two hooks Ruby
/// 4.1 copies its objects with for another Ractor. Ruby 4.0 never calls the
/// hooks for a Ractor, and Ruby 4.1 never calls `initialize_copy` for one,
/// so the Ruby tests drive each directly, on every Ruby.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let snapshot = native.define_class("Snapshot", ruby.class_object())?;
    snapshot.undef_default_alloc_func();
    snapshot.define_private_method("_dump_data", method!(refuse_marshal, 0))?;

    let parse = native.define_class("Parse", ruby.class_object())?;
    parse.define_alloc_func::<NativeParse>();
    parse.define_private_method("initialize_copy", method!(initialize_copy, 1))?;
    parse.define_private_method("_dump_data", method!(dump_data, 0))?;
    parse.define_private_method("_load_data", method!(load_data, 1))?;
    Ok(())
}
