// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: Apache-2.0

//! What `KdlValue`'s comparisons answer (kdl 6.7.1 `src/value.rs`).

use std::cmp::Ordering;

/// What `partial_cmp` answers, as `-1`, `0`, or `1`, or `nil` for `None`.
#[must_use]
pub const fn order(ordering: Option<Ordering>) -> Option<i8> {
    match ordering {
        Some(Ordering::Less) => Some(-1),
        Some(Ordering::Equal) => Some(0),
        Some(Ordering::Greater) => Some(1),
        None => None,
    }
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
