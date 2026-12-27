// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! `kdl::se` (kdl 6.7.1 `src/se.rs`) at Ruby's data: `to_string` (`:81`),
//! `to_document` (`:90`), and the crate's `se::Error` (`:42-62`).
//!
//! kdl's serializer recurses once for each level of the value, and its
//! `Display` once for each level of the document it makes, so both run on a
//! thread with a large stack when the value is deep (`stack.rs`), and with
//! the GVL released, since a Ruby object may not be read there. Ruby walks
//! the value first, on the calling thread, with a stack of its own and a
//! check for a cycle, into a flat list of tokens (`Tokens`,
//! `lib/ferro/kdl/internal/tokens.rb`). This module reads the tokens into
//! `Data`, a tree of Rust values that implements `Serialize` as the Ruby
//! value it stands for, in a loop, and the tree takes itself apart without
//! recursion wherever it drops (`gems/kdl/docs/contributors/design.md`,
//! "Serializing").

use crate::document::Document;
use crate::model::{Model, Ty, Variant};
use crate::place::{Holder, Spot};
use crate::print::{self, Refused};
use crate::stack::{self, Root, Tree};
use crate::Raise;
use crate::{capture, gvl, Panic};
use ferro_kdl_core::se::dismantle;
use ferro_kdl_core::se::{Data, Read};
use kdl::se;
use magnus::{
    function, prelude::*, Error, Float, Integer, RArray, RModule, Ruby, Symbol, TryConvert, Value,
};

/// The type of a value still to read: Ruby's data, which its tokens
/// describe, or a type of the model.
#[derive(Clone, Copy)]
enum Want {
    Any,
    Ty(usize),
}

/// How a container is made once its items are read.
enum Make {
    Array,
    Hash,
    Some,
    Newtype(&'static str),
    Tuple,
    TupleStruct(&'static str),
    Struct(&'static str, &'static [&'static str]),
    NewtypeVariant(&'static str, u32, &'static str),
    TupleVariant(&'static str, u32, &'static str),
    StructVariant(&'static str, u32, &'static str, &'static [&'static str]),
}

/// A container whose items are still being read: what it is, the types of
/// the items it still takes, and the values read so far, a key and its
/// value in turn for a Hash.
struct Open {
    make: Make,
    wants: std::vec::IntoIter<Want>,
    items: Vec<Data>,
}

impl Open {
    fn new(make: Make, wants: Vec<Want>) -> Self {
        Self {
            make,
            items: Vec::with_capacity(wants.len()),
            wants: wants.into_iter(),
        }
    }

    /// The container, once every item is read.
    fn close(self) -> Data {
        let mut items = self.items.into_iter();
        let mut one = || Box::new(items.next().unwrap_or(Data::Null));
        match self.make {
            Make::Array => Data::Array(items.collect()),
            Make::Tuple => Data::Tuple(items.collect()),
            Make::TupleStruct(name) => Data::TupleStruct(name, items.collect()),
            Make::TupleVariant(name, index, variant) => {
                Data::TupleVariant(name, index, variant, items.collect())
            }
            Make::Some => Data::Some(one()),
            Make::Newtype(name) => Data::NewtypeStruct(name, one()),
            Make::NewtypeVariant(name, index, variant) => {
                Data::NewtypeVariant(name, index, variant, one())
            }
            Make::Hash => {
                let mut pairs = Vec::with_capacity(items.len() / 2);
                while let (Some(key), Some(value)) = (items.next(), items.next()) {
                    pairs.push((key, value));
                }
                Data::Hash(pairs)
            }
            Make::Struct(name, fields) => {
                Data::Struct(name, fields.iter().copied().zip(items).collect())
            }
            Make::StructVariant(name, index, variant, fields) => Data::StructVariant(
                name,
                index,
                variant,
                fields.iter().copied().zip(items).collect(),
            ),
        }
    }
}

/// The containers being read, from the outermost in, which drop without
/// recursion when a read stops early.
struct Opened(Vec<Open>);

impl Drop for Opened {
    fn drop(&mut self) {
        dismantle(self.0.drain(..).flat_map(|open| open.items).collect());
    }
}

/// The tokens `Tokens` writes, read in order.
struct Tokens {
    tokens: RArray,
    next: isize,
}

impl Tokens {
    fn value(&mut self) -> Result<Value, Error> {
        let value = self.tokens.entry(self.next)?;
        self.next = self.next.saturating_add(1);
        Ok(value)
    }

    fn take<T: TryConvert>(&mut self) -> Result<T, Error> {
        T::try_convert(self.value()?)
    }
}

/// What a value is: a scalar, read whole, or a container whose items follow.
enum Step {
    Done(Data),
    Open(Open),
}

/// Reads one value of Ruby's data. `Tokens` writes a Symbol, `:hash` or
/// `:array`, and the container's size before its items, and each scalar as
/// it is.
fn untyped(ruby: &Ruby, tokens: &mut Tokens) -> Result<Step, Error> {
    let value = tokens.value()?;
    if let Some(symbol) = Symbol::from_value(value) {
        let count: usize = tokens.take()?;
        return Ok(Step::Open(match &*symbol.name()? {
            "hash" => Open::new(Make::Hash, vec![Want::Any; count * 2]),
            _ => Open::new(Make::Array, vec![Want::Any; count]),
        }));
    }
    scalar(ruby, value).map(Step::Done)
}

/// The scalar `value` stands for. `Tokens` lets only `nil`, `true`,
/// `false`, an Integer, a Float, and a String through.
fn scalar(ruby: &Ruby, value: Value) -> Result<Data, Error> {
    if value.is_nil() {
        return Ok(Data::Null);
    }
    if value.is_kind_of(ruby.class_true_class()) {
        return Ok(Data::Bool(true));
    }
    if value.is_kind_of(ruby.class_false_class()) {
        return Ok(Data::Bool(false));
    }
    if let Some(integer) = Integer::from_value(value) {
        return integer_data(integer);
    }
    if let Some(float) = Float::from_value(value) {
        return Ok(Data::Float(float.to_f64()));
    }
    Ok(Data::String(String::try_convert(value)?))
}

/// The narrowest of serde's integers that holds `integer`. One past
/// `u128` or below `i128::MIN` has no Rust type, and magnus refuses it
/// with `RangeError`, from `to_u128` above and `to_i128` below.
fn integer_data(integer: Integer) -> Result<Data, Error> {
    if let Ok(value) = integer.to_i64() {
        return Ok(Data::I64(value));
    }
    if let Ok(value) = integer.to_u64() {
        return Ok(Data::U64(value));
    }
    match integer.to_i128() {
        Ok(value) => Ok(Data::I128(value)),
        Err(below) => {
            if integer.funcall::<_, _, bool>("negative?", ())? {
                Err(below)
            } else {
                integer.to_u128().map(Data::U128)
            }
        }
    }
}

/// The types of `items`, as wants.
fn wants(items: &[usize]) -> Vec<Want> {
    items.iter().map(|item| Want::Ty(*item)).collect()
}

/// Reads one value of the model's type `ty`. Ruby has checked its class
/// against the type (`Tokens.typed`), and magnus converts each number to
/// the type's width, raising `RangeError` for one it cannot hold.
fn typed(ruby: &Ruby, model: &Model, ty: usize, tokens: &mut Tokens) -> Result<Step, Error> {
    Ok(Step::Done(match model.ty(ty) {
        Ty::Any => return untyped(ruby, tokens),
        Ty::Bool => Data::Bool(tokens.take()?),
        Ty::I8 => Data::I8(tokens.take()?),
        Ty::I16 => Data::I16(tokens.take()?),
        Ty::I32 => Data::I32(tokens.take()?),
        Ty::I64 => Data::I64(tokens.take()?),
        Ty::I128 => Data::I128(tokens.take()?),
        Ty::U8 => Data::U8(tokens.take()?),
        Ty::U16 => Data::U16(tokens.take()?),
        Ty::U32 => Data::U32(tokens.take()?),
        Ty::U64 => Data::U64(tokens.take()?),
        Ty::U128 => Data::U128(tokens.take()?),
        Ty::F32 => Data::F32(tokens.take()?),
        Ty::F64 => Data::Float(tokens.take()?),
        Ty::Char => Data::Char(tokens.take()?),
        Ty::String => Data::String(tokens.take()?),
        Ty::Bytes => Data::Bytes(tokens.take()?),
        Ty::Unit | Ty::IgnoredAny => Data::Unit,
        Ty::UnitStruct { name, .. } => Data::UnitStruct(name),
        Ty::Option(inner) => {
            if !tokens.take::<bool>()? {
                return Ok(Step::Done(Data::Null));
            }
            return Ok(Step::Open(Open::new(Make::Some, vec![Want::Ty(*inner)])));
        }
        Ty::NewtypeStruct { name, inner } => {
            return Ok(Step::Open(Open::new(
                Make::Newtype(name),
                vec![Want::Ty(*inner)],
            )))
        }
        Ty::Seq(inner) => {
            let count: usize = tokens.take()?;
            return Ok(Step::Open(Open::new(
                Make::Array,
                vec![Want::Ty(*inner); count],
            )));
        }
        Ty::Map(key, value) => {
            let count: usize = tokens.take()?;
            let pair = [Want::Ty(*key), Want::Ty(*value)];
            return Ok(Step::Open(Open::new(
                Make::Hash,
                pair.iter().copied().cycle().take(count * 2).collect(),
            )));
        }
        Ty::Tuple(items) => return Ok(Step::Open(Open::new(Make::Tuple, wants(items)))),
        Ty::TupleStruct { name, items } => {
            return Ok(Step::Open(Open::new(Make::TupleStruct(name), wants(items))))
        }
        Ty::Struct {
            name,
            fields,
            types,
            ..
        } => {
            return Ok(Step::Open(Open::new(
                Make::Struct(name, fields),
                wants(types),
            )))
        }
        Ty::Enum {
            name,
            variants,
            kinds,
        } => {
            let index: usize = tokens.take()?;
            let (Some(variant), Some(kind)) = (variants.get(index), kinds.get(index)) else {
                return Err(Error::new(
                    ruby.exception_arg_error(),
                    format!("no variant {index} in enum {name}"),
                ));
            };
            let number = u32::try_from(index).unwrap_or(u32::MAX);
            match kind {
                Variant::Unit => Data::UnitVariant(name, number, variant),
                Variant::Newtype(inner) => {
                    return Ok(Step::Open(Open::new(
                        Make::NewtypeVariant(name, number, variant),
                        vec![Want::Ty(*inner)],
                    )))
                }
                Variant::Tuple(items) => {
                    return Ok(Step::Open(Open::new(
                        Make::TupleVariant(name, number, variant),
                        wants(items),
                    )))
                }
                Variant::Struct { fields, types, .. } => {
                    return Ok(Step::Open(Open::new(
                        Make::StructVariant(name, number, variant, fields),
                        wants(types),
                    )))
                }
            }
        }
    }))
}

/// Reads the tokens into the tree they stand for, in a loop: a container
/// opens, its items' values go into it as they are read, and it goes into
/// its parent once its last item is read. Without a model the tokens are
/// Ruby's data; with one, a value of its first type.
fn read(ruby: &Ruby, tokens: RArray, model: Option<&Model>) -> Result<Read, Error> {
    let mut tokens = Tokens { tokens, next: 0 };
    let mut opened = Opened(Vec::new());
    let mut depth = 0;
    let mut want = model.map_or(Want::Any, |_| Want::Ty(0));
    loop {
        let step = match (want, model) {
            (Want::Ty(ty), Some(model)) => typed(ruby, model, ty, &mut tokens)?,
            _ => untyped(ruby, &mut tokens)?,
        };
        let mut done = match step {
            Step::Done(data) => Some(data),
            Step::Open(open) => {
                opened.0.push(open);
                depth = depth.max(opened.0.len());
                None
            }
        };
        loop {
            if let Some(data) = done.take() {
                let Some(open) = opened.0.last_mut() else {
                    return Ok(Read { data, depth });
                };
                open.items.push(data);
            }
            let Some(open) = opened.0.last_mut() else {
                break;
            };
            match open.wants.next() {
                Some(next) => {
                    want = next;
                    break;
                }
                None => done = opened.0.pop().map(Open::close),
            }
        }
    }
}

/// What a serialization comes to: the crate's answer, its error's message,
/// a print that kdl would panic on, or a write that ran short of stack,
/// with the text `stack::refuse` kept.
enum Serialized<T> {
    Done(T),
    Failed(String),
    Refused,
    Deep(String),
}

/// Runs `finish` on the document `se::to_document` makes of the tokens,
/// without the GVL, on a large stack when the value nests more containers
/// than a call on the calling thread may recurse through.
fn serialized<T: Send>(
    ruby: &Ruby,
    nodes: Option<RArray>,
    tokens: RArray,
    finish: fn(Tree) -> Serialized<T>,
) -> Result<Serialized<T>, Error> {
    let model = nodes
        .map(|nodes| crate::model::read(ruby, nodes))
        .transpose()?;
    let read = read(ruby, tokens, model.as_ref())?;
    let depth = read.depth;
    gvl::released(ruby, move || {
        stack::over(depth, move || match se::to_document(&read.data) {
            Ok(document) => finish(Tree::new(Root::Document(document))),
            Err(error) => stack::refusal()
                .map_or_else(|| Serialized::Failed(error.to_string()), Serialized::Deep),
        })
    })?
    .and_then(|outcome| outcome)
    .map_err(|panic: Panic| panic.into_error(ruby))
}

/// The message of an error, as Ruby raises `Se::Error` from it.
fn failed(ruby: &Ruby, message: &str) -> Value {
    ruby.ary_new_from_values(&[ruby.str_new(message)])
        .as_value()
}

/// `se::to_string` (`src/se.rs:81-84`), of Ruby's data where `nodes` is
/// `nil`, or of a value of the type `nodes` describes (`model.rs`), which is `to_document` and then
/// the document's `Display`. The print is refused first where kdl would
/// panic on it (`print.rs`), so the two run here as the crate runs them,
/// with that check between.
fn to_string(ruby: &Ruby, nodes: Option<RArray>, tokens: RArray) -> Result<Value, Error> {
    let outcome = serialized(ruby, nodes, tokens, |tree| match tree.root() {
        Root::Document(document) => {
            match print::document(tree.depth(), document, ToString::to_string) {
                Ok(text) => Serialized::Done(text),
                Err(Refused) => Serialized::Refused,
            }
        }
        Root::Node(_) | Root::Entry(_) => Serialized::Refused,
    })?;
    match outcome {
        Serialized::Done(text) => Ok(ruby.str_new(&text).as_value()),
        Serialized::Failed(message) => Ok(failed(ruby, &message)),
        Serialized::Refused => Err(print::refusal(ruby)),
        Serialized::Deep(text) => Err(Error::new(ruby.exception_arg_error(), text)),
    }
}

/// `se::to_document` (`src/se.rs:90-96`): the document, in a tree of its
/// own, as a parse answers one.
fn to_document(ruby: &Ruby, nodes: Option<RArray>, tokens: RArray) -> Result<Value, Error> {
    match serialized(ruby, nodes, tokens, |tree| {
        Serialized::Done(Spot::top(tree))
    })? {
        Serialized::Done(spot) => Ok(ruby.obj_wrap(Document::holding(spot)).as_value()),
        Serialized::Failed(message) => Ok(failed(ruby, &message)),
        Serialized::Refused => Err(print::refusal(ruby)),
        Serialized::Deep(text) => Err(Error::new(ruby.exception_arg_error(), text)),
    }
}

/// The derived `Debug` of serde's `ser::Error::custom` for kdl's error
/// (`src/se.rs:43-62`), which holds only the message.
fn error_debug(ruby: &Ruby, message: String) -> Result<String, Error> {
    capture(|| format!("{:?}", <se::Error as serde::ser::Error>::custom(message)))
        .map_err(|panic| panic.into_error(ruby))
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("se_to_string", function!(to_string, 2))?;
    native.define_singleton_method("se_to_document", function!(to_document, 2))?;
    native.define_singleton_method("se_error_debug", function!(error_debug, 1))
}
