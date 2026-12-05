// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `kdl::de` (kdl 6.7.1 `src/de.rs`) at Ruby's data: `from_str` (`:395`)
//! through the self-describing path, `deserialize_any`, and the crate's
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

use std::fmt;
use std::vec;

use kdl::de;
use kdl::KdlDiagnostic;
use magnus::{
    function, prelude::*, Error, RArray, RHash, RModule, Ruby, Symbol, TryConvert, Value,
};
use serde::de::{Deserialize, Deserializer, MapAccess, SeqAccess, Unexpected, Visitor};

use crate::error::{self, Fields};
use crate::{capture, diagnostic, document, gvl, stack, Panic};

/// A value of the document, as the Ruby value it becomes: what kdl hands a
/// visitor that takes whatever it is given (`src/de.rs:498-513`, `:572`,
/// `:767-792`). A KDL integer is 128 bits, and kdl hands it over as an
/// `i64`, a `u64`, or an `i128`, whichever holds it, so `Integer` holds
/// each of them. A map's keys are always text, since kdl hands over each
/// name as a `&str` (`:704`, `:1253-1256`).
#[derive(Debug, PartialEq)]
enum Data {
    Null,
    Bool(bool),
    Integer(i128),
    Float(f64),
    String(String),
    Array(Vec<Self>),
    Hash(Vec<(String, Self)>),
}

impl<'de> Deserialize<'de> for Data {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        deserializer.deserialize_any(DataVisitor)
    }
}

/// Takes every value kdl's `deserialize_any` hands over.
struct DataVisitor;

impl<'de> Visitor<'de> for DataVisitor {
    type Value = Data;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("any value of a KDL document")
    }

    fn visit_bool<E>(self, value: bool) -> Result<Data, E> {
        Ok(Data::Bool(value))
    }

    fn visit_i64<E>(self, value: i64) -> Result<Data, E> {
        Ok(Data::Integer(value.into()))
    }

    fn visit_u64<E>(self, value: u64) -> Result<Data, E> {
        Ok(Data::Integer(value.into()))
    }

    fn visit_i128<E>(self, value: i128) -> Result<Data, E> {
        Ok(Data::Integer(value))
    }

    fn visit_f64<E>(self, value: f64) -> Result<Data, E> {
        Ok(Data::Float(value))
    }

    fn visit_str<E>(self, value: &str) -> Result<Data, E> {
        Ok(Data::String(value.to_owned()))
    }

    fn visit_unit<E>(self) -> Result<Data, E> {
        Ok(Data::Null)
    }

    fn visit_seq<A: SeqAccess<'de>>(self, mut items: A) -> Result<Data, A::Error> {
        let mut array = Vec::new();
        while let Some(item) = items.next_element()? {
            array.push(item);
        }
        Ok(Data::Array(array))
    }

    fn visit_map<A: MapAccess<'de>>(self, mut pairs: A) -> Result<Data, A::Error> {
        let mut hash = Vec::new();
        while let Some((Key(key), value)) = pairs.next_entry()? {
            hash.push((key, value));
        }
        Ok(Data::Hash(hash))
    }
}

/// A key of a map, which kdl hands over as text.
struct Key(String);

impl<'de> Deserialize<'de> for Key {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        deserializer.deserialize_str(KeyVisitor)
    }
}

struct KeyVisitor;

impl Visitor<'_> for KeyVisitor {
    type Value = Key;

    fn expecting(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        formatter.write_str("the name of a node or a property")
    }

    fn visit_str<E>(self, value: &str) -> Result<Key, E> {
        Ok(Key(value.to_owned()))
    }
}

/// Takes `pending` apart without recursion: each value's items move into
/// the list before the value drops, so no value that drops holds another.
fn dismantle(mut pending: Vec<Data>) {
    while let Some(data) = pending.pop() {
        match data {
            Data::Array(items) => pending.extend(items),
            Data::Hash(pairs) => pending.extend(pairs.into_iter().map(|(_, value)| value)),
            Data::Null | Data::Bool(_) | Data::Integer(_) | Data::Float(_) | Data::String(_) => {}
        }
    }
}

/// What `from_str` deserialized, which drops without recursion wherever it
/// drops, a Ruby thread included, as when an interrupt raises before the
/// Ruby values are built.
struct Parsed(Data);

impl Parsed {
    /// The tree, taken out to be built.
    fn take(mut self) -> Data {
        std::mem::replace(&mut self.0, Data::Null)
    }
}

impl Drop for Parsed {
    fn drop(&mut self) {
        dismantle(vec![std::mem::replace(&mut self.0, Data::Null)]);
    }
}

/// The items of an Array or a Hash that are still to be built.
enum Rest {
    Array(vec::IntoIter<Data>),
    Hash(vec::IntoIter<(String, Data)>),
}

/// The items still to be built, from the outermost container in, which
/// drop without recursion when a build stops early.
struct Pending(Vec<Rest>);

impl Drop for Pending {
    fn drop(&mut self) {
        let mut left = Vec::new();
        for rest in self.0.drain(..) {
            match rest {
                Rest::Array(items) => left.extend(items),
                Rest::Hash(pairs) => left.extend(pairs.map(|(_, value)| value)),
            }
        }
        dismantle(left);
    }
}

/// The Ruby value `data` becomes, with its items still to be built: an
/// empty Array or Hash for a container, whose items follow.
fn shallow(ruby: &Ruby, data: Data) -> (Value, Option<Rest>) {
    match data {
        Data::Null => (ruby.qnil().as_value(), None),
        Data::Bool(value) => (ruby.into_value(value), None),
        Data::Integer(value) => (ruby.into_value(value), None),
        Data::Float(value) => (ruby.into_value(value), None),
        Data::String(value) => (ruby.str_new(&value).as_value(), None),
        Data::Array(items) => (
            ruby.ary_new_capa(items.len()).as_value(),
            Some(Rest::Array(items.into_iter())),
        ),
        Data::Hash(pairs) => (
            ruby.hash_new().as_value(),
            Some(Rest::Hash(pairs.into_iter())),
        ),
    }
}

/// Builds the Ruby value `parsed` stands for, without recursion. Each
/// container goes into its parent before its own items are built, so every
/// Ruby value made is reachable from the root, and the containers being
/// filled are kept in a Ruby Array, which the garbage collector marks and
/// compaction updates.
fn build(ruby: &Ruby, parsed: Parsed) -> Result<Value, Error> {
    let (root, rest) = shallow(ruby, parsed.take());
    let open = ruby.ary_new();
    let mut pending = Pending(Vec::new());
    if let Some(rest) = rest {
        open.push(root)?;
        pending.0.push(rest);
    }
    while let Some(rest) = pending.0.last_mut() {
        let next = match rest {
            Rest::Array(items) => items.next().map(|item| (None, item)),
            Rest::Hash(pairs) => pairs.next().map(|(key, item)| (Some(key), item)),
        };
        let Some((key, item)) = next else {
            pending.0.pop();
            open.pop::<Value>()?;
            continue;
        };
        let (value, inner) = shallow(ruby, item);
        let container = open.entry::<Value>(-1)?;
        match key {
            None => RArray::try_convert(container)?.push(value)?,
            Some(key) => RHash::try_convert(container)?.aset(ruby.str_new(&key), value)?,
        }
        if let Some(inner) = inner {
            open.push(value)?;
            pending.0.push(inner);
        }
    }
    Ok(root)
}

/// What Ruby makes a `De::Error` from: its `Display` text, its `span` as
/// `[offset, length]` or `nil`, its `diagnostic` as the input and the six
/// fields `document.rs` sends for one, or `nil`, its derived `Debug` text
/// (`src/de.rs:213-283`), and what miette's `Diagnostic` answers for it
/// (`:287-313`), as `diagnostic.rs` gives it.
fn described(ruby: &Ruby, error: &de::Error) -> Result<Value, Error> {
    let (message, span, diagnostic, debug) = capture(|| {
        (
            error.to_string(),
            error.span(),
            error.diagnostic(),
            format!("{error:?}"),
        )
    })
    .map_err(|panic| panic.into_error(ruby))?;
    let span = span.map_or_else(
        || ruby.qnil().as_value(),
        |span| {
            ruby.ary_new_from_values(&[ruby.into_value(span.offset()), ruby.into_value(span.len())])
                .as_value()
        },
    );
    let diagnostic = diagnostic.map_or_else(
        || ruby.qnil().as_value(),
        |diagnostic: KdlDiagnostic| {
            ruby.ary_new_from_values(&[
                ruby.str_new(&diagnostic.input).as_value(),
                document::diagnostic(ruby, &diagnostic),
            ])
            .as_value()
        },
    );
    Ok(ruby
        .ary_new_from_values(&[
            ruby.str_new(&message).as_value(),
            span,
            diagnostic,
            ruby.str_new(&debug).as_value(),
            diagnostic::answers(ruby, error)?,
        ])
        .as_value())
}

/// `de::from_str` (`src/de.rs:395`), deserializing any value: the Hash a
/// document becomes, or the error as `described` gives it.
fn from_str(ruby: &Ruby, text: String) -> Result<Value, Error> {
    let outcome = gvl::released(ruby, move || {
        stack::deep(|| de::from_str::<Data>(&text).map(Parsed))
    })?
    .and_then(|outcome| outcome)
    .map_err(|panic| panic.into_error(ruby))?;
    match outcome {
        Ok(parsed) => build(ruby, parsed),
        Err(error) => described(ruby, &error),
    }
}

/// `From<KdlError> for de::Error` (`src/de.rs:321-334`), from the fields of
/// the `KdlError` Ruby holds.
fn error_from(ruby: &Ruby, input: String, diagnostics: Vec<Fields>) -> Result<Value, Error> {
    let error = error::kdl_error(ruby, input, diagnostics)?;
    let converted =
        capture(|| de::Error::from(error)).map_err(|panic: Panic| panic.into_error(ruby))?;
    described(ruby, &converted)
}

/// serde's `de::Error::custom` for kdl's error (`src/de.rs:315-319`), which
/// holds only the message.
fn error_custom(ruby: &Ruby, message: String) -> Result<Value, Error> {
    let error = capture(|| <de::Error as serde::de::Error>::custom(message))
        .map_err(|panic| panic.into_error(ruby))?;
    described(ruby, &error)
}

// SPDX-SnippetBegin
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetCopyrightText: Erick Tryzelaar <erick.tryzelaar@gmail.com>, David Tolnay <dtolnay@gmail.com>
// SPDX-SnippetComment: The texts of serde_core 1.0.229 src/de/mod.rs:245-298
//   (invalid_length, unknown_variant, unknown_field, missing_field,
//   duplicate_field), OneOf at :2333-2355, and Expected for &str at
//   :499-503, with each parameter owned by Ruby's String rather than
//   'static, and with OneOf's empty case written out instead of panicking.

/// serde's `invalid_length` (`src/de/mod.rs:245-247`), with `expected`
/// printed as `Expected` for `&str` prints it (`:499-503`).
fn invalid_length(len: usize, expected: &str) -> de::Error {
    serde::de::Error::custom(format_args!("invalid length {len}, expected {expected}"))
}

/// serde's `unknown_variant` (`src/de/mod.rs:252-265`).
fn unknown_variant(variant: &str, expected: &[String]) -> de::Error {
    if expected.is_empty() {
        serde::de::Error::custom(format_args!(
            "unknown variant `{variant}`, there are no variants"
        ))
    } else {
        serde::de::Error::custom(format_args!(
            "unknown variant `{variant}`, expected {}",
            OneOf { names: expected }
        ))
    }
}

/// serde's `unknown_field` (`src/de/mod.rs:270-283`).
fn unknown_field(field: &str, expected: &[String]) -> de::Error {
    if expected.is_empty() {
        serde::de::Error::custom(format_args!("unknown field `{field}`, there are no fields"))
    } else {
        serde::de::Error::custom(format_args!(
            "unknown field `{field}`, expected {}",
            OneOf { names: expected }
        ))
    }
}

/// serde's `missing_field` (`src/de/mod.rs:289-291`).
fn missing_field(field: &str) -> de::Error {
    serde::de::Error::custom(format_args!("missing field `{field}`"))
}

/// serde's `duplicate_field` (`src/de/mod.rs:296-298`).
fn duplicate_field(field: &str) -> de::Error {
    serde::de::Error::custom(format_args!("duplicate field `{field}`"))
}

/// serde's `OneOf` (`src/de/mod.rs:2333-2355`), used in error messages:
///
/// - expected `a`
/// - expected `a` or `b`
/// - expected one of `a`, `b`, `c`
///
/// serde panics on an empty slice (`:2340`), since its callers handle that
/// case first; this prints nothing for it.
struct OneOf<'a> {
    names: &'a [String],
}

impl fmt::Display for OneOf<'_> {
    fn fmt(&self, formatter: &mut fmt::Formatter) -> fmt::Result {
        match self.names {
            [] => Ok(()),
            [only] => write!(formatter, "`{only}`"),
            [first, second] => write!(formatter, "`{first}` or `{second}`"),
            names => {
                formatter.write_str("one of ")?;
                for (i, alt) in names.iter().enumerate() {
                    if i > 0 {
                        formatter.write_str(", ")?;
                    }
                    write!(formatter, "`{alt}`")?;
                }
                Ok(())
            }
        }
    }
}
// SPDX-SnippetEnd

/// Makes one of serde's constructors' errors as `described` gives it, with
/// any panic captured.
fn constructed(ruby: &Ruby, build: impl FnOnce() -> de::Error) -> Result<Value, Error> {
    let error = capture(build).map_err(|panic| panic.into_error(ruby))?;
    described(ruby, &error)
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

/// serde's `Unexpected` (`serde_core` 1.0.229 `src/de/mod.rs:338-399`), with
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

/// serde's own `invalid_type` (`serde_core` 1.0.229 `src/de/mod.rs:213-215`)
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

/// serde's own `invalid_value` (`serde_core` 1.0.229 `src/de/mod.rs:231-233`)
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

pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("de_from_str", function!(from_str, 1))?;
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

#[cfg(test)]
mod tests {
    use std::thread;

    use kdl::de;

    use super::{
        dismantle, duplicate_field, invalid_length, missing_field, unknown_field, unknown_variant,
        Data, OneOf, Parsed,
    };

    fn from_str(text: &str) -> Data {
        de::from_str::<Data>(text).unwrap()
    }

    fn hash(pairs: Vec<(&str, Data)>) -> Data {
        Data::Hash(
            pairs
                .into_iter()
                .map(|(key, value)| (key.to_owned(), value))
                .collect(),
        )
    }

    /// The shapes the crate's `deserialize_any` hands a visitor, which the
    /// Ruby tests pin as the Ruby values they become.
    #[test]
    fn the_visitor_takes_each_shape_kdl_hands_it() {
        assert_eq!(
            from_str("flag\none 1\nmany 1 #null\nprops a=#true\nkids { x 1.5 }\nr a\nr b"),
            hash(vec![
                ("flag", Data::Bool(true)),
                ("one", Data::Integer(1)),
                ("many", Data::Array(vec![Data::Integer(1), Data::Null])),
                ("props", hash(vec![("a", Data::Bool(true))])),
                ("kids", hash(vec![("x", Data::Float(1.5))])),
                (
                    "r",
                    Data::Array(vec![
                        Data::String("a".to_owned()),
                        Data::String("b".to_owned())
                    ])
                ),
            ])
        );
    }

    /// kdl hands an integer over as an `i64`, a `u64`, or an `i128`
    /// (`src/de.rs:501-509`), and each keeps its value.
    #[test]
    fn integers_of_every_width_keep_their_value() {
        let text = format!(
            "a {}\nb {}\nc {}",
            i128::from(i64::MIN) - 1,
            u64::MAX,
            i128::from(u64::MAX) + 1
        );
        assert_eq!(
            from_str(&text),
            hash(vec![
                ("a", Data::Integer(i128::from(i64::MIN) - 1)),
                ("b", Data::Integer(i128::from(u64::MAX))),
                ("c", Data::Integer(i128::from(u64::MAX) + 1)),
            ])
        );
    }

    /// A tree 100,000 levels deep, built without recursion.
    fn nested(depth: usize) -> Data {
        let mut data = Data::Hash(Vec::new());
        for _ in 0..depth {
            data = Data::Hash(vec![("a".to_owned(), data)]);
        }
        data
    }

    /// The derived `Drop` recurses once per level, so a thread with a
    /// 64 KiB stack could not drop a tree 100,000 levels deep.
    #[test]
    fn a_tree_drops_without_recursion() {
        let trees = (Parsed(nested(100_000)), nested(100_000));
        let dropped = thread::Builder::new()
            .stack_size(64 << 10)
            .spawn(move || {
                let (parsed, data) = trees;
                drop(parsed);
                dismantle(vec![data]);
            })
            .unwrap()
            .join();
        assert!(dropped.is_ok());
    }

    /// The `Debug` texts the Ruby tests pin, of an error made from a
    /// `KdlError` and of serde's `custom` error.
    #[test]
    fn the_errors_print_as_the_ruby_tests_pin() {
        let error = de::from_str::<Data>("foo 1.").unwrap_err();
        assert_eq!(error.to_string(), "Failed to parse KDL document");
        assert!(format!("{error:?}").starts_with(
            "Error { msg: \"Failed to parse KDL document\", input: Some(\"foo 1.\"), span: Some(SourceSpan { offset: SourceOffset(4), length: 2 }), label: Some(\"not float\"), diagnostics: [KdlDiagnostic {"
        ));
        let custom = <de::Error as serde::de::Error>::custom("expected a port");
        assert_eq!(
            format!("{custom:?}"),
            "Error { msg: \"expected a port\", input: None, span: None, label: None, diagnostics: [] }"
        );
    }

    /// Each message the gem builds is the `Display` text of `serde_core`'s own
    /// method called on kdl's error, for every branch of serde's `OneOf`, so
    /// a serde release that rewords one fails here.
    #[test]
    fn each_message_is_what_serdes_own_method_prints() {
        use serde::de::Error as _;

        fn owned(names: &[&str]) -> Vec<String> {
            names.iter().map(|name| (*name).to_owned()).collect()
        }
        fn same(ours: &de::Error, serdes: &de::Error) {
            assert_eq!(ours.to_string(), serdes.to_string());
            assert_eq!(format!("{ours:?}"), format!("{serdes:?}"));
        }

        same(&missing_field("port"), &de::Error::missing_field("port"));
        same(
            &duplicate_field("port"),
            &de::Error::duplicate_field("port"),
        );
        same(
            &invalid_length(2, "a tuple of 3"),
            &de::Error::invalid_length(2, &"a tuple of 3"),
        );
        let lists: [&'static [&'static str]; 4] =
            [&[], &["port"], &["port", "host"], &["port", "host", "tls"]];
        for names in lists {
            same(
                &unknown_field("prot", &owned(names)),
                &de::Error::unknown_field("prot", names),
            );
            same(
                &unknown_variant("x", &owned(names)),
                &de::Error::unknown_variant("x", names),
            );
        }
    }

    /// `OneOf` prints nothing for no names, where serde panics, since both
    /// constructors that use it handle that case first.
    #[test]
    fn one_of_prints_nothing_for_no_names() {
        assert_eq!(OneOf { names: &[] }.to_string(), "");
    }
}
