// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! serde's data model, as a Ruby caller describes the type a Rust caller
//! names for kdl's `de::from_str::<T>` and `se::to_string::<T>`
//! (`gems/kdl/docs/contributors/design.md`, "serde's data model").
//!
//! Ruby checks a description and writes it as a flat list of nodes, each
//! naming its children by their index, so a type that holds itself, as a
//! Rust type can through a `Vec` or a `Box`, is a list with a node that
//! names its own index (`Model`, `lib/ferro/kdl/internal/model.rb`). This
//! module reads that list into `Model`. serde takes the names of a struct,
//! its fields, an enum, and its variants as `&'static str`, and a struct's
//! fields and an enum's variants as `&'static [&'static str]`. Each name is
//! the name of a static Symbol, which Ruby keeps for the life of the
//! process, and each list of names is kept as long, once for each distinct
//! list.

use std::collections::BTreeSet;
use std::sync::{Mutex, PoisonError};

use magnus::{Error, RArray, Ruby, Symbol, TryConvert, Value};

/// A variant of an enum, by what it holds: the data model's unit, newtype,
/// tuple, and struct variants.
#[derive(Debug)]
pub enum Variant {
    Unit,
    Newtype(usize),
    Tuple(Vec<usize>),
    Struct {
        class: usize,
        fields: &'static [&'static str],
        types: Vec<usize>,
    },
}

/// A type of serde's data model. `Any` is the self-describing value Ruby's
/// data stands for; each other kind is the one serde names, a child by its
/// index in the `Model`, and a struct by the index of the Ruby class its
/// values are made of.
#[derive(Debug)]
pub enum Ty {
    Any,
    Bool,
    I8,
    I16,
    I32,
    I64,
    I128,
    U8,
    U16,
    U32,
    U64,
    U128,
    F32,
    F64,
    Char,
    String,
    Bytes,
    Unit,
    IgnoredAny,
    Option(usize),
    Seq(usize),
    Tuple(Vec<usize>),
    Map(usize, usize),
    UnitStruct {
        name: &'static str,
        class: usize,
    },
    NewtypeStruct {
        name: &'static str,
        inner: usize,
    },
    TupleStruct {
        name: &'static str,
        items: Vec<usize>,
    },
    Struct {
        name: &'static str,
        class: usize,
        fields: &'static [&'static str],
        types: Vec<usize>,
    },
    Enum {
        name: &'static str,
        variants: &'static [&'static str],
        kinds: Vec<Variant>,
    },
}

/// A described type: its nodes, the first being the type itself.
#[derive(Debug)]
pub struct Model(pub Vec<Ty>);

impl Model {
    /// The node at `index`. Ruby writes only indexes of the list's own
    /// nodes, and `read` checks each, so every index a node holds is one.
    pub fn ty(&self, index: usize) -> &Ty {
        &self.0[index]
    }

    /// Reads the nodes Ruby wrote. An index past the list, or a node this
    /// module does not know, raises `ArgumentError`, which Ruby's own check
    /// leaves no way to reach.
    pub fn read(ruby: &Ruby, nodes: RArray) -> Result<Self, Error> {
        let count = nodes.len();
        let mut model = Vec::with_capacity(count);
        for node in nodes {
            model.push(node_of(ruby, RArray::try_convert(node)?, count)?);
        }
        if model.is_empty() {
            return Err(malformed(ruby, "no type"));
        }
        Ok(Self(model))
    }
}

fn malformed(ruby: &Ruby, what: &str) -> Error {
    Error::new(
        ruby.exception_arg_error(),
        format!("malformed serde type: {what}"),
    )
}

/// `value` as the index of one of `count` nodes.
fn index(ruby: &Ruby, value: Value, count: usize) -> Result<usize, Error> {
    let index = usize::try_convert(value)?;
    if index < count {
        Ok(index)
    } else {
        Err(malformed(ruby, "an index past the types"))
    }
}

fn indexes(ruby: &Ruby, value: Value, count: usize) -> Result<Vec<usize>, Error> {
    RArray::try_convert(value)?
        .into_iter()
        .map(|item| index(ruby, item, count))
        .collect()
}

fn names(ruby: &Ruby, value: Value) -> Result<&'static [&'static str], Error> {
    let texts = Vec::<String>::try_convert(value)?;
    let names = texts
        .iter()
        .map(|text| name(ruby, text))
        .collect::<Result<Vec<_>, _>>()?;
    Ok(list(names))
}

/// `text` as serde takes a name, `&'static str`: the name of the static
/// Symbol of that text, which Ruby keeps for the life of the process
/// (magnus 0.9.4 `src/value.rs:3081`, `StaticSymbol::name`).
fn name(ruby: &Ruby, text: &str) -> Result<&'static str, Error> {
    ruby.sym_new(text).name()
}

/// `value`, a String, as a name.
fn name_of(ruby: &Ruby, value: Value) -> Result<&'static str, Error> {
    name(ruby, &String::try_convert(value)?)
}

/// One node, `[kind, *parts]`, as `Model.compile` writes it.
fn node_of(ruby: &Ruby, node: RArray, count: usize) -> Result<Ty, Error> {
    let part = |at: isize| node.entry::<Value>(at);
    let kind = Symbol::try_convert(part(0)?)?;
    Ok(match &*kind.name()? {
        "any" => Ty::Any,
        "bool" => Ty::Bool,
        "i8" => Ty::I8,
        "i16" => Ty::I16,
        "i32" => Ty::I32,
        "i64" => Ty::I64,
        "i128" => Ty::I128,
        "u8" => Ty::U8,
        "u16" => Ty::U16,
        "u32" => Ty::U32,
        "u64" => Ty::U64,
        "u128" => Ty::U128,
        "f32" => Ty::F32,
        "f64" => Ty::F64,
        "char" => Ty::Char,
        "string" => Ty::String,
        "bytes" => Ty::Bytes,
        "unit" => Ty::Unit,
        "ignored_any" => Ty::IgnoredAny,
        "option" => Ty::Option(index(ruby, part(1)?, count)?),
        "seq" => Ty::Seq(index(ruby, part(1)?, count)?),
        "tuple" => Ty::Tuple(indexes(ruby, part(1)?, count)?),
        "map" => Ty::Map(index(ruby, part(1)?, count)?, index(ruby, part(2)?, count)?),
        "unit_struct" => Ty::UnitStruct {
            name: name_of(ruby, part(1)?)?,
            class: usize::try_convert(part(2)?)?,
        },
        "newtype_struct" => Ty::NewtypeStruct {
            name: name_of(ruby, part(1)?)?,
            inner: index(ruby, part(2)?, count)?,
        },
        "tuple_struct" => Ty::TupleStruct {
            name: name_of(ruby, part(1)?)?,
            items: indexes(ruby, part(2)?, count)?,
        },
        "struct" => Ty::Struct {
            name: name_of(ruby, part(1)?)?,
            class: usize::try_convert(part(2)?)?,
            fields: names(ruby, part(3)?)?,
            types: indexes(ruby, part(4)?, count)?,
        },
        "enum" => {
            let kinds = RArray::try_convert(part(3)?)?
                .into_iter()
                .map(|variant| variant_of(ruby, RArray::try_convert(variant)?, count))
                .collect::<Result<Vec<_>, _>>()?;
            Ty::Enum {
                name: name_of(ruby, part(1)?)?,
                variants: names(ruby, part(2)?)?,
                kinds,
            }
        }
        other => return Err(malformed(ruby, &format!("no kind {other}"))),
    })
}

/// One variant, `[kind, *parts]`, as `Model.compile` writes it.
fn variant_of(ruby: &Ruby, variant: RArray, count: usize) -> Result<Variant, Error> {
    let part = |at: isize| variant.entry::<Value>(at);
    let kind = Symbol::try_convert(part(0)?)?;
    Ok(match &*kind.name()? {
        "unit" => Variant::Unit,
        "newtype" => Variant::Newtype(index(ruby, part(1)?, count)?),
        "tuple" => Variant::Tuple(indexes(ruby, part(1)?, count)?),
        "struct" => Variant::Struct {
            class: usize::try_convert(part(1)?)?,
            fields: names(ruby, part(2)?)?,
            types: indexes(ruby, part(3)?, count)?,
        },
        other => return Err(malformed(ruby, &format!("no variant kind {other}"))),
    })
}

/// Every list of names kept so far, each once.
static LISTS: Mutex<BTreeSet<&'static [&'static str]>> = Mutex::new(BTreeSet::new());

/// `names` as serde takes a struct's fields or an enum's variants,
/// `&'static [&'static str]`: the list kept for those names, kept now if it
/// is new. serde's `deserialize_struct` takes the list as `'static`, so the
/// list lives as long as the process, as each name in it does; keeping
/// each distinct list once bounds that by the types a program describes. A
/// lock a panic poisoned still holds a set every list in which is whole,
/// since a list goes in only once it is made.
pub fn list(names: Vec<&'static str>) -> &'static [&'static str] {
    let mut lists = LISTS.lock().unwrap_or_else(PoisonError::into_inner);
    if let Some(kept) = lists.get(names.as_slice()) {
        return kept;
    }
    // Clippy exception (clippy_exceptions.rb): serde's Deserializer takes a
    // struct's fields as `&'static [&'static str]`, which no value Ruby's
    // garbage collector owns can lend, and the list is kept once.
    #[allow(clippy::disallowed_methods)]
    let kept: &'static [&'static str] = Box::leak(names.into_boxed_slice());
    lists.insert(kept);
    kept
}

#[cfg(test)]
mod tests {
    use super::list;

    /// Each distinct list is kept once, so a list read again costs nothing
    /// more.
    #[test]
    fn a_list_is_kept_once_for_each_distinct_list() {
        let fields = list(vec!["port", "host"]);
        assert!(std::ptr::eq(fields, list(vec!["port", "host"])));
        assert!(!std::ptr::eq(fields, list(vec!["host", "port"])));
        assert_eq!(fields, ["port", "host"]);
    }
}
