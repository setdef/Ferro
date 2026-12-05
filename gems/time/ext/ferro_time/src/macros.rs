// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's macros (time 0.3.55 `src/macros.rs`), run on a Ruby String by
//! time-macros 0.2.32's own parsers, vendored in `vendor/time_macros_time`
//! (`gems/time/docs/contributors/design.md`, "Macros"). `date!` to
//! `timestamp!` answer the numbers the macro's expansion hands time's
//! constructors, and the Ruby side builds the value from them.
//! `format_description!` answers the items of a version 1 or 2 expansion,
//! encoded as `items.rs` encodes them, or the version 3 description itself,
//! built as the expansion builds it.

use magnus::{function, prelude::*, Error, IntoValue, RModule, RString, Ruby, Value};
use time::format_description::__private::FormatDescriptionV3Inner;
use time::format_description::{Component, OwnedFormatItem};
use time_macros::ferro::{self, Description, Item, Refusal, Text};

use crate::format::NFormat;
use crate::items::{build_named, items_to};
use crate::{frozen, guarded, quietly, Failure};

/// A date, time, and offset as the expansions hand them to time.
type Date = (i32, u16);
type Time = (u8, u8, u8, u32);
type Offset = (i8, i8, i8);

/// A refusal as Ruby's `ArgumentError`, with time-macros' or proc-macro2's
/// text, as rustc's compile error would give it.
fn refused(refusal: &Refusal) -> Failure {
    Failure::Argument(refusal.to_string())
}

fn macro_date(ruby: &Ruby, input: RString) -> Result<Date, Error> {
    let input = input.to_string()?;
    guarded(ruby, || {
        ferro::date(&input).map_err(|refusal| refused(&refusal))
    })
}

fn macro_time(ruby: &Ruby, input: RString) -> Result<Time, Error> {
    let input = input.to_string()?;
    guarded(ruby, || {
        ferro::time(&input).map_err(|refusal| refused(&refusal))
    })
}

fn macro_offset(ruby: &Ruby, input: RString) -> Result<Offset, Error> {
    let input = input.to_string()?;
    guarded(ruby, || {
        ferro::offset(&input).map_err(|refusal| refused(&refusal))
    })
}

/// `datetime!`: the date, the time, and the offset or `nil`.
fn macro_datetime(ruby: &Ruby, input: RString) -> Result<(Date, Time, Option<Offset>), Error> {
    let input = input.to_string()?;
    guarded(ruby, || {
        let value = ferro::datetime(&input).map_err(|refusal| refused(&refusal))?;
        Ok((value.date, value.time, value.offset))
    })
}

fn macro_utc_datetime(ruby: &Ruby, input: RString) -> Result<(Date, Time), Error> {
    let input = input.to_string()?;
    guarded(ruby, || {
        ferro::utc_datetime(&input).map_err(|refusal| refused(&refusal))
    })
}

fn macro_timestamp(ruby: &Ruby, input: RString) -> Result<(i64, u32), Error> {
    let input = input.to_string()?;
    guarded(ruby, || {
        ferro::timestamp(&input).map_err(|refusal| refused(&refusal))
    })
}

/// An item of a version 1 or 2 expansion as time's `OwnedFormatItem`, which
/// crosses to Ruby as a borrowed item does (`items.rs`). Bytes that are not
/// UTF-8 are the deprecated `Literal`, as the expansion builds them.
#[allow(deprecated)]
fn owned_item(item: &Item) -> Result<OwnedFormatItem, Failure> {
    Ok(match item {
        Item::Literal(bytes) => OwnedFormatItem::Literal(bytes.clone().into()),
        Item::StringLiteral(text) => OwnedFormatItem::StringLiteral(text.clone().into()),
        Item::Component(component) => OwnedFormatItem::Component(build_named(component)?),
        Item::Compound(items) => OwnedFormatItem::Compound(owned_items(items)?.into()),
        Item::Optional { item, .. } => OwnedFormatItem::Optional(Box::new(owned_item(item)?)),
        Item::First(items) => OwnedFormatItem::First(owned_items(items)?.into()),
    })
}

fn owned_items(items: &[Item]) -> Result<Vec<OwnedFormatItem>, Failure> {
    items.iter().map(owned_item).collect()
}

/// A version 3 component as the item `FormatDescriptionV3Inner` holds it:
/// the expansion names the same variant in both enums
/// (time-macros 0.2.32 `src/format_description/public/mod.rs:73-89`).
macro_rules! v3_component {
    ($component:expr, $($name:ident)+) => {
        match $component {
            $(Component::$name(modifier) => Ok(FormatDescriptionV3Inner::$name(modifier)),)+
            _ => Err(Failure::Type("component unknown to ferro-time".to_owned())),
        }
    };
}

/// An item of a version 3 expansion as time's `FormatDescriptionV3Inner`,
/// in the owned variants, since a description built at run time owns its
/// parts where the expansion's are `'static` borrows; time formats, parses,
/// and debugs both alike (`format_description_v3.rs:179-218`).
fn v3_item(item: &Item) -> Result<FormatDescriptionV3Inner<'static>, Failure> {
    Ok(match item {
        Item::StringLiteral(text) => FormatDescriptionV3Inner::OwnedLiteral(text.clone().into()),
        Item::Component(component) => {
            return v3_component!(build_named(component)?,
                Day MonthShort MonthLong MonthNumerical Ordinal WeekdayShort
                WeekdayLong WeekdaySunday WeekdayMonday WeekNumberIso
                WeekNumberSunday WeekNumberMonday CalendarYearFullExtendedRange
                CalendarYearFullStandardRange IsoYearFullExtendedRange
                IsoYearFullStandardRange CalendarYearCenturyExtendedRange
                CalendarYearCenturyStandardRange IsoYearCenturyExtendedRange
                IsoYearCenturyStandardRange CalendarYearLastTwo IsoYearLastTwo
                Hour12 Hour24 Minute Period Second Subsecond OffsetHour
                OffsetMinute OffsetSecond Ignore UnixTimestampSecond
                UnixTimestampMillisecond UnixTimestampMicrosecond
                UnixTimestampNanosecond End)
        }
        Item::Compound(items) => FormatDescriptionV3Inner::OwnedCompound(v3_items(items)?),
        Item::Optional { format, item } => FormatDescriptionV3Inner::OwnedOptional {
            format: *format,
            item: Box::new(v3_item(item)?),
        },
        Item::First(items) => FormatDescriptionV3Inner::OwnedFirst(v3_items(items)?),
        // time-macros never puts bytes in a version 3 description.
        Item::Literal(_) => {
            return Err(Failure::Type(
                "format item unknown to ferro-time".to_owned(),
            ))
        }
    })
}

fn v3_items(items: &[Item]) -> Result<Box<[FormatDescriptionV3Inner<'static>]>, Failure> {
    items.iter().map(v3_item).collect()
}

/// `format_description!(version = <version>, <text>)`: the encoded items
/// of a version 1 or 2 expansion, or a version 3 `FormatDescriptionV3`.
/// `bytes` makes the text a byte string literal.
fn macro_format_description(
    ruby: &Ruby,
    version: RString,
    text: RString,
    bytes: bool,
) -> Result<Value, Error> {
    let version = version.to_string()?;
    let raw = text.to_bytes().to_vec();
    let string = if bytes { None } else { Some(text.to_string()?) };
    let description = guarded(ruby, || {
        let text = string.as_deref().map_or(Text::Bytes(&raw), Text::Str);
        // time-macros' own panics come back as a refusal; `quietly` keeps
        // the hook from printing the one it catches.
        let expanded = quietly(|| ferro::format_description(&version, text))
            .map_err(|panic| Failure::Panic(panic.0))?;
        match expanded.map_err(|refusal| refused(&refusal))? {
            Description::Items(items) => Ok(Err(owned_items(&items)?)),
            Description::V3(item) => Ok(Ok(v3_item(&item)?.into_opaque())),
        }
    })?;
    match description {
        Ok(v3) => Ok(frozen(ruby, NFormat(v3)).as_value()),
        Err(items) => Ok(items_to(ruby, &items)?.into_value_with(ruby)),
    }
}

/// Defines the macro functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("macro_date", function!(macro_date, 1))?;
    native.define_singleton_method("macro_time", function!(macro_time, 1))?;
    native.define_singleton_method("macro_offset", function!(macro_offset, 1))?;
    native.define_singleton_method("macro_datetime", function!(macro_datetime, 1))?;
    native.define_singleton_method("macro_utc_datetime", function!(macro_utc_datetime, 1))?;
    native.define_singleton_method("macro_timestamp", function!(macro_timestamp, 1))?;
    native.define_singleton_method(
        "macro_format_description",
        function!(macro_format_description, 3),
    )?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::path::{Path, PathBuf};
    use std::process::Command;

    use time::format_description::__private::FormatDescriptionV3Inner;
    use time::format_description::modifier::{Day, Padding};
    use time::format_description::{parse_owned, Component, OwnedFormatItem};
    use time_macros::ferro::{self, Description, Refusal, Text};

    use super::{owned_items, v3_item};

    /// The changes `vendor/time_macros_time/src` makes to time-macros
    /// 0.2.32's `src`, each the whole of one rule: in every file,
    /// `proc_macro::` names the stand-in module instead of the compiler's
    /// crate; and in `lib.rs`, the three `#[proc_macro]` attributes go, and
    /// the stand-in module and the gem's functions are declared.
    fn patched(name: &str, original: &str) -> String {
        let text = original.replace("proc_macro::", "crate::proc_macro::");
        if name != "lib.rs" {
            return text;
        }
        let mut lines: Vec<&str> = text
            .lines()
            .filter(|line| line.trim() != "#[proc_macro]")
            .collect();
        let at = lines
            .iter()
            .position(|line| *line == "mod utc_datetime;")
            .unwrap()
            + 1;
        lines.splice(at..at, ["", "pub mod ferro;", "pub mod proc_macro;"]);
        lines.join("\n") + "\n"
    }

    /// time-macros 0.2.32's source, where Cargo unpacked it.
    fn registry_source() -> PathBuf {
        let cargo = std::env::var("CARGO").unwrap_or_else(|_| "cargo".into());
        let output = Command::new(cargo)
            .args(["metadata", "--format-version", "1", "--locked"])
            .current_dir(env!("CARGO_MANIFEST_DIR"))
            .output()
            .unwrap();
        let metadata = String::from_utf8(output.stdout).unwrap();
        let marker = "\"name\":\"time-macros\",\"version\":\"0.2.32\"";
        let package = &metadata[metadata.find(marker).unwrap()..];
        let key = "\"manifest_path\":\"";
        let start = package.find(key).unwrap() + key.len();
        let manifest = &package[start..start + package[start..].find('"').unwrap()];
        Path::new(&manifest.replace("\\\\", "\\"))
            .parent()
            .unwrap()
            .join("src")
    }

    fn files(dir: &Path, base: &Path, found: &mut Vec<PathBuf>) {
        for entry in std::fs::read_dir(dir).unwrap() {
            let path = entry.unwrap().path();
            if path.is_dir() {
                files(&path, base, found);
            } else {
                found.push(path.strip_prefix(base).unwrap().to_path_buf());
            }
        }
    }

    /// Every file of time-macros' `src` is in the vendored copy, changed
    /// only as `patched` says, and the copy adds only the gem's two files.
    #[test]
    fn the_vendored_copy_is_time_macros_with_the_recorded_patch() {
        let upstream = registry_source();
        let vendored =
            Path::new(env!("CARGO_MANIFEST_DIR")).join("../../vendor/time_macros_time/src");
        let (mut theirs, mut ours) = (Vec::new(), Vec::new());
        files(&upstream, &upstream, &mut theirs);
        files(&vendored, &vendored, &mut ours);
        theirs.sort();
        ours.sort();
        let added: Vec<_> = ours.iter().filter(|path| !theirs.contains(path)).collect();
        assert_eq!(added, [Path::new("ferro.rs"), Path::new("proc_macro.rs")]);
        for path in &theirs {
            // A checkout may turn line ends into CRLF; the copy is compared
            // line by line.
            let original = std::fs::read_to_string(upstream.join(path))
                .unwrap()
                .replace("\r\n", "\n");
            let copy = std::fs::read_to_string(vendored.join(path))
                .unwrap()
                .replace("\r\n", "\n");
            let name = path.file_name().unwrap().to_str().unwrap();
            assert!(
                copy == patched(name, &original),
                "{} differs from time-macros 0.2.32",
                path.display()
            );
        }
    }

    // SPDX-SnippetBegin
    // SPDX-License-Identifier: MIT OR Apache-2.0
    // SPDX-SnippetCopyrightText: Jacob Pratt et al.
    // SPDX-SnippetComment: the inputs and messages of time 0.3.55's
    //   tests/integration/compile-fail/invalid_*.rs and .stderr

    fn refusal<T: std::fmt::Debug>(result: Result<T, Refusal>) -> String {
        match result.unwrap_err() {
            Refusal::Macro(text) => text,
            Refusal::Lex(text) => panic!("lex error: {text}"),
            Refusal::Panic(text) => panic!("time-macros panicked: {text}"),
        }
    }

    #[test]
    fn invalid_date() {
        for (input, message) in [
            ("+1_000_000-01-01", "invalid component: year was 1000000"),
            (
                "10_000-01-01",
                if cfg!(feature = "large-dates") {
                    "years with more than four digits must have an explicit sign"
                } else {
                    "invalid component: year was 10000"
                },
            ),
            ("2021-W 60-1", "invalid component: week was 60"),
            ("2021-W60-1", "invalid component: week was 60"),
            ("2021-W 01-0", "invalid component: day was 0"),
            ("2021-W01-0", "invalid component: day was 0"),
            ("2021-W 01-8", "invalid component: day was 8"),
            ("2021-W01-8", "invalid component: day was 8"),
            ("2021-00-01", "invalid component: month was 0"),
            ("2021-13-01", "invalid component: month was 13"),
            ("2021-01-00", "invalid component: day was 0"),
            ("2021-01-32", "invalid component: day was 32"),
            ("2021-000", "invalid component: ordinal was 0"),
            ("2021-366", "invalid component: ordinal was 366"),
            ("0a", "invalid component: year was 0a"),
            ("2021:", "unexpected token: :"),
            ("2021-W 0a", "invalid component: week was 0a"),
            ("2021-W0a", "invalid component: week was 0a"),
            ("2021-W 01:", "unexpected token: :"),
            ("2021-W01:", "unexpected token: :"),
            ("2021-W 01-0a", "invalid component: day was 0a"),
            ("2021-W01-0a", "invalid component: day was 0a"),
            ("2021-0a", "invalid component: month or ordinal was 0a"),
            ("2021-01-0a", "invalid component: day was 0a"),
        ] {
            assert_eq!(refusal(ferro::date(input)), message, "date!({input})");
        }
    }

    #[test]
    fn invalid_time() {
        for (input, message) in [
            ("24:00", "invalid component: hour was 24"),
            ("0:60", "invalid component: minute was 60"),
            ("0:00:60", "invalid component: second was 60"),
            ("x", "unexpected token: x"),
            ("0:00:00 x", "unexpected token: x"),
            ("\"\"", "invalid component: hour was \"\""),
            ("0:", "unexpected end of input"),
            ("0,", "unexpected token: ,"),
            ("0:00:0a", "invalid component: second was 0a"),
            ("0:00 pm", "invalid component: hour was 0"),
            ("0", "unexpected end of input"),
            ("0 pm", "invalid component: hour was 0"),
            ("1 am :", "unexpected token: :"),
        ] {
            assert_eq!(refusal(ferro::time(input)), message, "time!({input})");
        }
    }

    #[test]
    fn invalid_offset() {
        for (input, message) in [
            ("+26", "invalid component: hour was 26"),
            ("+0:60", "invalid component: minute was 60"),
            ("+0:00:60", "invalid component: second was 60"),
            ("0", "unexpected token: 0"),
            ("", "missing component: sign"),
            ("+0a", "invalid component: hour was 0a"),
            ("+0:0a", "invalid component: minute was 0a"),
            ("+0:00:0a", "invalid component: second was 0a"),
        ] {
            assert_eq!(refusal(ferro::offset(input)), message, "offset!({input})");
        }
    }

    #[test]
    fn invalid_datetime() {
        for (input, message) in [
            ("2021-000 0:00", "invalid component: ordinal was 0"),
            ("2021-001 24:00", "invalid component: hour was 24"),
            ("2021-001 0:00 0", "unexpected token: 0"),
            ("2021-001 0:00 UTC x", "unexpected token: x"),
        ] {
            assert_eq!(
                refusal(ferro::datetime(input)),
                message,
                "datetime!({input})"
            );
        }
    }

    #[test]
    fn invalid_utc_datetime() {
        for (input, message) in [
            ("2021-000 0:00", "invalid component: ordinal was 0"),
            ("2021-001 24:00", "invalid component: hour was 24"),
            ("2021-001 0:00 0", "unexpected token: 0"),
            ("2021-001 0:00 UTC", "unexpected token: UTC"),
            ("2021-001 0:00 UTC x", "unexpected token: UTC"),
        ] {
            assert_eq!(
                refusal(ferro::utc_datetime(input)),
                message,
                "utc_datetime!({input})"
            );
        }
    }

    /// The cases of `invalid_format_description.rs` a Ruby caller can
    /// write: a description and a version, never a missing or misplaced
    /// token.
    #[test]
    fn invalid_format_description() {
        for (version, input, message) in [
            ("1", "[]", "expected component name"),
            ("1", "[foo]", "invalid component"),
            ("1", "[", "expected component name"),
            (
                "1",
                "[hour foo]",
                "modifier must be of the form `key:value`",
            ),
            ("1", "[ invalid ]", "invalid component"),
            ("1", "[ ", "expected component name"),
            ("1", "[day sign:mandatory]", "invalid modifier key"),
            ("1", "[day sign:]", "expected modifier value"),
            ("1", "[day :mandatory]", "expected modifier key"),
            ("1", "[day sign:mandatory", "unclosed bracket"),
            ("1", "[day padding:invalid]", "invalid modifier value"),
            ("0", "", "invalid format description version"),
            ("4", "", "invalid format description version"),
            ("2", r"\a", "invalid escape sequence"),
            ("2", r"\", "unexpected end of input"),
            (
                "2",
                "[year foo]",
                "modifier must be of the form `key:value`",
            ),
            (
                "2",
                "[optional[]]",
                "missing leading whitespace before nested format description",
            ),
            (
                "2",
                "[first[]]",
                "missing leading whitespace before nested format description",
            ),
            ("2", "[optional []", "unclosed bracket"),
            ("2", "[first []", "unclosed bracket"),
            ("2", "[optional [", "unclosed bracket"),
            ("2", "[optional [[year", "unclosed bracket"),
            ("2", "[optional ", "unclosed bracket"),
            ("1", "[ignore]", "missing required modifier"),
            ("1", "[ignore count:0]", "invalid modifier value"),
        ] {
            assert_eq!(
                refusal(ferro::format_description(version, Text::Str(input))),
                message,
                "format_description!(version = {version}, {input:?})"
            );
        }
    }

    // SPDX-SnippetEnd

    #[test]
    fn a_string_rust_cannot_lex_is_proc_macro2s_lex_error() {
        assert_eq!(
            ferro::date("2021-01-01 )"),
            Err(Refusal::Lex("cannot parse string into token stream".into()))
        );
    }

    #[test]
    fn each_macro_answers_what_it_expands_to() {
        assert_eq!(ferro::date("2020-W01-3"), Ok((2020, 1)));
        assert_eq!(ferro::date("2020-01-01"), Ok((2020, 1)));
        assert_eq!(
            ferro::time("1:02:03.004_005_006 pm"),
            Ok((13, 2, 3, 4_005_006))
        );
        assert_eq!(ferro::offset("-1:30:59"), Ok((-1, -30, -59)));
        let datetime = ferro::datetime("2020-01-01 0:00 -1").unwrap();
        assert_eq!(datetime.offset, Some((-1, 0, 0)));
        assert_eq!(ferro::datetime("2020-01-01 0:00").unwrap().offset, None);
        assert_eq!(ferro::timestamp("1_234_567_890"), Ok((1_234_567_890, 0)));
        assert_eq!(ferro::timestamp("-1.500"), Ok((-2, 500_000_000)));
    }

    /// The version 1 or 2 items `format_description!` expands `input` to.
    fn items(version: &str, input: &str) -> Vec<OwnedFormatItem> {
        match ferro::format_description(version, Text::Str(input)).unwrap() {
            Description::Items(items) => owned_items(&items).unwrap(),
            Description::V3(_) => panic!("a version 3 description"),
        }
    }

    /// time's `Debug` of the version 3 description the macro expands
    /// `input` to.
    fn v3_debug(input: &str) -> String {
        match ferro::format_description("3", Text::Str(input)).unwrap() {
            Description::V3(item) => format!("{:?}", v3_item(&item).unwrap().into_opaque()),
            Description::Items(_) => panic!("a version 1 or 2 description"),
        }
    }

    /// Every component with each of its modifiers' values, in the
    /// syntax every version reads, but `range`, which needs `large-dates`.
    fn every_component() -> Vec<String> {
        let mut all = Vec::new();
        for padding in ["", " padding:space", " padding:zero", " padding:none"] {
            for name in [
                "day",
                "month repr:numerical",
                "ordinal",
                "week_number repr:iso",
                "week_number repr:sunday",
                "week_number repr:monday",
                "hour repr:12",
                "hour repr:24",
                "minute",
                "second",
                "offset_minute",
                "offset_second",
                "year repr:last_two",
                "year repr:last_two base:iso_week",
            ] {
                all.push(format!("[{name}{padding}]"));
            }
            for sign in ["", " sign:automatic", " sign:mandatory"] {
                all.push(format!("[offset_hour{padding}{sign}]"));
                for repr in ["full", "century"] {
                    for base in ["calendar", "iso_week"] {
                        all.push(format!("[year repr:{repr} base:{base}{padding}{sign}]"));
                    }
                }
            }
        }
        for case in ["", " case_sensitive:true", " case_sensitive:false"] {
            for name in [
                "month repr:long",
                "month repr:short",
                "weekday repr:long",
                "weekday repr:short",
            ] {
                all.push(format!("[{name}{case}]"));
            }
            for upper in ["", " case:upper", " case:lower"] {
                all.push(format!("[period{upper}{case}]"));
            }
        }
        for indexed in ["", " one_indexed:true", " one_indexed:false"] {
            all.push(format!("[weekday repr:sunday{indexed}]"));
            all.push(format!("[weekday repr:monday{indexed}]"));
        }
        for digits in ["1", "2", "3", "4", "5", "6", "7", "8", "9", "1+"] {
            all.push(format!("[subsecond digits:{digits}]"));
        }
        for precision in ["second", "millisecond", "microsecond", "nanosecond"] {
            for sign in ["", " sign:automatic", " sign:mandatory"] {
                all.push(format!("[unix_timestamp precision:{precision}{sign}]"));
            }
        }
        for count in ["1", "2", "65535"] {
            all.push(format!("[ignore count:{count}]"));
        }
        for trailing in ["", " trailing_input:prohibit", " trailing_input:discard"] {
            all.push(format!("[end{trailing}]"));
        }
        all
    }

    /// For one component, nothing is left for time-macros to optimize, so
    /// its expansion holds what time's run-time parser answers: the gem
    /// rebuilds every modifier setting the expansion names, in both item
    /// enums.
    #[test]
    fn every_component_is_what_times_parser_answers() {
        for input in every_component() {
            assert_eq!(
                items("1", &input),
                [parse_owned::<1>(&input).unwrap()],
                "{input}"
            );
            assert_eq!(
                items("2", &input),
                [parse_owned::<2>(&input).unwrap()],
                "{input}"
            );
            // With large-dates, time's parser refuses version 3's last_two
            // years, which time-macros accepts
            // (gems/time/docs/contributors/design.md, "Large dates").
            if cfg!(feature = "large-dates") && input.contains("last_two") {
                assert!(parse_owned::<3>(&input).is_err(), "{input}");
                assert!(
                    v3_debug(&input).starts_with("CalendarYearLastTwo")
                        || v3_debug(&input).starts_with("IsoYearLastTwo"),
                    "{input}"
                );
                continue;
            }
            assert_eq!(
                v3_debug(&input),
                format!("{:?}", parse_owned::<3>(&input).unwrap()),
                "{input}"
            );
        }
    }

    /// time-macros optimizes the tree it expands, which time's run-time
    /// parser does not (time-macros 0.2.32
    /// `src/format_description/public/optimizing.rs`): the macro's version
    /// 3 description is one literal where `parse_owned::<3>` answers three.
    #[test]
    fn version_3_is_the_expansion_not_the_run_time_parse() {
        assert_eq!(v3_debug(r"a\[b"), r#"Literal("a[b")"#);
        assert_eq!(
            format!("{:?}", parse_owned::<3>(r"a\[b").unwrap()),
            r#"Compound([Literal("a"), Literal("["), Literal("b")])"#
        );
        assert_eq!(
            items("2", "[first [a]]"),
            [OwnedFormatItem::StringLiteral("a".into())]
        );
    }

    /// The hidden `__private` API the version 3 expansion calls, and the gem
    /// with it, builds what time's own parser builds: a time release that
    /// renames or reshapes it fails to compile here or fails this test.
    #[test]
    fn the_private_api_builds_what_times_parser_builds() {
        let built = FormatDescriptionV3Inner::OwnedCompound(Box::new([
            FormatDescriptionV3Inner::Day(Day::default().with_padding(Padding::None)),
            FormatDescriptionV3Inner::OwnedLiteral("/".into()),
            FormatDescriptionV3Inner::OwnedOptional {
                format: true,
                item: Box::new(FormatDescriptionV3Inner::OwnedFirst(Box::new([
                    FormatDescriptionV3Inner::OwnedLiteral("x".into()),
                ]))),
            },
        ]))
        .into_opaque();
        let parsed = parse_owned::<3>("[day padding:none]/[optional [[first [x]]]]").unwrap();
        assert_eq!(format!("{built:?}"), format!("{parsed:?}"));
        let date = time::Date::from_ordinal_date(2020, 32).unwrap();
        assert_eq!(date.format(&built).unwrap(), date.format(&parsed).unwrap());
    }

    /// `nesting` deep: `[optional [` `depth` times around `inner`.
    fn nested(depth: usize, inner: &str) -> String {
        format!(
            "{}{inner}{}",
            "[optional [".repeat(depth),
            "]]".repeat(depth)
        )
    }

    /// The pre-scan counts nesting as time-macros' lexer does, which time's
    /// run-time lexer, with its limit of 255, counts alike for these
    /// descriptions: each, valid at every depth time takes, is refused at
    /// exactly the depth time refuses it (with "highly-nested format
    /// description", or another error where time's `consume_component`
    /// swallows that one), around inners of each depth parity and with the
    /// escapes. Version 1 nests with a space between the brackets, since
    /// its `[[` is an escape to time's parser in a nested description,
    /// where time-macros' lexer counts it as two levels; there the count is
    /// the higher, which only refuses sooner.
    #[test]
    fn the_nesting_limit_is_times_own() {
        on_a_large_stack(nesting_limit_is_times_own);
    }

    /// Runs `test` on a thread with room for 255 levels of time-macros'
    /// recursion in an unoptimized build, whose frames are larger than the
    /// gem's release build has.
    fn on_a_large_stack(test: fn()) {
        std::thread::Builder::new()
            .stack_size(256 << 20)
            .spawn(test)
            .unwrap()
            .join()
            .unwrap();
    }

    fn nesting_limit_is_times_own() {
        let v1 = ["x", "[day]", "\\[day]", "[first [a] [b]]"];
        let v2 = [
            "x",
            "[day]",
            "[first [a] [[day]]]",
            "[optional [[optional [x]]]]",
            r"\[",
            r"\]",
            r"\\",
            r"[optional [\[]]",
            r"[first [a][\]]]",
        ];
        for depth in 124..=130 {
            for inner in v1 {
                let text = format!(
                    "{}{inner}{}",
                    "[optional [ ".repeat(depth),
                    "]]".repeat(depth)
                );
                let refused = ferro::nesting_depth(true, text.as_bytes()) > ferro::MAX_DEPTH;
                assert_eq!(refused, parse_owned::<1>(&text).is_err(), "v1 {text}");
                if !refused {
                    assert!(parse_owned::<1>(&text).is_ok(), "v1 {text}");
                    assert!(
                        ferro::format_description("1", Text::Str(&text)).is_ok(),
                        "v1 {text}"
                    );
                }
            }
            for inner in v2 {
                let text = nested(depth, inner);
                let refused = ferro::nesting_depth(false, text.as_bytes()) > ferro::MAX_DEPTH;
                assert_eq!(refused, parse_owned::<2>(&text).is_err(), "v2 {text}");
                assert_eq!(refused, parse_owned::<3>(&text).is_err(), "v3 {text}");
                if !refused {
                    assert!(parse_owned::<2>(&text).is_ok(), "v2 {text}");
                    assert!(
                        ferro::format_description("3", Text::Str(&text)).is_ok(),
                        "v3 {text}"
                    );
                }
            }
        }
        // Version 1's `[[` outside a component is an escaped bracket, no
        // level at all.
        let escapes = "[[".repeat(300);
        assert_eq!(ferro::nesting_depth(true, escapes.as_bytes()), 0);
        assert!(ferro::format_description("1", Text::Str(&escapes)).is_ok());
    }

    #[test]
    fn a_description_nested_past_255_is_refused() {
        on_a_large_stack(description_nested_past_255_is_refused);
    }

    fn description_nested_past_255_is_refused() {
        assert!(ferro::format_description("2", Text::Str(&nested(127, "[day]"))).is_ok());
        for version in ["1", "2", "3"] {
            assert_eq!(
                refusal(ferro::format_description(
                    version,
                    Text::Str(&nested(128, "x"))
                )),
                ferro::TOO_DEEP
            );
            assert_eq!(
                refusal(ferro::format_description(
                    version,
                    Text::Str(&nested(100_000, "x"))
                )),
                ferro::TOO_DEEP
            );
        }
    }

    /// The refusal stands for a real panic: time-macros itself, run on the
    /// byte string escapes `\xA0` to `\xFF` with overflow checks on, as
    /// this test build has them, panics with the text the gem raises.
    #[test]
    #[cfg(debug_assertions)]
    fn a_byte_escape_from_a0_panics_time_macros_as_the_refusal_says() {
        for byte in 0xA0..=0xFF_u8 {
            let tokens: time_macros::proc_macro::TokenStream =
                format!(r#"b"\x{byte:02X}""#).parse().unwrap();
            let expand = std::panic::AssertUnwindSafe(|| time_macros::format_description(tokens));
            let panic = std::panic::catch_unwind(expand)
                .err()
                .unwrap_or_else(|| panic!("{byte:#x} did not panic"));
            let message = panic
                .downcast_ref::<String>()
                .map(String::as_str)
                .or_else(|| panic.downcast_ref::<&str>().copied())
                .unwrap();
            assert_eq!(message, ferro::BYTE_ESCAPE_OVERFLOW, "{byte:#x}");
        }
    }

    #[test]
    #[allow(deprecated)]
    fn format_description_answers_what_it_expands_to() {
        assert_eq!(items("1", ""), Vec::<OwnedFormatItem>::new());
        assert_eq!(
            items("1", "[[ "),
            [OwnedFormatItem::StringLiteral("[ ".into())]
        );
        assert_eq!(
            items("1", "[day padding:space]"),
            [OwnedFormatItem::Component(Component::Day(
                Day::default().with_padding(Padding::Space)
            ))]
        );
        match ferro::format_description("1", Text::Bytes(b"\x80\x9f[day]")).unwrap() {
            Description::Items(found) => assert_eq!(
                owned_items(&found).unwrap(),
                [
                    OwnedFormatItem::Literal(Box::new([0x80, 0x9f])),
                    OwnedFormatItem::Component(Component::Day(Day::default())),
                ]
            ),
            Description::V3(_) => panic!("a version 3 description"),
        }
        for byte in 0xA0..=0xFF {
            assert_eq!(
                refusal(ferro::format_description("1", Text::Bytes(&[byte]))),
                ferro::BYTE_ESCAPE_OVERFLOW
            );
        }
        assert_eq!(
            refusal(ferro::format_description("3", Text::Bytes(b"[day]"))),
            "byte strings are not permitted"
        );
        assert_eq!(
            refusal(ferro::format_description("-1", Text::Str("[day]"))),
            "expected 1, 2, or 3"
        );
    }
}
