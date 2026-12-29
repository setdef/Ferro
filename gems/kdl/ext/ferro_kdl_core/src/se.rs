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

use serde::ser::{
    Serialize, SerializeMap, SerializeSeq, SerializeStruct, SerializeStructVariant, SerializeTuple,
    SerializeTupleStruct, SerializeTupleVariant, Serializer,
};

use crate::stack;

/// A value as the serde value it stands for.
///
/// Ruby's data, untyped, is a Hash as a map, an Array as a sequence, `nil`
/// as serde's `None`, and the scalars as serde's `bool`, `f64`, and `str`;
/// an Integer is the first of `i64`, `u64`, `i128`, and `u128` that holds
/// it, as kdl hands an integer to a visitor (`src/de.rs:501-509`), and a
/// key is any value, as a Hash's is, so the crate's `KeySerializer` decides
/// which it can name (`:916-1084`). A value of a type Ruby describes
/// (`model.rs`) is the kind of serde's data model the type names, with the
/// names serde passes a serializer.
#[derive(Debug, PartialEq)]
pub enum Data {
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
pub fn dismantle(mut pending: Vec<Data>) {
    while let Some(data) = pending.pop() {
        pending.extend(data.into_items());
    }
}

/// The tree read from the tokens, with the most containers it nests, which
/// drops without recursion wherever it drops.
pub struct Read {
    pub data: Data,
    pub depth: usize,
}

impl Drop for Read {
    fn drop(&mut self) {
        dismantle(vec![std::mem::replace(&mut self.data, Data::Null)]);
    }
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
    /// which refuse them (`serde_core` 1.0.230 `src/ser/mod.rs:531-534`,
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
