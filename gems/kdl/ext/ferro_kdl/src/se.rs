// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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

use kdl::se;
use magnus::{
    function, prelude::*, Error, Float, Integer, RArray, RModule, Ruby, Symbol, TryConvert, Value,
};
use serde::ser::{
    Serialize, SerializeMap, SerializeSeq, SerializeStruct, SerializeStructVariant, SerializeTuple,
    SerializeTupleStruct, SerializeTupleVariant, Serializer,
};

use crate::document::Document;
use crate::model::{Model, Ty, Variant};
use crate::place::{Holder, Spot};
use crate::print::{self, Refused};
use crate::stack::{self, Root, Tree};
use crate::{capture, gvl, Panic};

/// A value as the serde value it stands for. Ruby's data, untyped, is a
/// Hash as a map, an Array as a sequence, `nil` as serde's `None`, and the
/// scalars as serde's `bool`, `f64`, and `str`; an Integer is the first of
/// `i64`, `u64`, `i128`, and `u128` that holds it, as kdl hands an integer
/// to a visitor (`src/de.rs:501-509`), and a key is any value, as a Hash's
/// is, so the crate's `KeySerializer` decides which it can name
/// (`:916-1084`). A value of a type Ruby describes (`model.rs`) is the
/// kind of serde's data model the type names, with the names serde
/// passes a serializer.
#[derive(Debug, PartialEq)]
enum Data {
    Null,
    Bool(bool),
    I8(i8),
    I16(i16),
    I32(i32),
    I64(i64),
    I128(i128),
    U8(u8),
    U16(u16),
    U32(u32),
    U64(u64),
    U128(u128),
    F32(f32),
    Float(f64),
    Char(char),
    String(String),
    Bytes(Vec<u8>),
    Unit,
    Some(Box<Self>),
    UnitStruct(&'static str),
    NewtypeStruct(&'static str, Box<Self>),
    Array(Vec<Self>),
    Tuple(Vec<Self>),
    TupleStruct(&'static str, Vec<Self>),
    Hash(Vec<(Self, Self)>),
    Struct(&'static str, Vec<(&'static str, Self)>),
    UnitVariant(&'static str, u32, &'static str),
    NewtypeVariant(&'static str, u32, &'static str, Box<Self>),
    TupleVariant(&'static str, u32, &'static str, Vec<Self>),
    StructVariant(&'static str, u32, &'static str, Vec<(&'static str, Self)>),
}

/// What Ruby raises when the stack runs short in a write.
const DEEP: &str = "kdl writes the value deeper than the stack holds";

impl Serialize for Data {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        if !stack::room() {
            return Err(serde::ser::Error::custom(stack::refuse(DEEP.to_owned())));
        }
        match self {
            Self::Null => serializer.serialize_none(),
            Self::Bool(value) => serializer.serialize_bool(*value),
            Self::I8(value) => serializer.serialize_i8(*value),
            Self::I16(value) => serializer.serialize_i16(*value),
            Self::I32(value) => serializer.serialize_i32(*value),
            Self::I64(value) => serializer.serialize_i64(*value),
            Self::I128(value) => serializer.serialize_i128(*value),
            Self::U8(value) => serializer.serialize_u8(*value),
            Self::U16(value) => serializer.serialize_u16(*value),
            Self::U32(value) => serializer.serialize_u32(*value),
            Self::U64(value) => serializer.serialize_u64(*value),
            Self::U128(value) => serializer.serialize_u128(*value),
            Self::F32(value) => serializer.serialize_f32(*value),
            Self::Float(value) => serializer.serialize_f64(*value),
            Self::Char(value) => serializer.serialize_char(*value),
            Self::String(value) => serializer.serialize_str(value),
            Self::Bytes(value) => serializer.serialize_bytes(value),
            Self::Unit => serializer.serialize_unit(),
            Self::Some(value) => serializer.serialize_some(value),
            Self::UnitStruct(name) => serializer.serialize_unit_struct(name),
            Self::NewtypeStruct(name, value) => serializer.serialize_newtype_struct(name, value),
            Self::Array(items) => {
                let mut sequence = serializer.serialize_seq(Some(items.len()))?;
                for item in items {
                    sequence.serialize_element(item)?;
                }
                sequence.end()
            }
            Self::Tuple(items) => {
                let mut tuple = serializer.serialize_tuple(items.len())?;
                for item in items {
                    tuple.serialize_element(item)?;
                }
                tuple.end()
            }
            Self::TupleStruct(name, items) => {
                let mut tuple = serializer.serialize_tuple_struct(name, items.len())?;
                for item in items {
                    tuple.serialize_field(item)?;
                }
                tuple.end()
            }
            Self::Hash(pairs) => {
                let mut map = serializer.serialize_map(Some(pairs.len()))?;
                for (key, value) in pairs {
                    map.serialize_entry(key, value)?;
                }
                map.end()
            }
            Self::Struct(name, fields) => {
                let mut structure = serializer.serialize_struct(name, fields.len())?;
                for (key, value) in fields {
                    structure.serialize_field(key, value)?;
                }
                structure.end()
            }
            Self::UnitVariant(name, index, variant) => {
                serializer.serialize_unit_variant(name, *index, variant)
            }
            Self::NewtypeVariant(name, index, variant, value) => {
                serializer.serialize_newtype_variant(name, *index, variant, value)
            }
            Self::TupleVariant(name, index, variant, items) => {
                let mut tuple =
                    serializer.serialize_tuple_variant(name, *index, variant, items.len())?;
                for item in items {
                    tuple.serialize_field(item)?;
                }
                tuple.end()
            }
            Self::StructVariant(name, index, variant, fields) => {
                let mut structure =
                    serializer.serialize_struct_variant(name, *index, variant, fields.len())?;
                for (key, value) in fields {
                    structure.serialize_field(key, value)?;
                }
                structure.end()
            }
        }
    }
}

impl Data {
    /// The values this one holds, taken out, for a caller that takes the
    /// tree apart.
    fn into_items(self) -> Vec<Self> {
        match self {
            Self::Some(value)
            | Self::NewtypeStruct(_, value)
            | Self::NewtypeVariant(_, _, _, value) => vec![*value],
            Self::Array(items)
            | Self::Tuple(items)
            | Self::TupleStruct(_, items)
            | Self::TupleVariant(_, _, _, items) => items,
            Self::Hash(pairs) => pairs.into_iter().flat_map(<[Self; 2]>::from).collect(),
            Self::Struct(_, fields) | Self::StructVariant(_, _, _, fields) => {
                fields.into_iter().map(|(_, value)| value).collect()
            }
            _ => Vec::new(),
        }
    }
}

/// Takes `pending` apart without recursion: each value's items move into
/// the list before the value drops, so no value that drops holds another.
fn dismantle(mut pending: Vec<Data>) {
    while let Some(data) = pending.pop() {
        pending.extend(data.into_items());
    }
}

/// The tree read from the tokens, with the most containers it nests, which
/// drops without recursion wherever it drops.
struct Read {
    data: Data,
    depth: usize,
}

impl Drop for Read {
    fn drop(&mut self) {
        dismantle(vec![std::mem::replace(&mut self.data, Data::Null)]);
    }
}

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
    let model = nodes.map(|nodes| Model::read(ruby, nodes)).transpose()?;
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

#[cfg(test)]
mod tests {
    use std::thread;

    use kdl::se;

    use super::{dismantle, Data, Read, DEEP};
    use crate::stack::{self, Root, Tree};

    /// kdl's serializer recurses once for each container it is handed, so
    /// a value nested more deeply than the stack holds stops where the
    /// stack runs short, with the crate's error and the text Ruby raises.
    #[test]
    fn a_write_stops_where_the_stack_runs_short() {
        let mut data = Data::Null;
        for _ in 0..100_000 {
            data = Data::Hash(vec![(Data::String("a".to_owned()), data)]);
        }
        let read = Read {
            data,
            depth: 100_000,
        };
        let written = stack::on_stack(1 << 20, move || {
            let written =
                se::to_document(&read.data).map(|document| Tree::new(Root::Document(document)));
            (written.is_err(), stack::refusal())
        });
        assert_eq!(written, Ok((true, Some(DEEP.to_owned()))));
    }

    fn text(data: &Data) -> Result<String, String> {
        se::to_string(data).map_err(|error| error.to_string())
    }

    fn hash(pairs: Vec<(&str, Data)>) -> Data {
        Data::Hash(
            pairs
                .into_iter()
                .map(|(key, value)| (Data::String(key.to_owned()), value))
                .collect(),
        )
    }

    /// What kdl makes of each shape, which the Ruby tests pin as Ruby's data.
    #[test]
    fn kdl_serializes_each_shape_as_the_ruby_tests_pin() {
        let data = hash(vec![
            ("name", Data::String("my-app".to_owned())),
            ("off", Data::Bool(false)),
            ("nothing", Data::Null),
            ("list", Data::Array(vec![Data::I64(1), Data::Null])),
            (
                "kids",
                hash(vec![("on", Data::Bool(true)), ("gone", Data::Bool(false))]),
            ),
        ]);
        assert_eq!(
            text(&data).as_deref(),
            Ok("name my-app\noff #false\nnothing #null\nlist 1 #null\nkids{\non #true\n}\n")
        );
        assert_eq!(text(&Data::Null).as_deref(), Ok(""));
        assert_eq!(
            text(&Data::Array(vec![
                Data::I64(1),
                Data::Array(vec![Data::U64(2)])
            ]))
            .as_deref(),
            Ok("- 1\n- 2\n")
        );
    }

    /// The crate's serializers leave `i128` and `u128` to serde's defaults,
    /// which refuse them (`serde_core` 1.0.229 `src/ser/mod.rs:531-534`,
    /// `:638-641`).
    #[test]
    fn kdl_refuses_integers_past_64_bits_with_serdes_error() {
        let wide = |data| text(&hash(vec![("a", data)]));
        assert_eq!(
            wide(Data::I128(1 << 64)),
            Err("i128 is not supported".to_owned())
        );
        assert_eq!(
            wide(Data::U128(1 << 127)),
            Err("u128 is not supported".to_owned())
        );
    }

    /// The `Debug` text the Ruby tests pin for serde's `custom` error.
    #[test]
    fn the_error_prints_as_the_ruby_tests_pin() {
        let custom = <se::Error as serde::ser::Error>::custom("not a port");
        assert_eq!(custom.to_string(), "not a port");
        assert_eq!(format!("{custom:?}"), "Error { msg: \"not a port\" }");
    }

    /// A tree 100,000 levels deep, built without recursion.
    fn nested(depth: usize) -> Data {
        let mut data = Data::Array(Vec::new());
        for _ in 0..depth {
            data = Data::Hash(vec![(Data::Array(Vec::new()), data)]);
        }
        data
    }

    /// The derived `Drop` recurses once per level, so a thread with a
    /// 64 KiB stack could not drop a tree 100,000 levels deep.
    #[test]
    fn a_tree_drops_without_recursion() {
        let trees = (
            Read {
                data: nested(100_000),
                depth: 100_000,
            },
            nested(100_000),
        );
        let dropped = thread::Builder::new()
            .stack_size(64 << 10)
            .spawn(move || {
                let (read, data) = trees;
                drop(read);
                dismantle(vec![data]);
            })
            .unwrap()
            .join();
        assert!(dropped.is_ok());
    }
}
