// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! `kdl::de` (kdl 6.7.1 `src/de.rs`) at Ruby's data: `from_str` (`:395`)
//! through the self-describing path, `deserialize_any`, or into a type
//! Ruby describes in serde's data model (`seed.rs`), and the crate's
//! `de::Error` (`:213-334`).
//!
//! kdl's deserializer recurses once for each level of the document, as its
//! parser does, so `from_str` runs on a thread with a large stack
//! (`stack.rs`), and with the GVL released, since a Ruby object may not be
//! made there. It deserializes into `Data`, a tree of Rust values that
//! stands for the Ruby values to be made, and the calling thread then
//! builds the Ruby values from it with a stack of its own rather than by
//! recursion, and takes the tree apart without recursion as it goes
//! (`gems/kdl/docs/contributors/design.md`, "Deserializing").

use crate::seed::{self, Described};
use crate::Raise;
use crate::{capture, gvl, stack, Panic};
use ferro_kdl_core::de::{
    dismantle, duplicate_field, invalid_length, missing_field, refused, unknown_field,
    unknown_variant, Data, Failure, Parsed,
};
use ferro_kdl_dylib::native::NativeDeError;
use ferro_kdl_dylib::parts::{de_error as described, error_of, Fields};
use kdl::de;
use magnus::rb_sys::{protect, AsRawId, AsRawValue, FromRawValue};
use magnus::{
    function, method, prelude::*, typed_data::Obj, Error, RArray, RModule, Ruby, Symbol,
    TryConvert, Value,
};
use serde::de::Unexpected;
use std::sync::Arc;
use std::vec;

/// How a container is made once its items are built.
enum Make {
    Array,
    Hash,
    Struct(usize),
    Variant(&'static str),
}

/// The containers being built, from the outermost in, with the items each
/// still has to build, which drop without recursion when a build stops
/// early.
struct Pending(Vec<(Make, vec::IntoIter<Data>)>);

impl Drop for Pending {
    fn drop(&mut self) {
        dismantle(self.0.drain(..).flat_map(|(_, items)| items).collect());
    }
}

/// The Ruby value `data` becomes, or the container it is, with its items.
fn scalar_or_container(ruby: &Ruby, data: Data) -> Result<Value, (Make, Vec<Data>)> {
    Ok(match data {
        Data::Null => ruby.qnil().as_value(),
        Data::Bool(value) => ruby.into_value(value),
        Data::Integer(value) => ruby.into_value(value),
        Data::Float(value) => ruby.into_value(value),
        Data::String(value) => ruby.str_new(&value).as_value(),
        Data::Symbol(name) => ruby.to_symbol(name).as_value(),
        Data::Array(items) => return Err((Make::Array, items)),
        Data::Hash(pairs) => {
            return Err((
                Make::Hash,
                pairs.into_iter().flat_map(<[Data; 2]>::from).collect(),
            ))
        }
        Data::Struct(class, values) => return Err((Make::Struct(class), values)),
        Data::Variant(name, held) => return Err((Make::Variant(name), vec![*held])),
    })
}

/// The container `make` stands for, from its items as built.
fn made(ruby: &Ruby, make: &Make, items: RArray, classes: RArray) -> Result<Value, Error> {
    Ok(match make {
        Make::Array => items.as_value(),
        Make::Hash => {
            let hash = ruby.hash_new();
            let mut pairs = items.into_iter();
            while let (Some(key), Some(value)) = (pairs.next(), pairs.next()) {
                hash.aset(key, value)?;
            }
            hash.as_value()
        }
        Make::Struct(class) => {
            let class: Value = classes.entry(isize::try_from(*class).unwrap_or(isize::MAX))?;
            new_from(ruby, class, items)?
        }
        Make::Variant(name) => {
            let hash = ruby.hash_new();
            hash.aset(ruby.to_symbol(name), items.entry::<Value>(0)?)?;
            hash.as_value()
        }
    })
}

/// `class.new(*items)`, through Ruby's `rb_apply` (`vm_eval.c`), which
/// copies the items to the machine stack, where the collector looks,
/// before `new` allocates. A Rust `Vec` of them is where it does not look,
/// and once the compiler lets `items` die, a collection in `new` frees
/// them. Registering `items` with the collector (`BoxValue`) instead edits
/// a list that Ruby 4.0 keeps for the whole VM without a lock
/// (`gc.c:3444-3488` at v4.0.9), which Ractors reading structs at once
/// corrupt.
fn new_from(ruby: &Ruby, class: Value, items: RArray) -> Result<Value, Error> {
    let new = ruby.intern("new").as_raw();
    let mut made = ruby.qnil().as_value();
    protect(|| {
        // SAFETY: `rb_apply` takes a live receiver, an ID, and a live Array,
        // which this frame holds as arguments, with the GVL, as magnus
        // guarantees for any `&Ruby`. It reads the Array's length and
        // copies its items to an `ALLOCA_N` buffer (or, for 256 or more, to
        // a hidden Array it guards) before it calls `new` (`vm_eval.c`,
        // `rb_apply`, at v4.0.9 and v4.1.0-preview1). `new` may raise, so it
        // runs under `protect` (magnus `src/rb_sys.rs:188-193`), where a
        // raise skips only this closure and magnus's adapter, which hold
        // `VALUE`s and nothing with a destructor. What it answers is a live
        // Ruby value, which `from_raw` keeps as one.
        #[allow(unsafe_code)]
        let answer =
            unsafe { Value::from_raw(rb_sys::rb_apply(class.as_raw(), new, items.as_raw())) };
        made = answer;
        answer.as_raw()
    })?;
    Ok(made)
}

/// Builds the Ruby value `parsed` stands for, without recursion. A
/// container is made once its items are built, since a struct's class takes
/// its values when it makes one, and the items built so far wait in Ruby
/// Arrays that `built` holds, which the garbage collector marks and
/// compaction updates. `classes` holds the Ruby classes of the described
/// structs, by the index a `Data::Struct` names.
fn build(ruby: &Ruby, parsed: Parsed, classes: RArray) -> Result<Value, Error> {
    let (make, items) = match scalar_or_container(ruby, parsed.take()) {
        Ok(value) => return Ok(value),
        Err(container) => container,
    };
    let built = ruby.ary_new();
    built.push(ruby.ary_new())?;
    let mut pending = Pending(vec![(make, items.into_iter())]);
    loop {
        let next = pending.0.last_mut().and_then(|(_, items)| items.next());
        let value = if let Some(item) = next {
            match scalar_or_container(ruby, item) {
                Ok(value) => value,
                Err((make, items)) => {
                    built.push(ruby.ary_new())?;
                    pending.0.push((make, items.into_iter()));
                    continue;
                }
            }
        } else {
            let Some((make, _)) = pending.0.pop() else {
                return Err(Error::new(ruby.exception_runtime_error(), "nothing built"));
            };
            let items: RArray = built.pop()?;
            let value = made(ruby, &make, items, classes)?;
            if pending.0.is_empty() {
                return Ok(value);
            }
            value
        };
        built.entry::<RArray>(-1)?.push(value)?;
    }
}

/// `de::from_str` (`src/de.rs:395`), deserializing any value: the Hash a
/// document becomes, or the error as `described` gives it.
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| refused(de::from_str::<Data>(&text).map(Parsed)))
    })?
    .and_then(|outcome| outcome)
    .map_err(|panic| panic.into_error(ruby))?;
    match outcome {
        Ok(parsed) => build(ruby, parsed, ruby.ary_new()),
        Err(Failure::Crate(error)) => described(ruby, error),
        Err(Failure::Deep(text)) => Err(Error::new(ruby.exception_arg_error(), text)),
    }
}

/// `de::from_str::<T>` (`src/de.rs:395`) for the type `nodes` describes
/// (`model.rs`): `[true, value]`, with each struct made of its class in
/// `classes`, or `[false, error]`, the error as `described` gives it, since
/// a value of the type may itself be an Array.
fn from_str_typed(
    ruby: &Ruby,
    nodes: RArray,
    classes: RArray,
    text: String,
) -> Result<Value, Error> {
    let model = Arc::new(crate::model::read(ruby, nodes)?);
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| {
            seed::described(model, || {
                refused(de::from_str::<Described>(&text).map(|Described(data)| Parsed(data)))
            })
        })
    })?
    .and_then(|outcome| outcome)
    .map_err(|panic| panic.into_error(ruby))?;
    let (read, value) = match outcome {
        Ok(parsed) => (true, build(ruby, parsed, classes)?),
        Err(Failure::Crate(error)) => (false, described(ruby, error)?),
        Err(Failure::Deep(text)) => return Err(Error::new(ruby.exception_arg_error(), text)),
    };
    Ok(ruby
        .ary_new_from_values(&[ruby.into_value(read), value])
        .as_value())
}

/// `From<KdlError> for de::Error` (`src/de.rs:321-334`), from the fields of
/// the `KdlError` Ruby holds.
fn error_from(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    let error = error_of(ruby, input, diagnostics)?;
    let converted =
        capture(|| de::Error::from(error)).map_err(|panic: Panic| panic.into_error(ruby))?;
    described(ruby, converted)
}

/// serde's `de::Error::custom` for kdl's error (`src/de.rs:315-319`), which
/// holds only the message.
fn error_custom(ruby: &Ruby, message: String) -> Result<Value, Error> {
    let error = capture(|| <de::Error as serde::de::Error>::custom(message))
        .map_err(|panic| panic.into_error(ruby))?;
    described(ruby, error)
}

/// Makes one of serde's constructors' errors as `described` gives it, with
/// any panic captured.
fn constructed(ruby: &Ruby, build: impl FnOnce() -> de::Error) -> Result<Value, Error> {
    let error = capture(build).map_err(|panic| panic.into_error(ruby))?;
    described(ruby, error)
}

fn error_missing_field(ruby: &Ruby, field: String) -> Result<Value, Error> {
    constructed(ruby, move || missing_field(&field))
}

fn error_duplicate_field(ruby: &Ruby, field: String) -> Result<Value, Error> {
    constructed(ruby, move || duplicate_field(&field))
}

fn error_unknown_field(ruby: &Ruby, field: String, expected: Vec<String>) -> Result<Value, Error> {
    constructed(ruby, move || unknown_field(&field, &expected))
}

fn error_unknown_variant(
    ruby: &Ruby,
    variant: String,
    expected: Vec<String>,
) -> Result<Value, Error> {
    constructed(ruby, move || unknown_variant(&variant, &expected))
}

fn error_invalid_length(ruby: &Ruby, len: usize, expected: String) -> Result<Value, Error> {
    constructed(ruby, move || invalid_length(len, &expected))
}

/// serde's `Unexpected` (`serde_core` 1.0.230 `src/de/mod.rs:338-399`), with
/// what it borrows owned, from the name of a variant and the value Ruby
/// gives for it, whose class `Arguments.unexpected` has checked.
enum Unexpectedly {
    Bool(bool),
    Unsigned(u64),
    Signed(i64),
    Float(f64),
    Char(char),
    Str(String),
    Bytes(Vec<u8>),
    Unit,
    Option,
    NewtypeStruct,
    Seq,
    Map,
    Enum,
    UnitVariant,
    NewtypeVariant,
    TupleVariant,
    StructVariant,
    Other(String),
}

impl Unexpectedly {
    /// The variant named `name`, holding `held` converted as its field's
    /// type takes it: magnus raises `RangeError` for an Integer outside
    /// `u64` or `i64`, and `TypeError` for a String that is not one
    /// character.
    fn new(ruby: &Ruby, name: Symbol, held: Value) -> Result<Self, Error> {
        Ok(match &*name.name()? {
            "Bool" => Self::Bool(bool::try_convert(held)?),
            "Unsigned" => Self::Unsigned(u64::try_convert(held)?),
            "Signed" => Self::Signed(i64::try_convert(held)?),
            "Float" => Self::Float(f64::try_convert(held)?),
            "Char" => Self::Char(char::try_convert(held)?),
            "Str" => Self::Str(String::try_convert(held)?),
            "Bytes" => Self::Bytes(Vec::try_convert(held)?),
            "Other" => Self::Other(String::try_convert(held)?),
            "Unit" => Self::Unit,
            "Option" => Self::Option,
            "NewtypeStruct" => Self::NewtypeStruct,
            "Seq" => Self::Seq,
            "Map" => Self::Map,
            "Enum" => Self::Enum,
            "UnitVariant" => Self::UnitVariant,
            "NewtypeVariant" => Self::NewtypeVariant,
            "TupleVariant" => Self::TupleVariant,
            "StructVariant" => Self::StructVariant,
            other => {
                return Err(Error::new(
                    ruby.exception_arg_error(),
                    format!("no variant {other} in serde's Unexpected"),
                ))
            }
        })
    }

    /// serde's value, borrowing what this one owns.
    fn unexpected(&self) -> Unexpected<'_> {
        match self {
            Self::Bool(value) => Unexpected::Bool(*value),
            Self::Unsigned(value) => Unexpected::Unsigned(*value),
            Self::Signed(value) => Unexpected::Signed(*value),
            Self::Float(value) => Unexpected::Float(*value),
            Self::Char(value) => Unexpected::Char(*value),
            Self::Str(value) => Unexpected::Str(value),
            Self::Bytes(value) => Unexpected::Bytes(value),
            Self::Unit => Unexpected::Unit,
            Self::Option => Unexpected::Option,
            Self::NewtypeStruct => Unexpected::NewtypeStruct,
            Self::Seq => Unexpected::Seq,
            Self::Map => Unexpected::Map,
            Self::Enum => Unexpected::Enum,
            Self::UnitVariant => Unexpected::UnitVariant,
            Self::NewtypeVariant => Unexpected::NewtypeVariant,
            Self::TupleVariant => Unexpected::TupleVariant,
            Self::StructVariant => Unexpected::StructVariant,
            Self::Other(value) => Unexpected::Other(value),
        }
    }
}

/// serde's own `invalid_type` (`serde_core` 1.0.230 `src/de/mod.rs:213-215`)
/// on kdl's error, with `Expected` for `&str` (`:499-503`). `Unexpected`
/// borrows for the call alone, so serde's method takes Ruby's text as it is
/// and formats it itself.
fn error_invalid_type(
    ruby: &Ruby,
    name: Symbol,
    held: Value,
    expected: String,
) -> Result<Value, Error> {
    let unexpected = Unexpectedly::new(ruby, name, held)?;
    constructed(ruby, move || {
        serde::de::Error::invalid_type(unexpected.unexpected(), &expected.as_str())
    })
}

/// serde's own `invalid_value` (`serde_core` 1.0.230 `src/de/mod.rs:231-233`)
/// on kdl's error, as `error_invalid_type` calls `invalid_type`.
fn error_invalid_value(
    ruby: &Ruby,
    name: Symbol,
    held: Value,
    expected: String,
) -> Result<Value, Error> {
    let unexpected = Unexpectedly::new(ruby, name, held)?;
    constructed(ruby, move || {
        serde::de::Error::invalid_value(unexpected.unexpected(), &expected.as_str())
    })
}

/// `Native::DeError#_dump_data`, which `Marshal.dump` calls for the
/// `De::Error` that holds one: the error's message. kdl gives no way to
/// build an error from its other fields (`src/de.rs:213-283`), which the
/// `De::Error` keeps for Ruby.
fn dump_error(native: &NativeDeError) -> Option<String> {
    native.0.get().map(ToString::to_string)
}

/// `Native::DeError#_load_data`, which `Marshal.load` calls on the object it
/// allocated: serde's `custom` error of the message, as `De::Error.new`
/// stands for.
fn load_error(
    ruby: &Ruby,
    native: Obj<NativeDeError>,
    message: Option<String>,
) -> Result<(), Error> {
    native.check_frozen()?;
    if let Some(message) = message {
        let error = capture(|| <de::Error as serde::de::Error>::custom(message))
            .map_err(|panic| panic.into_error(ruby))?;
        // An object that holds an error already keeps it.
        let _ = native.0.set(error);
    }
    Ok(())
}

/// Defines `Native::DeError` and the functions on `Native`.
pub fn define(ruby: &Ruby, native: RModule) -> Result<(), Error> {
    let class = native.define_class("DeError", ruby.class_object())?;
    class.define_alloc_func::<NativeDeError>();
    class.define_private_method("_dump_data", method!(dump_error, 0))?;
    class.define_private_method("_load_data", method!(load_error, 1))?;
    // Resolve magnus's lazy class lookup now, on the main Ractor, so no
    // Ractor races for it (gems/kdl/docs/contributors/design.md, "Ractors").
    let _ = <NativeDeError as magnus::TypedData>::class(ruby);
    native.define_singleton_method("de_from_str", function!(from_str, 1))?;
    native.define_singleton_method("de_from_str_typed", function!(from_str_typed, 3))?;
    native.define_singleton_method("de_error_from", function!(error_from, 2))?;
    native.define_singleton_method("de_error_custom", function!(error_custom, 1))?;
    native.define_singleton_method("de_error_missing_field", function!(error_missing_field, 1))?;
    native.define_singleton_method(
        "de_error_duplicate_field",
        function!(error_duplicate_field, 1),
    )?;
    native.define_singleton_method("de_error_unknown_field", function!(error_unknown_field, 2))?;
    native.define_singleton_method(
        "de_error_unknown_variant",
        function!(error_unknown_variant, 2),
    )?;
    native.define_singleton_method(
        "de_error_invalid_length",
        function!(error_invalid_length, 2),
    )?;
    native.define_singleton_method("de_error_invalid_type", function!(error_invalid_type, 3))?;
    native.define_singleton_method("de_error_invalid_value", function!(error_invalid_value, 3))
}
