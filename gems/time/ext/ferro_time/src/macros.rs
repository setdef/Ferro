// SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
// SPDX-License-Identifier: MIT OR Apache-2.0

//! time's macros, `date!` to `timestamp!` (time 0.3.55 `src/macros.rs`),
//! run on a Ruby String by time-macros 0.2.32's own parsers, vendored in
//! `vendor/time_macros_time` (`doc/contributors/design/gems/time.md`,
//! "Macros"). Each function answers the numbers the macro's expansion
//! hands time's constructors; the Ruby side builds the value from them.

use magnus::{function, prelude::*, Error, RModule, RString, Ruby};
use time_macros::ferro::{self, Refusal};

use crate::{guarded, Failure};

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

/// Defines the macro functions on `Native`.
pub fn define(native: RModule) -> Result<(), Error> {
    native.define_singleton_method("macro_date", function!(macro_date, 1))?;
    native.define_singleton_method("macro_time", function!(macro_time, 1))?;
    native.define_singleton_method("macro_offset", function!(macro_offset, 1))?;
    native.define_singleton_method("macro_datetime", function!(macro_datetime, 1))?;
    native.define_singleton_method("macro_utc_datetime", function!(macro_utc_datetime, 1))?;
    native.define_singleton_method("macro_timestamp", function!(macro_timestamp, 1))?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use std::path::{Path, PathBuf};
    use std::process::Command;

    use time_macros::ferro::{self, Refusal};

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
}
