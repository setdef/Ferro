// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Reads the flat list of nodes Ruby writes for a type in serde's data model
//! into a `Model` (`ferro_kdl_core`'s `model.rs`).

pub use ferro_kdl_core::model::{list, Model, Ty, Variant};
use magnus::{Error, RArray, Ruby, Symbol, TryConvert, Value};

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
/// (magnus 0.10.0 `src/value/static_symbol.rs:145`, `StaticSymbol::name`).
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

/// Reads the nodes Ruby wrote. An index past the list, or a node this
/// module does not know, raises `ArgumentError`, which Ruby's own check
/// leaves no way to reach.
pub fn read(ruby: &Ruby, nodes: RArray) -> Result<Model, Error> {
    let count = nodes.len();
    let mut model = Vec::with_capacity(count);
    for node in nodes {
        model.push(node_of(ruby, RArray::try_convert(node)?, count)?);
    }
    if model.is_empty() {
        return Err(malformed(ruby, "no type"));
    }
    Ok(Model(model))
}
