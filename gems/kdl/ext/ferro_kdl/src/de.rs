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
//! (`doc/contributors/design/gems/kdl.md`, "Deserializing").

use std::fmt;
use std::vec;

use kdl::de;
use kdl::KdlDiagnostic;
use magnus::{function, prelude::*, Error, RArray, RHash, RModule, Ruby, TryConvert, Value};
use serde::de::{Deserialize, Deserializer, MapAccess, SeqAccess, Visitor};

use crate::error::{self, Fields};
use crate::{capture, document, gvl, stack, Panic};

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
/// fields `document.rs` sends for one, or `nil`, and its derived `Debug`
/// text (`src/de.rs:213-283`).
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

/// Gives `value` the `'static` lifetime that serde's constructors ask for.
///
/// serde's `missing_field`, `duplicate_field`, `unknown_field`, and
/// `unknown_variant` declare `&'static str` and `&'static [&'static str]`
/// parameters, but a Ruby String lives as long as its caller keeps it. Each
/// caller keeps `value` alive past its own call of serde's constructor, and
/// lets nothing of the reference escape that call.
const fn forged<T: ?Sized>(value: &T) -> &'static T {
    // SAFETY: serde_core 1.0.229 `src/de/mod.rs:245-298` only reads each of
    // these parameters, inside `format_args!`, and hands the formatted text
    // to kdl's `custom` (`src/de.rs:315-319`), which keeps a `String` made
    // from it (`Error::new`, `:224-232`). The reference is never stored,
    // never sent to another thread, and never returned from the caller, so
    // none outlives the `value` the caller holds.
    #[allow(unsafe_code)]
    unsafe {
        &*std::ptr::from_ref(value)
    }
}

/// Makes one of serde's constructors' errors as `described` gives it, with
/// any panic captured.
fn constructed(ruby: &Ruby, build: impl FnOnce() -> de::Error) -> Result<Value, Error> {
    let error = capture(build).map_err(|panic| panic.into_error(ruby))?;
    described(ruby, &error)
}

/// serde's `missing_field` (`src/de/mod.rs:289-291`).
fn error_missing_field(ruby: &Ruby, field: String) -> Result<Value, Error> {
    constructed(ruby, move || {
        <de::Error as serde::de::Error>::missing_field(forged(field.as_str()))
    })
}

/// serde's `duplicate_field` (`src/de/mod.rs:296-298`).
fn error_duplicate_field(ruby: &Ruby, field: String) -> Result<Value, Error> {
    constructed(ruby, move || {
        <de::Error as serde::de::Error>::duplicate_field(forged(field.as_str()))
    })
}

/// serde's `unknown_field` (`src/de/mod.rs:270-283`).
fn error_unknown_field(ruby: &Ruby, field: String, expected: Vec<String>) -> Result<Value, Error> {
    constructed(ruby, move || {
        let names: Vec<&'static str> = expected.iter().map(|name| forged(name.as_str())).collect();
        <de::Error as serde::de::Error>::unknown_field(&field, forged(names.as_slice()))
    })
}

/// serde's `unknown_variant` (`src/de/mod.rs:252-265`).
fn error_unknown_variant(
    ruby: &Ruby,
    variant: String,
    expected: Vec<String>,
) -> Result<Value, Error> {
    constructed(ruby, move || {
        let names: Vec<&'static str> = expected.iter().map(|name| forged(name.as_str())).collect();
        <de::Error as serde::de::Error>::unknown_variant(&variant, forged(names.as_slice()))
    })
}

/// serde's `invalid_length`, with `Expected`'s impl for `&str`
/// (`src/de/mod.rs:245-247`, `:499-503`).
fn error_invalid_length(ruby: &Ruby, len: usize, expected: String) -> Result<Value, Error> {
    constructed(ruby, move || {
        <de::Error as serde::de::Error>::invalid_length(len, &expected.as_str())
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
    )
}

#[cfg(test)]
mod tests {
    use std::thread;

    use kdl::de;

    use super::{dismantle, forged, Data, Parsed};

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

    /// The texts the Ruby tests pin for serde's provided constructors
    /// (`serde_core` 1.0.229 `src/de/mod.rs:245-298`), formatted by serde
    /// itself.
    #[test]
    fn serdes_constructors_print_as_the_ruby_tests_pin() {
        type Serde = dyn Fn() -> de::Error;
        let cases: Vec<(&Serde, &str)> = vec![
            (
                &|| serde::de::Error::missing_field("port"),
                "missing field `port`",
            ),
            (
                &|| serde::de::Error::duplicate_field("port"),
                "duplicate field `port`",
            ),
            (
                &|| serde::de::Error::unknown_field("prot", &[]),
                "unknown field `prot`, there are no fields",
            ),
            (
                &|| serde::de::Error::unknown_field("prot", &["port"]),
                "unknown field `prot`, expected `port`",
            ),
            (
                &|| serde::de::Error::unknown_field("prot", &["port", "host"]),
                "unknown field `prot`, expected `port` or `host`",
            ),
            (
                &|| serde::de::Error::unknown_field("prot", &["port", "host", "tls"]),
                "unknown field `prot`, expected one of `port`, `host`, `tls`",
            ),
            (
                &|| serde::de::Error::unknown_variant("x", &[]),
                "unknown variant `x`, there are no variants",
            ),
            (
                &|| serde::de::Error::unknown_variant("x", &["a", "b", "c"]),
                "unknown variant `x`, expected one of `a`, `b`, `c`",
            ),
            (
                &|| serde::de::Error::invalid_length(2, &"a tuple of 3"),
                "invalid length 2, expected a tuple of 3",
            ),
        ];
        for (build, text) in cases {
            let error = build();
            assert_eq!(error.to_string(), text);
            assert_eq!(
                format!("{error:?}"),
                format!(
                    "Error {{ msg: {text:?}, input: None, span: None, label: None, diagnostics: [] }}"
                )
            );
        }
    }

    /// A constructor's message is a `String` of its own, so the text it was
    /// made from can go before the error does (`forged`'s SAFETY).
    #[test]
    fn a_constructed_message_outlives_the_text_it_was_made_from() {
        let error = {
            let field = String::from("port");
            let names = [String::from("host"), String::from("tls")];
            let forged_names: Vec<&'static str> =
                names.iter().map(|name| forged(name.as_str())).collect();
            <de::Error as serde::de::Error>::unknown_field(
                forged(field.as_str()),
                forged(forged_names.as_slice()),
            )
        };
        assert_eq!(
            error.to_string(),
            "unknown field `port`, expected `host` or `tls`"
        );
    }
}
