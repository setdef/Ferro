// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: Apache-2.0

//! `KdlValue` (kdl 6.7.1 `src/value.rs`) and the conversions the gem's
//! other values share.
//!
//! Ruby holds a `KdlValue` as a frozen variant object, and the native layer
//! reads one as `[tag, field]`: the tag is the variant's place in the
//! enum's declaration (`String` 0, `Integer` 1, `Float` 2, `Bool` 3, `Null`
//! 4), which is also the order the derived `PartialOrd` sorts them in. The
//! functions here rebuild the crate's value from that pair and call the
//! crate's own methods on it, so what Ruby answers cannot drift from the
//! crate (`docs/contributors/design/gems/kdl.md`, "Values").

use std::cmp::Ordering;

use kdl::KdlValue;
use magnus::{function, prelude::*, Error, RModule, Ruby, TryConvert, Value};

use crate::{capture, digest};

/// A variant of `KdlValue`, as Ruby names it by position.
const STRING: usize = 0;
const INTEGER: usize = 1;
const FLOAT: usize = 2;
const BOOL: usize = 3;
const NULL: usize = 4;

/// The value `pair` stands for, `[tag, field]`, or the error magnus raises
/// for a field that is not what its variant holds.
pub fn value_of((tag, field): (usize, Value)) -> Result<KdlValue, Error> {
    Ok(match tag {
        STRING => KdlValue::String(String::try_convert(field)?),
        INTEGER => KdlValue::Integer(i128::try_convert(field)?),
        FLOAT => KdlValue::Float(f64::try_convert(field)?),
        BOOL => KdlValue::Bool(bool::try_convert(field)?),
        _ => KdlValue::Null,
    })
}

/// `value` as Ruby reads a `KdlValue` from the native layer: `[tag, field]`,
/// with the field a new String, an Integer, a Float, `true` or `false`, or
/// `nil` for `Null`.
pub fn parts(ruby: &Ruby, value: &KdlValue) -> Value {
    let (tag, field) = match value {
        KdlValue::String(text) => (STRING, ruby.str_new(text).as_value()),
        KdlValue::Integer(integer) => (INTEGER, ruby.into_value(*integer)),
        KdlValue::Float(float) => (FLOAT, ruby.into_value(*float)),
        KdlValue::Bool(boolean) => (BOOL, ruby.into_value(*boolean)),
        KdlValue::Null => (NULL, ruby.qnil().as_value()),
    };
    ruby.ary_new_from_values(&[ruby.into_value(tag), field])
        .as_value()
}

/// Runs a call into kdl, raising a caught panic as the gem's base `Error`.
fn guarded<T>(ruby: &Ruby, call: impl FnOnce() -> T) -> Result<T, Error> {
    capture(call).map_err(|panic| panic.into_error(ruby))
}

/// `text`, as magnus converts a String for Rust's `String` (the encoding
/// rules of `docs/contributors/design/gems/kdl.md`, "Strings and
/// encodings"): a new String in UTF-8.
const fn text(text: String) -> String {
    text
}

/// `integer`, converted to Rust's `i128` and back: the Integer itself, or
/// the `RangeError` magnus raises for one outside `i128`.
const fn i128_of(integer: i128) -> i128 {
    integer
}

/// `KdlValue`'s `Display` (`src/value.rs:132-154`).
fn to_s(ruby: &Ruby, value: (usize, Value)) -> Result<String, Error> {
    let value = value_of(value)?;
    guarded(ruby, || value.to_string())
}

/// `KdlValue`'s `Debug` (`src/value.rs:4`).
fn debug(ruby: &Ruby, value: (usize, Value)) -> Result<String, Error> {
    let value = value_of(value)?;
    guarded(ruby, || format!("{value:?}"))
}

/// `KdlValue`'s `PartialEq` (`src/value.rs:36-46`), which compares NaN as 0.0
/// and an infinity as the largest finite Float.
fn eq(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    let (left, right) = (value_of(left)?, value_of(right)?);
    guarded(ruby, || left == right)
}

/// `KdlValue`'s `Hash` (`src/value.rs:50-65`), through std's default hasher.
fn hash(ruby: &Ruby, value: (usize, Value)) -> Result<i64, Error> {
    let value = value_of(value)?;
    guarded(ruby, || digest(&value))
}

/// What `partial_cmp` answers, as `-1`, `0`, or `1`, or `nil` for `None`.
const fn order(ordering: Option<Ordering>) -> Option<i8> {
    match ordering {
        Some(Ordering::Less) => Some(-1),
        Some(Ordering::Equal) => Some(0),
        Some(Ordering::Greater) => Some(1),
        None => None,
    }
}

/// `KdlValue`'s derived `PartialOrd::partial_cmp` (`src/value.rs:4`).
fn partial_cmp(
    ruby: &Ruby,
    left: (usize, Value),
    right: (usize, Value),
) -> Result<Option<i8>, Error> {
    let (left, right) = (value_of(left)?, value_of(right)?);
    guarded(ruby, || order(left.partial_cmp(&right)))
}

/// `PartialOrd::lt`, `le`, `gt`, or `ge` of the two values.
fn compare(
    ruby: &Ruby,
    left: (usize, Value),
    right: (usize, Value),
    operator: fn(&KdlValue, &KdlValue) -> bool,
) -> Result<bool, Error> {
    let (left, right) = (value_of(left)?, value_of(right)?);
    guarded(ruby, || operator(&left, &right))
}

fn lt(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::lt)
}

fn le(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::le)
}

fn gt(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::gt)
}

fn ge(ruby: &Ruby, left: (usize, Value), right: (usize, Value)) -> Result<bool, Error> {
    compare(ruby, left, right, PartialOrd::ge)
}

/// Defines the functions on `Native` that `KdlValue` and the other values
/// use.
pub fn define(_ruby: &Ruby, native: RModule) -> Result<(), Error> {
    native.define_singleton_method("text", function!(text, 1))?;
    native.define_singleton_method("i128", function!(i128_of, 1))?;
    native.define_singleton_method("value_to_s", function!(to_s, 1))?;
    native.define_singleton_method("value_debug", function!(debug, 1))?;
    native.define_singleton_method("value_eq", function!(eq, 2))?;
    native.define_singleton_method("value_hash", function!(hash, 1))?;
    native.define_singleton_method("value_cmp", function!(partial_cmp, 2))?;
    native.define_singleton_method("value_lt", function!(lt, 2))?;
    native.define_singleton_method("value_le", function!(le, 2))?;
    native.define_singleton_method("value_gt", function!(gt, 2))?;
    native.define_singleton_method("value_ge", function!(ge, 2))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::cmp::Ordering;

    use kdl::KdlValue;

    use super::order;

    /// One line of `test/fixtures/value_pairs.txt`: two values and what
    /// kdl 6.7.1 computes for them.
    struct Pair {
        left: KdlValue,
        right: KdlValue,
        eq: bool,
        cmp: Option<Ordering>,
        /// What `lt`, `le`, `gt`, and `ge` answer, in that order.
        operators: [bool; 4],
    }

    /// A value written as `S:text`, `I:number`, `F:number`, `B:bool`, or
    /// `N`. A Float is a number, or `nan`, `inf`, `-inf`, `max`, or `-max`.
    fn value(token: &str) -> KdlValue {
        let (kind, rest) = token.split_once(':').unwrap_or((token, ""));
        match kind {
            "S" => KdlValue::String(rest.to_owned()),
            "I" => KdlValue::Integer(rest.parse().unwrap()),
            "F" => KdlValue::Float(match rest {
                "nan" => f64::NAN,
                "inf" => f64::INFINITY,
                "-inf" => f64::NEG_INFINITY,
                "max" => f64::MAX,
                "-max" => -f64::MAX,
                number => number.parse().unwrap(),
            }),
            "B" => KdlValue::Bool(rest.parse().unwrap()),
            "N" => KdlValue::Null,
            other => panic!("unknown value kind {other}"),
        }
    }

    fn pairs() -> Vec<Pair> {
        include_str!("../../../test/fixtures/value_pairs.txt")
            .lines()
            .filter(|line| !line.starts_with('#') && !line.is_empty())
            .map(|line| {
                let columns: Vec<&str> = line.split_whitespace().collect();
                let flag = |index: usize| columns[index].parse::<bool>().unwrap();
                Pair {
                    left: value(columns[0]),
                    right: value(columns[1]),
                    eq: flag(2),
                    cmp: match columns[3] {
                        "less" => Some(Ordering::Less),
                        "equal" => Some(Ordering::Equal),
                        "greater" => Some(Ordering::Greater),
                        "none" => None,
                        other => panic!("unknown order {other}"),
                    },
                    operators: [flag(4), flag(5), flag(6), flag(7)],
                }
            })
            .collect()
    }

    /// The table the Ruby tests read is what kdl 6.7.1 computes, and the
    /// gem's `==`, `<=>`, and operators answer from the same calls.
    #[test]
    fn the_pairs_table_is_what_kdl_computes() {
        let pairs = pairs();
        assert!(pairs.len() > 60, "{} pairs", pairs.len());
        for pair in pairs {
            let shown = format!("{:?} and {:?}", pair.left, pair.right);
            assert_eq!(pair.left == pair.right, pair.eq, "== of {shown}");
            assert_eq!(
                pair.left.partial_cmp(&pair.right),
                pair.cmp,
                "cmp of {shown}"
            );
            let operators = [
                pair.left.lt(&pair.right),
                pair.left.le(&pair.right),
                pair.left.gt(&pair.right),
                pair.left.ge(&pair.right),
            ];
            assert_eq!(operators, pair.operators, "lt, le, gt, ge of {shown}");
        }
    }

    /// Equal values hash alike, which `eql?` and `hash` rely on, though
    /// the crate normalizes only for `==` and `Hash`, not for ordering.
    #[test]
    fn equal_values_hash_alike() {
        for pair in pairs().into_iter().filter(|pair| pair.eq) {
            assert_eq!(
                crate::digest(&pair.left),
                crate::digest(&pair.right),
                "hash of {:?} and {:?}",
                pair.left,
                pair.right
            );
        }
    }

    #[test]
    fn order_names_each_ordering_and_none() {
        assert_eq!(order(Some(Ordering::Less)), Some(-1));
        assert_eq!(order(Some(Ordering::Equal)), Some(0));
        assert_eq!(order(Some(Ordering::Greater)), Some(1));
        assert_eq!(order(None), None);
    }

    /// The i128 ends the Ruby tests use are the crate's own, and print as
    /// the crate prints them.
    #[test]
    fn an_integer_prints_at_both_ends_of_i128() {
        assert_eq!(
            KdlValue::Integer(i128::MAX).to_string(),
            "170141183460469231731687303715884105727"
        );
        assert_eq!(
            KdlValue::Integer(i128::MIN).to_string(),
            "-170141183460469231731687303715884105728"
        );
    }

    /// `Display` writes what the crate writes for each variant.
    #[test]
    fn display_writes_kdl_text() {
        let text = |value: KdlValue| value.to_string();
        assert_eq!(text(KdlValue::String("a b".into())), "\"a b\"");
        assert_eq!(text(KdlValue::String("ab".into())), "ab");
        assert_eq!(text(KdlValue::String(String::new())), "\"\"");
        assert_eq!(text(KdlValue::String("true".into())), "\"true\"");
        assert_eq!(
            text(KdlValue::String("a\"\\\n\r\t\u{8}\u{c}".into())),
            "\"a\\\"\\\\\\n\\r\\t\\b\\f\""
        );
        assert_eq!(text(KdlValue::Integer(-7)), "-7");
        assert_eq!(text(KdlValue::Float(1.0)), "1.0");
        assert_eq!(text(KdlValue::Float(1.5e300)), "1.5e300");
        assert_eq!(text(KdlValue::Float(f64::INFINITY)), "#inf");
        assert_eq!(text(KdlValue::Float(f64::NEG_INFINITY)), "#-inf");
        assert_eq!(text(KdlValue::Float(f64::NAN)), "#nan");
        assert_eq!(text(KdlValue::Bool(true)), "#true");
        assert_eq!(text(KdlValue::Bool(false)), "#false");
        assert_eq!(text(KdlValue::Null), "#null");
    }
}
