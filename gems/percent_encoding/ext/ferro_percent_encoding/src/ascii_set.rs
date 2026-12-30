// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! percent-encoding's `AsciiSet` (`src/ascii_set.rs:27-100`), and the sets
//! the crate defines, `AsciiSet::EMPTY`, `CONTROLS`, and
//! `NON_ALPHANUMERIC` (`src/ascii_set.rs:40-42`, `:107-114`, `:137-170`).
//!
//! The Ruby `Ferro::PercentEncoding::AsciiSet` is the wrapped type
//! itself, `NativeAsciiSet`, which percent-encoding's shared library
//! defines, so that every Ferro gem's extension takes the sets this one
//! makes. No method of the crate's changes a set, so each object is frozen
//! as it is made, and shareable between Ractors. The crate's type has no
//! `Clone`, so a copy of one, which a function here needs to own a set, is
//! made as the crate makes a new set, by `union` with `EMPTY`.

use ferro_magnus_dylib::magnus::{
    function, prelude::*, typed_data::Obj, Error, RClass, RModule, Ruby, TypedData,
};
use ferro_percent_encoding_dylib::percent_encoding::{AsciiSet, CONTROLS, NON_ALPHANUMERIC};
pub use ferro_percent_encoding_dylib::NativeAsciiSet;

use crate::guarded;

/// The number of bytes an `AsciiSet` holds: the ASCII range
/// (`src/ascii_set.rs:34`).
const ASCII_RANGE_LEN: u8 = 0x80;

/// The number of bytes each of an `AsciiSet`'s four `u32` chunks holds
/// (`src/ascii_set.rs:32-36`).
const BITS_PER_CHUNK: u8 = 32;

/// A copy of `set`, made as the crate makes a new set: the union with the
/// empty set has the same bytes.
pub const fn copy(set: &AsciiSet) -> AsciiSet {
    set.union(AsciiSet::EMPTY)
}

/// `set` as a new, frozen Ruby `AsciiSet`.
fn frozen(ruby: &Ruby, set: AsciiSet) -> Obj<NativeAsciiSet> {
    let object = ruby.obj_wrap(NativeAsciiSet::new(set));
    object.freeze();
    object
}

/// What Rust's bounds check panics with when `AsciiSet::add` or `remove`
/// reads the chunk of a byte past the ASCII range (`src/ascii_set.rs:56-66`):
/// core's text for an index out of bounds, with the four chunks' length
/// and the chunk's index. `None` for a byte in the range, which panics
/// nowhere.
pub fn out_of_range(byte: u8) -> Option<String> {
    (byte >= ASCII_RANGE_LEN).then(|| {
        format!(
            "index out of bounds: the len is {} but the index is {}",
            ASCII_RANGE_LEN / BITS_PER_CHUNK,
            byte / BITS_PER_CHUNK
        )
    })
}

/// `IndexError` for a byte `add` or `remove` would panic on, refused before
/// the call (`docs/contributors/design/translation.md`, the error rule: a
/// panic for an index the receiver lacks).
fn refuse(ruby: &Ruby, byte: u8) -> Result<(), Error> {
    out_of_range(byte).map_or(Ok(()), |message| {
        Err(Error::new(ruby.exception_index_error(), message))
    })
}

/// `Native.ascii_set_add`: `AsciiSet::add` (`src/ascii_set.rs:56-60`).
fn add(ruby: &Ruby, set: &NativeAsciiSet, byte: u8) -> Result<Obj<NativeAsciiSet>, Error> {
    refuse(ruby, byte)?;
    Ok(frozen(ruby, guarded(ruby, || set.set().add(byte))?))
}

/// `Native.ascii_set_remove`: `AsciiSet::remove` (`src/ascii_set.rs:62-66`).
fn remove(ruby: &Ruby, set: &NativeAsciiSet, byte: u8) -> Result<Obj<NativeAsciiSet>, Error> {
    refuse(ruby, byte)?;
    Ok(frozen(ruby, guarded(ruby, || set.set().remove(byte))?))
}

/// `Native.ascii_set_union`: `AsciiSet::union` (`src/ascii_set.rs:68-77`),
/// which `ops::Add` calls too (`:86-92`). The crate takes `other` by value,
/// and a Ruby set is never used up, so it takes a copy.
fn union(
    ruby: &Ruby,
    set: &NativeAsciiSet,
    other: &NativeAsciiSet,
) -> Result<Obj<NativeAsciiSet>, Error> {
    Ok(frozen(
        ruby,
        guarded(ruby, || set.set().union(copy(other.set())))?,
    ))
}

/// `Native.ascii_set_add_op`: `ops::Add for AsciiSet`
/// (`src/ascii_set.rs:86-92`), which takes both sets by value.
fn add_op(
    ruby: &Ruby,
    set: &NativeAsciiSet,
    other: &NativeAsciiSet,
) -> Result<Obj<NativeAsciiSet>, Error> {
    Ok(frozen(
        ruby,
        guarded(ruby, || copy(set.set()) + copy(other.set()))?,
    ))
}

/// `Native.ascii_set_complement`: `AsciiSet::complement`
/// (`src/ascii_set.rs:79-83`).
fn complement(ruby: &Ruby, set: &NativeAsciiSet) -> Result<Obj<NativeAsciiSet>, Error> {
    Ok(frozen(ruby, guarded(ruby, || set.set().complement())?))
}

/// `Native.ascii_set_not`: `ops::Not for AsciiSet`
/// (`src/ascii_set.rs:94-100`), which takes the set by value.
fn not(ruby: &Ruby, set: &NativeAsciiSet) -> Result<Obj<NativeAsciiSet>, Error> {
    Ok(frozen(ruby, guarded(ruby, || !copy(set.set()))?))
}

/// `Native.ascii_set_equal`: `AsciiSet`'s derived `PartialEq`
/// (`src/ascii_set.rs:27`).
fn equal(ruby: &Ruby, set: &NativeAsciiSet, other: &NativeAsciiSet) -> Result<bool, Error> {
    guarded(ruby, || set.set() == other.set())
}

/// `Native.ascii_set_debug`: `AsciiSet`'s derived `Debug`
/// (`src/ascii_set.rs:27`), formatted by Rust.
fn debug(ruby: &Ruby, set: &NativeAsciiSet) -> Result<String, Error> {
    guarded(ruby, || format!("{:?}", set.set()))
}

/// Defines `AsciiSet`, its constant `EMPTY`, the gem's constants
/// `CONTROLS` and `NON_ALPHANUMERIC`, and the functions on `native`.
pub fn define(ruby: &Ruby, gem: RModule, native: RModule) -> Result<(), Error> {
    // Ruby allocates no set itself: the functions here make them, frozen.
    let class: RClass = gem.define_class("AsciiSet", ruby.class_object())?;
    class.undef_default_alloc_func();
    class.const_set("EMPTY", frozen(ruby, AsciiSet::EMPTY))?;
    gem.const_set("CONTROLS", frozen(ruby, copy(CONTROLS)))?;
    gem.const_set("NON_ALPHANUMERIC", frozen(ruby, copy(NON_ALPHANUMERIC)))?;
    let _ = NativeAsciiSet::class(ruby);

    native.define_singleton_method("ascii_set_add", function!(add, 2))?;
    native.define_singleton_method("ascii_set_remove", function!(remove, 2))?;
    native.define_singleton_method("ascii_set_union", function!(union, 2))?;
    native.define_singleton_method("ascii_set_add_op", function!(add_op, 2))?;
    native.define_singleton_method("ascii_set_complement", function!(complement, 1))?;
    native.define_singleton_method("ascii_set_not", function!(not, 1))?;
    native.define_singleton_method("ascii_set_equal", function!(equal, 2))?;
    native.define_singleton_method("ascii_set_debug", function!(debug, 1))?;
    Ok(())
}

/// Test hooks (`lib.rs`, `define_test_hooks`).
#[cfg(feature = "test-hooks")]
pub mod hooks {
    use ferro_magnus_dylib::magnus::{Error, Ruby};
    use ferro_percent_encoding_dylib::percent_encoding::AsciiSet;

    use crate::{capture, guarded};

    /// `Native.ascii_set_panic(add, byte)`: the message the crate's own
    /// `AsciiSet::add` (where `add`) or `remove` panics with for `byte`, called on the empty set with no check
    /// first, or `nil` where it doesn't panic. A test compares it with
    /// what the gem refuses such a byte with, so a release of the crate or
    /// of Rust that panics otherwise fails it.
    pub fn panic(add: bool, byte: u8) -> Option<String> {
        let result = if add {
            capture(|| AsciiSet::EMPTY.add(byte))
        } else {
            capture(|| AsciiSet::EMPTY.remove(byte))
        };
        result.err().map(|panic| panic.0)
    }

    /// `Native.ascii_set_add_unrefused(byte)`: the crate's `AsciiSet::add`
    /// on the empty set with no refusal first, under the guard every call
    /// into the crate runs under, so that a test sees what a panic the gem
    /// doesn't refuse raises.
    pub fn add_unrefused(ruby: &Ruby, byte: u8) -> Result<(), Error> {
        guarded(ruby, || {
            let _ = AsciiSet::EMPTY.add(byte);
        })
    }
}
