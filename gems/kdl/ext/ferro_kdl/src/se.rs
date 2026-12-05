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
//! recursion wherever it drops (`docs/contributors/design/gems/kdl.md`,
//! "Serializing").

use kdl::se;
use magnus::{
    function, prelude::*, Error, Float, Integer, RArray, RModule, Ruby, Symbol, TryConvert, Value,
};
use serde::ser::{Serialize, SerializeMap, SerializeSeq, Serializer};

use crate::document::Document;
use crate::place::{Holder, Spot};
use crate::print::{self, Refused};
use crate::stack::{self, Root, Tree};
use crate::{capture, gvl, Panic};

/// A value of Ruby's data, as the serde value it stands for: a Hash is a
/// map, an Array a sequence, `nil` serde's `None`, and the scalars serde's
/// `bool`, `f64`, and `str`. An Integer is the first of `i64`, `u64`,
/// `i128`, and `u128` that holds it, as kdl hands an integer to a visitor
/// (`src/de.rs:501-509`). A key is any value, as a Hash's is, and the
/// crate's `KeySerializer` decides which it can name (`:916-1084`).
#[derive(Debug, PartialEq)]
enum Data {
    Null,
    Bool(bool),
    I64(i64),
    U64(u64),
    I128(i128),
    U128(u128),
    Float(f64),
    String(String),
    Array(Vec<Self>),
    Hash(Vec<(Self, Self)>),
}

impl Serialize for Data {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        match self {
            Self::Null => serializer.serialize_none(),
            Self::Bool(value) => serializer.serialize_bool(*value),
            Self::I64(value) => serializer.serialize_i64(*value),
            Self::U64(value) => serializer.serialize_u64(*value),
            Self::I128(value) => serializer.serialize_i128(*value),
            Self::U128(value) => serializer.serialize_u128(*value),
            Self::Float(value) => serializer.serialize_f64(*value),
            Self::String(value) => serializer.serialize_str(value),
            Self::Array(items) => {
                let mut sequence = serializer.serialize_seq(Some(items.len()))?;
                for item in items {
                    sequence.serialize_element(item)?;
                }
                sequence.end()
            }
            Self::Hash(pairs) => {
                let mut map = serializer.serialize_map(Some(pairs.len()))?;
                for (key, value) in pairs {
                    map.serialize_entry(key, value)?;
                }
                map.end()
            }
        }
    }
}

/// Takes `pending` apart without recursion: each value's items move into
/// the list before the value drops, so no value that drops holds another.
fn dismantle(mut pending: Vec<Data>) {
    while let Some(data) = pending.pop() {
        match data {
            Data::Array(items) => pending.extend(items),
            Data::Hash(pairs) => {
                pending.extend(pairs.into_iter().flat_map(<[Data; 2]>::from));
            }
            Data::Null
            | Data::Bool(_)
            | Data::I64(_)
            | Data::U64(_)
            | Data::I128(_)
            | Data::U128(_)
            | Data::Float(_)
            | Data::String(_) => {}
        }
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

/// Which container a token opens.
#[derive(Clone, Copy)]
enum Kind {
    Array,
    Hash,
}

/// A container whose items are still being read: how many tokens' values
/// it still takes, and the values read so far, a key and its value in turn
/// for a Hash.
struct Open {
    kind: Kind,
    left: usize,
    items: Vec<Data>,
}

impl Open {
    fn new(kind: Kind, count: usize) -> Self {
        let left = match kind {
            Kind::Array => count,
            Kind::Hash => count * 2,
        };
        Self {
            kind,
            left,
            items: Vec::with_capacity(left),
        }
    }

    /// The container, once every item is read.
    fn close(self) -> Data {
        match self.kind {
            Kind::Array => Data::Array(self.items),
            Kind::Hash => {
                let mut items = self.items.into_iter();
                let mut pairs = Vec::with_capacity(items.len() / 2);
                while let (Some(key), Some(value)) = (items.next(), items.next()) {
                    pairs.push((key, value));
                }
                Data::Hash(pairs)
            }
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

/// What one token is: a scalar, or the start of a container and how many
/// items it holds.
enum Token {
    Scalar(Data),
    Open(Kind, usize),
}

/// The token at `index`, and the index after it. `Tokens` writes a Symbol,
/// `:hash` or `:array`, and the container's size before its items, and
/// each scalar as it is.
fn token(ruby: &Ruby, tokens: RArray, index: usize) -> Result<(Token, usize), Error> {
    let value: Value = tokens.entry(isize::try_from(index).unwrap_or(isize::MAX))?;
    if let Some(symbol) = Symbol::from_value(value) {
        let kind = match &*symbol.name()? {
            "hash" => Kind::Hash,
            _ => Kind::Array,
        };
        let count: usize = tokens.entry(isize::try_from(index + 1).unwrap_or(isize::MAX))?;
        return Ok((Token::Open(kind, count), index + 2));
    }
    Ok((Token::Scalar(scalar(ruby, value)?), index + 1))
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

/// Reads the tokens into the tree they stand for, in a loop: a container
/// opens, its items' values go into it as they are read, and it goes into
/// its parent once its last item is read.
fn read(ruby: &Ruby, tokens: RArray) -> Result<Read, Error> {
    let mut opened = Opened(Vec::new());
    let mut depth = 0;
    let mut index = 0;
    loop {
        let (token, next) = token(ruby, tokens, index)?;
        index = next;
        let mut done = match token {
            Token::Scalar(data) => Some(data),
            Token::Open(kind, 0) => Some(Open::new(kind, 0).close()),
            Token::Open(kind, count) => {
                opened.0.push(Open::new(kind, count));
                depth = depth.max(opened.0.len());
                None
            }
        };
        while let Some(data) = done.take() {
            let Some(open) = opened.0.last_mut() else {
                return Ok(Read { data, depth });
            };
            open.items.push(data);
            open.left -= 1;
            if open.left == 0 {
                done = opened.0.pop().map(Open::close);
            }
        }
    }
}

/// What a serialization comes to: the crate's answer, its error's message,
/// or a print that kdl would panic on.
enum Serialized<T> {
    Done(T),
    Failed(String),
    Refused,
}

/// Runs `finish` on the document `se::to_document` makes of the tokens,
/// without the GVL, on a large stack when the value nests more containers
/// than a call on the calling thread may recurse through.
fn serialized<T: Send>(
    ruby: &Ruby,
    tokens: RArray,
    finish: fn(Tree) -> Serialized<T>,
) -> Result<Serialized<T>, Error> {
    let read = read(ruby, tokens)?;
    let depth = read.depth;
    gvl::released(ruby, move || {
        stack::over(depth, move || match se::to_document(&read.data) {
            Ok(document) => finish(Tree::new(Root::Document(document))),
            Err(error) => Serialized::Failed(error.to_string()),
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

/// `se::to_string` (`src/se.rs:81-84`), which is `to_document` and then
/// the document's `Display`. The print is refused first where kdl would
/// panic on it (`print.rs`), so the two run here as the crate runs them,
/// with that check between.
fn to_string(ruby: &Ruby, tokens: RArray) -> Result<Value, Error> {
    let outcome = serialized(ruby, tokens, |tree| match tree.root() {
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
    }
}

/// `se::to_document` (`src/se.rs:90-96`): the document, in a tree of its
/// own, as a parse answers one.
fn to_document(ruby: &Ruby, tokens: RArray) -> Result<Value, Error> {
    match serialized(ruby, tokens, |tree| Serialized::Done(Spot::top(tree)))? {
        Serialized::Done(spot) => Ok(ruby.obj_wrap(Document::holding(spot)).as_value()),
        Serialized::Failed(message) => Ok(failed(ruby, &message)),
        Serialized::Refused => Err(print::refusal(ruby)),
    }
}

/// The derived `Debug` of serde's `ser::Error::custom` for kdl's error
/// (`src/se.rs:43-62`), which holds only the message.
fn error_debug(ruby: &Ruby, message: String) -> Result<String, Error> {
    capture(|| format!("{:?}", <se::Error as serde::ser::Error>::custom(message)))
        .map_err(|panic| panic.into_error(ruby))
}

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("se_to_string", function!(to_string, 1))?;
    native.define_singleton_method("se_to_document", function!(to_document, 1))?;
    native.define_singleton_method("se_error_debug", function!(error_debug, 1))
}

#[cfg(test)]
mod tests {
    use std::thread;

    use kdl::se;

    use super::{dismantle, Data, Read};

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
