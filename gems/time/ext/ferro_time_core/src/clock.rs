// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! What the extension's `clock` module does without calling Ruby.

use time::Time;

/// One of the clock readers every type with a time shares.
#[must_use]
pub fn clock_int(time: Time, name: &str) -> Option<u32> {
    Some(match name {
        "hour" => time.hour().into(),
        "minute" => time.minute().into(),
        "second" => time.second().into(),
        "millisecond" => time.millisecond().into(),
        "microsecond" => time.microsecond(),
        "nanosecond" => time.nanosecond(),
        _ => return None,
    })
}

/// `as_hms`, `as_hms_milli`, `as_hms_micro`, or `as_hms_nano` (`:314-382`),
/// by the suffix after `hms`.
#[must_use]
pub fn clock_ints(time: Time, suffix: &str) -> Option<Vec<u32>> {
    Some(match suffix {
        "" => {
            let (h, m, s) = time.as_hms();
            vec![h.into(), m.into(), s.into()]
        }
        "_milli" => {
            let (h, m, s, ms) = time.as_hms_milli();
            vec![h.into(), m.into(), s.into(), ms.into()]
        }
        "_micro" => {
            let (h, m, s, us) = time.as_hms_micro();
            vec![h.into(), m.into(), s.into(), us]
        }
        "_nano" => {
            let (h, m, s, ns) = time.as_hms_nano();
            vec![h.into(), m.into(), s.into(), ns]
        }
        _ => return None,
    })
}
