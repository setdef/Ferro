// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

/// A type of serde's data model.
///
/// `Any` is the self-describing value Ruby's data stands for; each other
/// kind is the one serde names, a child by its index in the `Model`, and a
/// struct by the index of the Ruby class its values are made of.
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
    #[must_use]
    pub fn ty(&self, index: usize) -> &Ty {
        &self.0[index]
    }
}

/// Every list of names kept so far, each once.
static LISTS: Mutex<BTreeSet<&'static [&'static str]>> = Mutex::new(BTreeSet::new());

/// The kept list of `names`.
///
/// `names` as serde takes a struct's fields or an enum's variants,
/// `&'static [&'static str]`: the list kept for those names, kept now if it
/// is new. serde's `deserialize_struct` takes the list as `'static`, so the
/// list lives as long as the process, as each name in it does; keeping each
/// distinct list once bounds that by the types a program describes.
///
/// A lock a panic poisoned still holds a set every list in which is whole,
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
