// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! `usage::parse` (usage-lib 7.6.0 `src/parse.rs`): `Parser`, its
//! `ParseOutput`, the values and roles that output holds, and the free
//! functions, with `usage::warn`'s `Warning` (`src/warn.rs`).
//!
//! A parse runs without the GVL, since it can run a `choices run=` or a mount's
//! command. Its output is held whole by a `ParseOutput` object that is the
//! caller's own, not frozen, whose readers convert each field when read and
//! hand out the parse's own `Arc`s of flags and arguments, since
//! `is_mounted_flag` compares a flag by its `Arc`'s address
//! (`src/parse.rs:469-473`).

use std::collections::HashMap;
use std::sync::{Mutex, MutexGuard, PoisonError};

use usage::parse::{ParseOutput, TokenBinding};
use usage::Spec;

use crate::failure::{classify_miette, Failure};
use crate::stack::dismantle_output;

/// A parse's output, as a Ruby object holds it. usage's `ParseOutput` is not
/// `Clone`, so it is held whole.
pub struct Output(Mutex<ParseOutput>);

impl Drop for Output {
    /// Takes the commands apart without recursion, as `held::Cell` does for
    /// a spec (`stack.rs`).
    fn drop(&mut self) {
        dismantle_output(self.0.get_mut().unwrap_or_else(PoisonError::into_inner));
    }
}

impl Output {
    /// Holds `output`.
    #[must_use]
    pub const fn new(output: ParseOutput) -> Self {
        Self(Mutex::new(output))
    }

    /// The output. No code panics while holding the lock (a writer
    /// converts first, then assigns), so a poisoned lock holds a whole
    /// output.
    pub fn lock(&self) -> MutexGuard<'_, ParseOutput> {
        self.0.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// What a parse does: `Parser::parse`, `explain`, or `explain_refused`
/// (`src/parse.rs:781-845`), or the free `parse_partial` and
/// `parse_partial_for_completion` (`:1259-1283`).
#[derive(Clone, Copy)]
pub enum Mode {
    Parse,
    Explain,
    ExplainRefused,
    Partial,
    PartialForCompletion,
}

/// What a parse ended with: its output, the `miette::Error` it raised, or
/// the tokens `explain_refused` gives back.
pub enum Outcome {
    Output(Box<ParseOutput>),
    Refused(Vec<TokenBinding>),
}

/// The parser's options, as Ruby's `Parser` keeps them.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Options {
    pub env: Option<HashMap<String, String>>,
    pub mount_outputs: Option<HashMap<String, String>>,
    pub run_commands: bool,
}

impl Options {
    /// usage's parser of `spec` with these options.
    #[must_use]
    pub fn parser(self, spec: &Spec) -> usage::Parser<'_> {
        let mut parser = usage::Parser::new(spec);
        if let Some(env) = self.env {
            parser = parser.with_env(env);
        }
        if let Some(outputs) = self.mount_outputs {
            parser = parser.with_mount_outputs(outputs);
        }
        if !self.run_commands {
            parser = parser.without_running_commands();
        }
        parser
    }
}

/// The panic usage raises for a mount whose `run` is not valid shell words.
///
/// It does so once a global flag precedes the mounted command. The text is
/// `expect`'s message and the `Debug` text of usage's `shell_words::ParseError`
/// (`src/spec/cmd.rs:1184-1185`, `src/shell_words.rs:9`). No other code in
/// usage writes it, so the gem tells the panic apart by this whole message and
/// raises `ArgumentError` with it, as the error rule has it for a panic no
/// check before the call can find. No check can: the `run` may come from a
/// mount command's output, which usage reads only after it runs that command,
/// and whether a global flag lands before a given command is what the parse
/// works out as it walks the line. A check of the spec alone would refuse too
/// much, since without a global flag the same `run` goes to `sh -c`, which
/// accepts some strings `shell_words` refuses. A usage-lib release that rewords
/// this panic changes what the gem must match.
pub const MOUNT_PANIC: &str = "mount command should be valid shell syntax: ParseError";

/// Runs a parse of `input` by `spec` in `mode`, raising `ArgumentError`
/// with the panic's text for a mount whose `run` is not valid shell words
/// (`MOUNT_PANIC`), and the gem's base `Error` for any other panic.
///
/// # Errors
///
/// The parse's error, or the failure a panic raises.
pub fn run(
    spec: &Spec,
    options: Options,
    input: &[String],
    mode: Mode,
) -> Result<Outcome, Failure> {
    crate::capture(|| parse_in(spec, options, input, mode)).unwrap_or_else(|panic| {
        Err(if panic.0 == MOUNT_PANIC {
            Failure::refused(&panic)
        } else {
            Failure::panicked(&panic)
        })
    })
}

/// Runs a parse of `input` by `spec` in `mode`.
fn parse_in(
    spec: &Spec,
    options: Options,
    input: &[String],
    mode: Mode,
) -> Result<Outcome, Failure> {
    let parser = options.parser(spec);
    let miette = |error: usage::miette::Error| classify_miette(&error);
    match mode {
        Mode::Parse => parser
            .parse(input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
        Mode::Explain => parser
            .explain(input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
        Mode::ExplainRefused => Ok(parser
            .explain_refused(input)
            .map_or_else(Outcome::Refused, |output| Outcome::Output(Box::new(output)))),
        Mode::Partial => usage::parse::parse_partial(spec, input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
        Mode::PartialForCompletion => usage::parse::parse_partial_for_completion(spec, input)
            .map(|output| Outcome::Output(Box::new(output)))
            .map_err(miette),
    }
}

#[cfg(test)]
mod tests {
    use std::collections::HashMap;

    use usage::Spec;

    use super::{run, Mode, Options, Output, MOUNT_PANIC};
    use crate::failure::Failure;
    use crate::stack::nested_command;
    use crate::{capture, Panic};

    /// usage-lib's `Drop` recurses once per level of the commands a parse
    /// answers, so a thread with a 1 MiB stack could not drop output that
    /// holds a command 100,000 levels deep (a level takes over a kilobyte
    /// of the stack, so that is over 100 MiB). The stack is not smaller
    /// because a debug build on Windows needs over 64 KiB to drop output
    /// of any depth, even one command deep.
    #[test]
    fn parse_output_drops_its_commands_without_recursion() {
        let mut output = usage::parse::parse_partial(&Spec::default(), &[]).unwrap();
        output.cmds = vec![nested_command(100_000)];
        output.cmd = nested_command(100_000);
        let output = Output::new(output);
        let dropped = std::thread::Builder::new()
            .stack_size(1 << 20)
            .spawn(move || drop(output))
            .unwrap()
            .join();
        assert!(dropped.is_ok());
    }

    /// A spec with a global flag and a mount whose `run` is not valid shell
    /// words, the case of usage's `src/spec/cmd.rs:1184-1185`.
    fn unsplittable() -> Spec {
        "bin \"ex\"\nflag \"--g\" global=#true\ncmd \"m\" { mount run=\"echo 'unterminated\" }\n"
            .parse()
            .unwrap()
    }

    /// Options that hand the mount no output, so no command runs: usage
    /// splits the `run` before it looks the output up.
    fn options() -> Options {
        Options {
            env: Some(HashMap::new()),
            mount_outputs: Some(HashMap::new()),
            run_commands: false,
        }
    }

    fn line(words: &[&str]) -> Vec<String> {
        words.iter().map(|word| (*word).to_owned()).collect()
    }

    /// The refusal's text is the real panic's, so a usage release that
    /// rewords it, or stops panicking, fails here.
    #[test]
    fn the_mount_panic_is_usages() {
        let spec = unsplittable();
        let real = capture(|| {
            usage::Parser::new(&spec)
                .with_env(HashMap::new())
                .with_mount_outputs(HashMap::new())
                .parse(&line(&["ex", "--g", "m"]))
                .is_ok()
        });

        assert_eq!(real, Err(Panic(MOUNT_PANIC.to_owned())));
    }

    #[test]
    fn a_parse_that_reaches_it_is_refused_with_its_text() {
        for mode in [Mode::Parse, Mode::Explain, Mode::ExplainRefused] {
            let failure = run(&unsplittable(), options(), &line(&["ex", "--g", "m"]), mode).err();

            assert_eq!(
                failure,
                Some(Failure::refused(&Panic(MOUNT_PANIC.to_owned())))
            );
        }
    }

    /// Without a global flag usage hands the `run` to `sh` whole, and with
    /// no output given it says so: nothing is refused.
    #[test]
    fn without_a_global_flag_nothing_is_refused() {
        let failure = run(&unsplittable(), options(), &line(&["ex", "m"]), Mode::Parse).err();

        assert_eq!(
            failure.map(|failure| failure.path),
            Some("Miette::Error".to_owned())
        );
    }
}
