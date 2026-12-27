// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! ISO 8601 with any configuration.
//!
//! `Iso8601<CONFIG>` takes its configuration as a const parameter, so
//! every configuration is its own compiled formatter, and there are about
//! 130,000. time formats an ISO 8601 value as its date, then its time, then
//! its offset, each part reading only its own fields
//! (time 0.3.55 `src/formatting/formattable.rs:908-960`,
//! `src/formatting/iso8601.rs`). So this module compiles each part on its
//! own, 12 date, 1,536 time, and 4 offset formatters, formats a value's
//! date, time, and offset with them, and adds the two rules that join the
//! parts. time writes the time's `T` when `!USE_SEPARATORS || FORMAT_DATE`
//! (`src/formatting/iso8601.rs:118-123`): always in the basic format, and in
//! the extended format only after a date. A time-only formatter already
//! writes the first case, so `format` adds the `T` for an extended time
//! after a date. The second rule is `Z` for a UTC offset after a time
//! (`:185-187`). `tests` checks the result against time's own
//! formatter for every named configuration and many others.
//!
//! Parsing reads no configuration (`src/parsing/iso8601.rs`,
//! `src/parsing/parsable.rs:894-954`), so one instantiation parses for all.

pub use ferro_time_core::iso8601::*;
