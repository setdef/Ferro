// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `date` module does without calling Ruby.

use time::{Date, SignedDuration, Weekday};

use crate::calendar::unknown;
use crate::Failure;

// SPDX-SnippetBegin
// SPDX-SnippetCopyrightText: Jacob Pratt et al.
// SPDX-License-Identifier: MIT OR Apache-2.0
// SPDX-SnippetComment: the panic messages of time 0.3.55's Date operators
//   (src/date.rs:660-750, :1661-1737) and the conditions of its private
//   checked occurrence helpers (src/date.rs:1046-1108)

/// `Add<SignedDuration>` (`:1661-1672`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn add(date: Date, duration: SignedDuration) -> Result<Date, Failure> {
    date.checked_add(duration)
        .ok_or_else(|| Failure::Range("overflow adding duration to date".to_owned()))
}

/// `Sub<SignedDuration>` (`:1711-1722`).
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn sub(date: Date, duration: SignedDuration) -> Result<Date, Failure> {
    date.checked_sub(duration)
        .ok_or_else(|| Failure::Range("overflow subtracting duration from date".to_owned()))
}

/// The day difference of time's private `checked_next_occurrence`
/// (`:1049-1064`).
#[must_use]
pub const fn next_diff(date: Date, weekday: Weekday) -> i64 {
    match weekday as i8 - date.weekday() as i8 {
        1 | -6 => 1,
        2 | -5 => 2,
        3 | -4 => 3,
        4 | -3 => 4,
        5 | -2 => 5,
        6 | -1 => 6,
        _ => 7,
    }
}

/// `next_occurrence`, `prev_occurrence`, `nth_next_occurrence`, or
/// `nth_prev_occurrence` (`:660-750`), refused as time's `expect` would
/// panic: when the date leaves the supported range, or when `n` is zero.
///
/// # Errors
///
/// `RangeError` with time's panic text where time would panic.
pub fn occurrence(date: Date, name: &str, weekday: Weekday, n: u8) -> Result<Date, Failure> {
    let next = "overflow calculating the next occurrence of a weekday";
    let previous = "overflow calculating the previous occurrence of a weekday";
    let fits = |forward: bool, n: u8| {
        if n == 0 {
            return false;
        }
        // time's private `checked_prev_occurrence` (`:1069-1084`) mirrors
        // the next one: 6 back where the next is 1 ahead, 7 for the same day.
        let first = match (forward, next_diff(date, weekday)) {
            (true, diff) | (false, diff @ 7) => diff,
            (false, diff) => 7 - diff,
        };
        let step = date.checked_add(SignedDuration::days(if forward { first } else { -first }));
        let weeks = SignedDuration::weeks(i64::from(n) - 1);
        step.and_then(|step| {
            if forward {
                step.checked_add(weeks)
            } else {
                step.checked_sub(weeks)
            }
        })
        .is_some()
    };
    let refuse = |message: &str| Err(Failure::Range(message.to_owned()));
    match name {
        "next_occurrence" if fits(true, 1) => Ok(date.next_occurrence(weekday)),
        "prev_occurrence" if fits(false, 1) => Ok(date.prev_occurrence(weekday)),
        "nth_next_occurrence" if fits(true, n) => Ok(date.nth_next_occurrence(weekday, n)),
        "nth_prev_occurrence" if fits(false, n) => Ok(date.nth_prev_occurrence(weekday, n)),
        "next_occurrence" | "nth_next_occurrence" => refuse(next),
        "prev_occurrence" | "nth_prev_occurrence" => refuse(previous),
        other => Err(unknown("Date", other)),
    }
}

// SPDX-SnippetEnd

#[cfg(test)]
mod tests {
    use super::{add, occurrence, sub};
    use crate::{capture, Failure, Panic};
    use time::{Date, Month, SignedDuration, Weekday};

    fn panic_of(operation: impl FnOnce() -> Date) -> String {
        match capture(operation) {
            Err(Panic(message)) => message,
            Ok(value) => panic!("time did not panic: {value}"),
        }
    }

    fn refusal(result: Result<Date, Failure>) -> String {
        match result {
            Err(Failure::Range(message)) => message,
            other => panic!("not refused: {other:?}"),
        }
    }

    #[test]
    fn each_refusal_is_times_own_panic() {
        let max = Date::MAX;
        let min = Date::MIN;
        assert_eq!(
            refusal(add(max, SignedDuration::DAY)),
            panic_of(|| max + SignedDuration::DAY)
        );
        assert_eq!(
            refusal(sub(min, SignedDuration::DAY)),
            panic_of(|| min - SignedDuration::DAY)
        );
        for weekday in [Weekday::Monday, Weekday::Friday, Weekday::Sunday] {
            assert_eq!(
                refusal(occurrence(max, "next_occurrence", weekday, 0)),
                panic_of(|| max.next_occurrence(weekday))
            );
            assert_eq!(
                refusal(occurrence(min, "prev_occurrence", weekday, 0)),
                panic_of(|| min.prev_occurrence(weekday))
            );
            let near = max.checked_sub(SignedDuration::days(10)).unwrap();
            assert_eq!(
                refusal(occurrence(near, "nth_next_occurrence", weekday, 3)),
                panic_of(|| near.nth_next_occurrence(weekday, 3))
            );
            let date = Date::from_calendar_date(2023, Month::June, 25).unwrap();
            assert_eq!(
                refusal(occurrence(date, "nth_prev_occurrence", weekday, 0)),
                panic_of(|| date.nth_prev_occurrence(weekday, 0))
            );
        }
    }

    #[test]
    fn every_occurrence_time_computes_passes_through() {
        let date = Date::from_calendar_date(2023, Month::June, 25).unwrap();
        for weekday in [
            Weekday::Monday,
            Weekday::Tuesday,
            Weekday::Wednesday,
            Weekday::Thursday,
            Weekday::Friday,
            Weekday::Saturday,
            Weekday::Sunday,
        ] {
            assert_eq!(
                occurrence(date, "next_occurrence", weekday, 0).unwrap(),
                date.next_occurrence(weekday)
            );
            assert_eq!(
                occurrence(date, "prev_occurrence", weekday, 0).unwrap(),
                date.prev_occurrence(weekday)
            );
            for n in 1..=5 {
                assert_eq!(
                    occurrence(date, "nth_next_occurrence", weekday, n).unwrap(),
                    date.nth_next_occurrence(weekday, n)
                );
                assert_eq!(
                    occurrence(date, "nth_prev_occurrence", weekday, n).unwrap(),
                    date.nth_prev_occurrence(weekday, n)
                );
            }
        }
    }

    /// An occurrence method's name and a call of it on time's own date.
    type Call = (&'static str, Box<dyn Fn() -> Date>);

    /// Near either end of the range, every occurrence the gem refuses is
    /// one time panics on, and every one it lets through time computes.
    #[test]
    fn the_refusals_match_times_panics_at_both_ends() {
        let weekdays = [
            Weekday::Monday,
            Weekday::Tuesday,
            Weekday::Wednesday,
            Weekday::Thursday,
            Weekday::Friday,
            Weekday::Saturday,
            Weekday::Sunday,
        ];
        let ends = (0..21).flat_map(|days| {
            [
                Date::MIN.checked_add(SignedDuration::days(days)).unwrap(),
                Date::MAX.checked_sub(SignedDuration::days(days)).unwrap(),
            ]
        });
        for date in ends {
            for weekday in weekdays {
                for n in 0..=3 {
                    let real: [Call; 4] = [
                        (
                            "next_occurrence",
                            Box::new(move || date.next_occurrence(weekday)),
                        ),
                        (
                            "prev_occurrence",
                            Box::new(move || date.prev_occurrence(weekday)),
                        ),
                        (
                            "nth_next_occurrence",
                            Box::new(move || date.nth_next_occurrence(weekday, n)),
                        ),
                        (
                            "nth_prev_occurrence",
                            Box::new(move || date.nth_prev_occurrence(weekday, n)),
                        ),
                    ];
                    for (name, call) in real {
                        let ours =
                            occurrence(date, name, weekday, n).map_err(|failure| match failure {
                                Failure::Range(message) => message,
                                other => panic!("not refused: {other:?}"),
                            });
                        let theirs = capture(call).map_err(|Panic(message)| message);
                        assert_eq!(ours, theirs, "{date} {name} {weekday} {n}");
                    }
                }
            }
        }
    }
}
