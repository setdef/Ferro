// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! Reading into a described type.
//!
//! The `Deserialize` side of a type Ruby describes in serde's data model
//! (`model.rs`): what a Rust caller's type does when kdl's `de::from_str`
//! hands it the document, so that each of kdl's `deserialize_*` methods a
//! Rust type reaches is reached, with what kdl hands over
//! (`gems/kdl/docs/contributors/design.md`, "serde's data model").
//!
//! A primitive is serde's own impl for its Rust type, `u16`'s for `:u16`,
//! so its errors are serde's. A struct, a tuple struct, a newtype struct, a
//! unit struct, and an enum do what `#[derive(Deserialize)]` generates for
//! them (`serde_derive` 1.0.230 `src/de/struct_.rs`, `tuple.rs`, `unit.rs`,
//! `enum_externally.rs`, `identifier.rs`), since that is what a Rust caller
//! of kdl writes, as kdl's own tests do. An option, a sequence, a tuple, and
//! a map do what serde's impls for `Option`, `Vec`, a tuple, and a map do
//! (`serde_core` 1.0.230 `src/de/impls.rs`).
//!
//! kdl's `from_str` takes a type, not a seed, so `Described` is that type:
//! it reads the described type from the thread that deserializes, where
//! `described` puts it for the call.
//!
//! kdl hands an option's value, a newtype struct's, and a newtype variant
//! it names by the node from the deserializer that holds them, so a type
//! that holds itself through those can make kdl read one node without end.
//! Each level asks `stack::room` before it recurses, and where the stack
//! runs short the read stops with `ArgumentError`, naming the part of the
//! type it went round, which this module keeps as the path of the levels
//! it is in (`gems/kdl/docs/contributors/design.md`, "serde's data model").

// SPDX-SnippetBegin
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetCopyrightText: Erick Tryzelaar <erick.tryzelaar@gmail.com>, David Tolnay <dtolnay@gmail.com>
// SPDX-SnippetComment: The texts each visitor writes for `expecting` and

//   `invalid_length`, and the order in which a struct's visitor checks its
//   fields, from serde_derive 1.0.230 src/de.rs:439-469, src/de/struct_.rs:
//   45-53, :199-330, src/de/tuple.rs:51-57, :206, src/de/unit.rs:16,
//   src/de/enum_externally.rs:34, src/de/identifier.rs:220-224, :377-388,
//   and serde_core 1.0.230 src/de/impls.rs:880-906, :1396-1431, and the
//   private missing_field of serde 1.0.230 src/private/de.rs:24-61.

use crate::de::Data;
use crate::model::{Model, Ty, Variant};
use crate::stack;
use serde::de::{
    self, Deserialize, DeserializeSeed, Deserializer, EnumAccess, IgnoredAny, MapAccess, SeqAccess,
    Unexpected, VariantAccess, Visitor,
};
use std::cell::RefCell;
use std::fmt;
use std::iter;
use std::sync::Arc;

thread_local! {
    /// The type `Described` reads, for the length of one `described` call.
    static DESCRIBED: RefCell<Option<Arc<Model>>> = const { RefCell::new(None) };

    /// The type at each level the read is in, from the outermost, with the
    /// variant an enum there is read as, once known.
    static PATH: RefCell<Vec<(usize, Option<&'static str>)>> = const { RefCell::new(Vec::new()) };
}

/// A level of the read, which leaves the path when it ends, however it
/// ends.
struct Level;

impl Level {
    fn enter(ty: usize) -> Self {
        PATH.with(|path| path.borrow_mut().push((ty, None)));
        Self
    }
}

impl Drop for Level {
    fn drop(&mut self) {
        PATH.with(|path| path.borrow_mut().pop());
    }
}

/// Notes the variant the enum at the innermost level is read as.
fn read_as(variant: &'static str) {
    PATH.with(|path| {
        if let Some(level) = path.borrow_mut().last_mut() {
            level.1 = Some(variant);
        }
    });
}

/// The type at `ty`, by its kind and name, as `Model.compile` names a
/// node, with the variant an enum is read as.
#[must_use]
pub fn named(model: &Model, ty: usize, variant: Option<&str>) -> String {
    let kind = |kind: &str, name: &str| format!("{kind} {name}");
    match model.ty(ty) {
        Ty::Option(_) => "option".to_owned(),
        Ty::Seq(_) => "seq".to_owned(),
        Ty::Map(..) => "map".to_owned(),
        Ty::Tuple(_) => "tuple".to_owned(),
        Ty::UnitStruct { name, .. } => kind("unit_struct", name),
        Ty::NewtypeStruct { name, .. } => kind("newtype_struct", name),
        Ty::TupleStruct { name, .. } => kind("tuple_struct", name),
        Ty::Struct { name, .. } => kind("struct", name),
        Ty::Enum { name, .. } => variant.map_or_else(
            || kind("enum", name),
            |variant| format!("enum {name}::{variant}"),
        ),
        scalar => format!("{scalar:?}").to_lowercase(),
    }
}

/// Runs `call` with `model` as the type `Described` reads on this thread,
/// and takes it away again when `call` returns or panics.
pub fn described<T>(model: Arc<Model>, call: impl FnOnce() -> T) -> T {
    struct Clear;
    impl Drop for Clear {
        fn drop(&mut self) {
            DESCRIBED.with(|described| described.borrow_mut().take());
        }
    }
    DESCRIBED.with(|described| *described.borrow_mut() = Some(model));
    PATH.with(|path| path.borrow_mut().clear());
    let _clear = Clear;
    call()
}

/// The type kdl's `from_str` deserializes, standing for the one
/// `described` gives this thread. With none, it reads any value, as
/// `Data` does.
pub struct Described(pub Data);

impl<'de> Deserialize<'de> for Described {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        match DESCRIBED.with(|described| described.borrow().clone()) {
            Some(model) => Typed {
                model: &model,
                ty: 0,
            }
            .deserialize(deserializer)
            .map(Self),
            None => Data::deserialize(deserializer).map(Self),
        }
    }
}

/// The type at `ty` in `model`, as a seed.
#[derive(Clone, Copy)]
struct Typed<'m> {
    pub model: &'m Model,
    pub ty: usize,
}

impl Typed<'_> {
    pub const fn at(self, ty: usize) -> Self {
        Self {
            model: self.model,
            ty,
        }
    }

    /// What Ruby raises when the stack runs short at this type: the cycle
    /// of types the read went round, from the last level of this type in,
    /// or this type alone where no level is of it. Where the read went
    /// round the same cycle from its first level of one of the cycle's
    /// types, the cycle is named from there, so the text does not depend on
    /// where in the cycle the stack ran short.
    fn round(self) -> String {
        let here = (self.ty, None);
        PATH.with(|path| {
            let path = path.borrow();
            let named = |(ty, variant): &(usize, Option<&str>)| named(self.model, *ty, *variant);
            let Some(start) = path.iter().rposition(|(ty, _)| *ty == self.ty) else {
                return format!("kdl reads {} deeper than the stack holds", named(&here));
            };
            let cycle = &path[start..];
            let first = path
                .iter()
                .position(|(ty, _)| cycle.iter().any(|(each, _)| each == ty))
                .unwrap_or(start);
            let held: Vec<_> = match path.get(first..=first + cycle.len()) {
                Some(round)
                    if round.first().map(|(ty, _)| ty) == round.last().map(|(ty, _)| ty) =>
                {
                    round.iter().map(named).collect()
                }
                _ => cycle.iter().chain(iter::once(&here)).map(named).collect(),
            };
            format!(
                "cycle: {}, which kdl follows deeper than the stack holds",
                held.join(" holds ")
            )
        })
    }
}

impl<'de> DeserializeSeed<'de> for Typed<'_> {
    type Value = Data;

    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<Data, D::Error> {
        if !stack::room() {
            return Err(de::Error::custom(stack::refuse(self.round())));
        }
        let _level = Level::enter(self.ty);
        let integer = |value: i128| Data::Integer(value);
        match self.model.ty(self.ty) {
            Ty::Any => Data::deserialize(deserializer),
            Ty::Bool => bool::deserialize(deserializer).map(Data::Bool),
            Ty::I8 => i8::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::I16 => i16::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::I32 => i32::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::I64 => i64::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::I128 => i128::deserialize(deserializer).map(integer),
            Ty::U8 => u8::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::U16 => u16::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::U32 => u32::deserialize(deserializer).map(|value| integer(value.into())),
            Ty::U64 => u64::deserialize(deserializer).map(|value| integer(value.into())),
            // kdl hands a visitor an integer of at most an `i128`
            // (`src/de.rs:498-509`), so the `u128` serde reads from it
            // always fits one again.
            Ty::U128 => u128::deserialize(deserializer).and_then(|value| {
                i128::try_from(value)
                    .map(integer)
                    .map_err(de::Error::custom)
            }),
            Ty::F32 => f32::deserialize(deserializer).map(|value| Data::Float(value.into())),
            Ty::F64 => f64::deserialize(deserializer).map(Data::Float),
            Ty::Char => char::deserialize(deserializer).map(|value| Data::String(value.into())),
            Ty::String => String::deserialize(deserializer).map(Data::String),
            Ty::Unit => <()>::deserialize(deserializer).map(|()| Data::Null),
            Ty::IgnoredAny => IgnoredAny::deserialize(deserializer).map(|_| Data::Null),
            Ty::Bytes => Err(de::Error::custom(
                "serde has no Deserialize that owns a byte array",
            )),
            Ty::Option(inner) => deserializer.deserialize_option(OptionVisitor(self.at(*inner))),
            Ty::Seq(inner) => deserializer.deserialize_seq(SeqVisitor(self.at(*inner))),
            Ty::Tuple(items) => deserializer.deserialize_tuple(
                items.len(),
                TupleVisitor {
                    seed: self,
                    items,
                    expecting: Text::Tuple(items.len()),
                },
            ),
            Ty::Map(key, value) => {
                deserializer.deserialize_map(MapVisitor(self.at(*key), self.at(*value)))
            }
            Ty::UnitStruct { name, class } => deserializer.deserialize_unit_struct(
                name,
                UnitStructVisitor {
                    name,
                    class: *class,
                },
            ),
            Ty::NewtypeStruct { name, inner } => {
                deserializer.deserialize_newtype_struct(name, NewtypeVisitor(self.at(*inner), name))
            }
            Ty::TupleStruct { name, items } => deserializer.deserialize_tuple_struct(
                name,
                items.len(),
                TupleVisitor {
                    seed: self,
                    items,
                    expecting: Text::TupleStruct(name),
                },
            ),
            Ty::Struct {
                name,
                class,
                fields,
                types,
            } => deserializer.deserialize_struct(
                name,
                fields,
                StructVisitor {
                    seed: self,
                    class: *class,
                    fields,
                    types,
                    expecting: Text::Struct(name),
                },
            ),
            Ty::Enum {
                name,
                variants,
                kinds,
            } => deserializer.deserialize_enum(
                name,
                variants,
                EnumVisitor {
                    seed: self,
                    name,
                    variants,
                    kinds,
                },
            ),
        }
    }
}

/// What a visitor expects, as serde's impl or `serde_derive` writes it.
#[derive(Clone, Copy)]
enum Text<'a> {
    Tuple(usize),
    TupleStruct(&'a str),
    TupleVariant(&'a str, &'a str),
    Struct(&'a str),
    StructVariant(&'a str, &'a str),
}

impl fmt::Display for Text<'_> {
    fn fmt(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        match self {
            Self::Tuple(len) => write!(formatter, "a tuple of size {len}"),
            Self::TupleStruct(name) => write!(formatter, "tuple struct {name}"),
            Self::TupleVariant(name, variant) => {
                write!(formatter, "tuple variant {name}::{variant}")
            }
            Self::Struct(name) => write!(formatter, "struct {name}"),
            Self::StructVariant(name, variant) => {
                write!(formatter, "struct variant {name}::{variant}")
            }
        }
    }
}

impl Text<'_> {
    /// What `invalid_length` says was expected, when a sequence ends before
    /// `count` elements: serde's tuple impl writes what it expects, and
    /// `serde_derive` adds how many elements.
    fn length(self, count: usize) -> String {
        match self {
            Self::Tuple(_) => self.to_string(),
            _ if count == 1 => format!("{self} with 1 element"),
            _ => format!("{self} with {count} elements"),
        }
    }
}

struct OptionVisitor<'m>(Typed<'m>);

impl<'de> Visitor<'de> for OptionVisitor<'_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("option")
    }

    fn visit_unit<E>(self) -> Result<Data, E> {
        Ok(Data::Null)
    }

    fn visit_none<E>(self) -> Result<Data, E> {
        Ok(Data::Null)
    }

    fn visit_some<D: Deserializer<'de>>(self, deserializer: D) -> Result<Data, D::Error> {
        self.0.deserialize(deserializer)
    }
}

struct SeqVisitor<'m>(Typed<'m>);

impl<'de> Visitor<'de> for SeqVisitor<'_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("a sequence")
    }

    fn visit_seq<A: SeqAccess<'de>>(self, mut items: A) -> Result<Data, A::Error> {
        let mut array = Vec::new();
        while let Some(item) = items.next_element_seed(self.0)? {
            array.push(item);
        }
        Ok(Data::Array(array))
    }
}

/// A tuple, a tuple struct, or a tuple variant: its items, in order.
struct TupleVisitor<'m, 'a> {
    pub seed: Typed<'m>,
    pub items: &'a [usize],
    expecting: Text<'a>,
}

impl<'de> Visitor<'de> for TupleVisitor<'_, '_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        write!(formatter, "{}", self.expecting)
    }

    fn visit_seq<A: SeqAccess<'de>>(self, mut items: A) -> Result<Data, A::Error> {
        let mut array = Vec::with_capacity(self.items.len());
        for (index, ty) in self.items.iter().enumerate() {
            let Some(item) = items.next_element_seed(self.seed.at(*ty))? else {
                let expected = self.expecting.length(self.items.len());
                return Err(de::Error::invalid_length(index, &expected.as_str()));
            };
            array.push(item);
        }
        Ok(Data::Array(array))
    }
}

struct MapVisitor<'m>(Typed<'m>, Typed<'m>);

impl<'de> Visitor<'de> for MapVisitor<'_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("a map")
    }

    fn visit_map<A: MapAccess<'de>>(self, mut pairs: A) -> Result<Data, A::Error> {
        let mut hash = Vec::new();
        while let Some(pair) = pairs.next_entry_seed(self.0, self.1)? {
            hash.push(pair);
        }
        Ok(Data::Hash(hash))
    }
}

struct UnitStructVisitor<'a> {
    pub name: &'a str,
    pub class: usize,
}

impl Visitor<'_> for UnitStructVisitor<'_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        write!(formatter, "unit struct {}", self.name)
    }

    fn visit_unit<E>(self) -> Result<Data, E> {
        Ok(Data::Struct(self.class, Vec::new()))
    }
}

/// A newtype struct is the value it wraps, read from the deserializer kdl
/// hands over, or from the first element of a sequence.
struct NewtypeVisitor<'m, 'a>(Typed<'m>, &'a str);

impl<'de> Visitor<'de> for NewtypeVisitor<'_, '_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        write!(formatter, "tuple struct {}", self.1)
    }

    fn visit_newtype_struct<D: Deserializer<'de>>(self, deserializer: D) -> Result<Data, D::Error> {
        self.0.deserialize(deserializer)
    }

    fn visit_seq<A: SeqAccess<'de>>(self, mut items: A) -> Result<Data, A::Error> {
        let Some(item) = items.next_element_seed(self.0)? else {
            let expected = Text::TupleStruct(self.1).length(1);
            return Err(de::Error::invalid_length(0, &expected.as_str()));
        };
        Ok(item)
    }
}

/// A struct or a struct variant: its fields, by name from a map or in
/// order from a sequence.
struct StructVisitor<'m, 'a> {
    pub seed: Typed<'m>,
    pub class: usize,
    pub fields: &'static [&'static str],
    pub types: &'a [usize],
    expecting: Text<'a>,
}

impl<'de> Visitor<'de> for StructVisitor<'_, '_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        write!(formatter, "{}", self.expecting)
    }

    fn visit_seq<A: SeqAccess<'de>>(self, mut items: A) -> Result<Data, A::Error> {
        let mut values = Vec::with_capacity(self.types.len());
        for (index, ty) in self.types.iter().enumerate() {
            let Some(item) = items.next_element_seed(self.seed.at(*ty))? else {
                let expected = self.expecting.length(self.types.len());
                return Err(de::Error::invalid_length(index, &expected.as_str()));
            };
            values.push(item);
        }
        Ok(Data::Struct(self.class, values))
    }

    fn visit_map<A: MapAccess<'de>>(self, mut pairs: A) -> Result<Data, A::Error> {
        let mut values: Vec<Option<Data>> = self.types.iter().map(|_| None).collect();
        while let Some(field) = pairs.next_key_seed(FieldSeed(self.fields))? {
            let Some(index) = field else {
                pairs.next_value::<IgnoredAny>()?;
                continue;
            };
            if values[index].is_some() {
                return Err(de::Error::duplicate_field(self.fields[index]));
            }
            values[index] = Some(pairs.next_value_seed(self.seed.at(self.types[index]))?);
        }
        let mut made = Vec::with_capacity(values.len());
        for (index, value) in values.into_iter().enumerate() {
            match value {
                Some(value) => made.push(value),
                None => made.push(self.missing(index)?),
            }
        }
        Ok(Data::Struct(self.class, made))
    }
}

impl StructVisitor<'_, '_> {
    /// What a field the input lacks becomes: `None` for an option, as
    /// serde's `missing_field` reads one, and its error for any other type.
    fn missing<E: de::Error>(&self, index: usize) -> Result<Data, E> {
        match self.seed.model.ty(self.types[index]) {
            Ty::Option(_) => Ok(Data::Null),
            _ => Err(de::Error::missing_field(self.fields[index])),
        }
    }
}

/// The name of a field, as the index of the field it names, or `None` for
/// one the struct does not have.
struct FieldSeed(&'static [&'static str]);

impl<'de> DeserializeSeed<'de> for FieldSeed {
    type Value = Option<usize>;

    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<Self::Value, D::Error> {
        deserializer.deserialize_identifier(self)
    }
}

impl Visitor<'_> for FieldSeed {
    type Value = Option<usize>;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("field identifier")
    }

    fn visit_u64<E>(self, value: u64) -> Result<Self::Value, E> {
        Ok(usize::try_from(value)
            .ok()
            .filter(|index| *index < self.0.len()))
    }

    fn visit_str<E>(self, value: &str) -> Result<Self::Value, E> {
        Ok(self.0.iter().position(|field| *field == value))
    }

    fn visit_bytes<E: de::Error>(self, value: &[u8]) -> Result<Self::Value, E> {
        self.visit_str(&String::from_utf8_lossy(value))
    }
}

/// The name of a variant, as its index, refusing one the enum does not
/// have.
struct VariantSeed(&'static [&'static str]);

impl<'de> DeserializeSeed<'de> for VariantSeed {
    type Value = usize;

    fn deserialize<D: Deserializer<'de>>(self, deserializer: D) -> Result<Self::Value, D::Error> {
        deserializer.deserialize_identifier(self)
    }
}

impl Visitor<'_> for VariantSeed {
    type Value = usize;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("variant identifier")
    }

    fn visit_u64<E: de::Error>(self, value: u64) -> Result<usize, E> {
        match usize::try_from(value) {
            Ok(index) if index < self.0.len() => Ok(index),
            _ => Err(de::Error::invalid_value(
                Unexpected::Unsigned(value),
                &format!("variant index 0 <= i < {}", self.0.len()).as_str(),
            )),
        }
    }

    fn visit_str<E: de::Error>(self, value: &str) -> Result<usize, E> {
        self.0
            .iter()
            .position(|variant| *variant == value)
            .ok_or_else(|| de::Error::unknown_variant(value, self.0))
    }

    fn visit_bytes<E: de::Error>(self, value: &[u8]) -> Result<usize, E> {
        self.visit_str(&String::from_utf8_lossy(value))
    }
}

struct EnumVisitor<'m, 'a> {
    pub seed: Typed<'m>,
    pub name: &'a str,
    pub variants: &'static [&'static str],
    pub kinds: &'a [Variant],
}

impl<'de> Visitor<'de> for EnumVisitor<'_, '_> {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        write!(formatter, "enum {}", self.name)
    }

    fn visit_enum<A: EnumAccess<'de>>(self, data: A) -> Result<Data, A::Error> {
        let (index, access) = data.variant_seed(VariantSeed(self.variants))?;
        let variant = self.variants[index];
        read_as(variant);
        match &self.kinds[index] {
            Variant::Unit => access.unit_variant().map(|()| Data::Symbol(variant)),
            Variant::Newtype(ty) => access
                .newtype_variant_seed(self.seed.at(*ty))
                .map(|held| Data::Variant(variant, Box::new(held))),
            Variant::Tuple(items) => access
                .tuple_variant(
                    items.len(),
                    TupleVisitor {
                        seed: self.seed,
                        items,
                        expecting: Text::TupleVariant(self.name, variant),
                    },
                )
                .map(|held| Data::Variant(variant, Box::new(held))),
            Variant::Struct {
                class,
                fields,
                types,
            } => access
                .struct_variant(
                    fields,
                    StructVisitor {
                        seed: self.seed,
                        class: *class,
                        fields,
                        types,
                        expecting: Text::StructVariant(self.name, variant),
                    },
                )
                .map(|held| Data::Variant(variant, Box::new(held))),
        }
    }
}

// SPDX-SnippetEnd
