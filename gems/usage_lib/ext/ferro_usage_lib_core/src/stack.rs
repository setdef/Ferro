// SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
// SPDX-License-Identifier: MIT

//! Gives usage-lib's recursion a large stack.
//!
//! usage-lib recurses once for each level of `cmd` blocks in a spec, in
//! reading one (through kdl's parser), in `Display`, `Debug`, `Clone`, and
//! `Drop`, in a parse, and in the pages and scripts it renders, with no
//! limit. A stack overflow ends the process, and `catch_unwind` cannot
//! catch it. A Ruby thread's stack is 1 MiB, an eighth of what a Rust
//! program's main thread gets on Linux and macOS, so a call that recurses
//! over a spec runs on a thread of its own with a stack of `STACK_SIZE`
//! bytes, and the calling thread waits for it. This is how ferro-kdl runs
//! kdl's recursion. The gem adds no depth limit, since a limit is a rule
//! usage-lib lacks. The other way to a large stack, switching the calling
//! thread to a stack the gem allocates, needs a new dependency and runs
//! usage-lib on a stack that Ruby's signal handler and garbage collector do
//! not know.
//!
//! Starting a thread takes tens of microseconds, so a call over a spec that
//! nests no more than `SHALLOW` levels runs on the calling thread, where
//! `Nested::levels` counts the levels without recursion.
//!
//! Ruby frees a spec on whichever thread its garbage collector runs, where
//! no thread may start, so `Held` takes a spec apart without recursion
//! when it drops the last reference to it (`Nested::dismantle`).

use std::thread;

use usage::parse::ParseOutput;
use usage::{Spec, SpecCommand};

use crate::{capture, panic_of, Panic};

/// The stack, in bytes, of the thread each deep call runs on.
///
/// It is 32 times what a Rust program's main thread gets on Linux and macOS,
/// costing address space until a call touches it. Reading a spec takes about 13
/// KB of stack for each level, so a Ruby thread's 1 MiB held about 80 levels;
/// on this stack a read of 16,000 levels worked on Linux, macOS, and Windows,
/// and on macOS the process ended with `SIGILL` at 21,875. Most machines run
/// out of memory first, since a spec's memory grows with the square of its
/// depth (14.3 GB resident at 16,000 levels on Linux).
pub const STACK_SIZE: usize = 256 << 20;

/// The most levels a spec may nest for a call over it to run on the calling
/// thread.
///
/// Starting and joining a thread took 29 microseconds on Linux, 27 on macOS,
/// and 57 to 61 on Windows, more than a parse, a `to_s`, or a `debug` of a spec
/// of a few commands (2.5 to 25 microseconds on Linux), while the deepest of
/// the calls, a render, takes about 80 KB of the caller's stack at this depth.
pub const SHALLOW: usize = 8;

/// The levels of a call that cannot know how deeply its input nests,
/// such as reading a spec: it always runs on a thread with a large stack.
pub const UNKNOWN: usize = usize::MAX;

/// Runs `work` on a new thread with a `STACK_SIZE` stack and returns its
/// value, or its panic as `Err(Panic)`.
///
/// # Errors
///
/// The panic `work` raised.
pub fn deep<T: Send>(work: impl FnOnce() -> T + Send) -> Result<T, Panic> {
    on_stack(STACK_SIZE, work)
}

/// Runs `work`, which recurses once for each of `levels` levels, on the
/// calling thread when `levels` is `SHALLOW` or less, and otherwise as
/// `deep` does.
///
/// # Errors
///
/// The panic `work` raised.
pub fn over<T: Send>(levels: usize, work: impl FnOnce() -> T + Send) -> Result<T, Panic> {
    if levels <= SHALLOW {
        capture(work)
    } else {
        deep(work)
    }
}

/// Runs `work` on a new thread with a stack of `size` bytes. When no such
/// thread can start, it runs `work` on the calling thread, as usage-lib
/// itself would run, rather than fail a call usage-lib would make
/// (`docs/contributors/design/translation.md`, "The gem's own machinery is
/// not a source of errors").
fn on_stack<T: Send>(size: usize, work: impl FnOnce() -> T + Send) -> Result<T, Panic> {
    // The thread takes the work out of the slot, so the work stays here
    // when the thread never starts.
    let slot = std::sync::Mutex::new(Some(work));
    let started = thread::scope(|scope| {
        let thread = thread::Builder::new()
            .stack_size(size)
            .spawn_scoped(scope, || {
                let work = slot.lock().ok().and_then(|mut slot| slot.take());
                work.map(|work| work())
            });
        thread.map(thread::ScopedJoinHandle::join)
    });
    match started {
        Ok(Ok(Some(value))) => Ok(value),
        Ok(Ok(None)) => Err(Panic("the call did not run".to_owned())),
        Ok(Err(payload)) => Err(panic_of(&payload)),
        Err(_) => {
            let work = slot.into_inner().ok().flatten();
            capture(|| work.map(|work| work()))?
                .ok_or_else(|| Panic("the call did not run".to_owned()))
        }
    }
}

/// How a value of usage-lib's nests, for the calls that recurse over it.
pub trait Nested {
    /// The most levels of commands the value nests: 0 for a value with no
    /// commands, 1 for a command without subcommands. Counted without
    /// recursion.
    fn levels(&self) -> usize {
        0
    }

    /// Drops the value without recursion.
    fn dismantle(self)
    where
        Self: Sized,
    {
        drop(self);
    }
}

/// The levels of commands from `root` down, counted without recursion.
fn levels_of(root: &SpecCommand) -> usize {
    let mut levels = 0;
    let mut pending = vec![(root, 1)];
    while let Some((command, number)) = pending.pop() {
        levels = levels.max(number);
        pending.extend(
            command
                .subcommands
                .values()
                .map(|child| (child, number + 1)),
        );
    }
    levels
}

/// Drops `root` and every command under it, each after its subcommands
/// have moved to a list, so no command that drops has any to recurse into.
fn take_apart(root: SpecCommand) {
    let mut pending = vec![root];
    while let Some(mut command) = pending.pop() {
        pending.extend(std::mem::take(&mut command.subcommands).into_values());
    }
}

impl Nested for SpecCommand {
    fn levels(&self) -> usize {
        levels_of(self)
    }

    fn dismantle(self) {
        take_apart(self);
    }
}

impl Nested for Spec {
    fn levels(&self) -> usize {
        levels_of(&self.cmd)
    }

    fn dismantle(mut self) {
        take_apart(std::mem::take(&mut self.cmd));
    }
}

impl Nested for ParseOutput {
    fn levels(&self) -> usize {
        self.cmds
            .iter()
            .chain(std::iter::once(&self.cmd))
            .map(levels_of)
            .max()
            .unwrap_or(0)
    }

    fn dismantle(mut self) {
        dismantle_output(&mut self);
    }
}

/// Takes the commands of `output` apart, leaving it with empty ones.
pub fn dismantle_output(output: &mut ParseOutput) {
    std::mem::take(&mut output.cmds)
        .into_iter()
        .chain(std::iter::once(std::mem::take(&mut output.cmd)))
        .for_each(take_apart);
}

/// Drops `value`, which holds a spec that it keeps private.
///
/// It cannot be taken apart, so it drops on a thread with a large stack when
/// the spec nests more than `SHALLOW` levels, without waiting for it. Where no
/// thread can start, the value drops here, as it would have.
#[cfg(any(feature = "markdown", feature = "manpage"))]
pub fn discard<T: Send + 'static>(levels: usize, value: T) {
    if levels <= SHALLOW {
        drop(value);
    } else {
        // A thread that never starts drops the closure, and the value
        // with it, here; a handle dropped detaches the thread.
        drop(
            thread::Builder::new()
                .stack_size(STACK_SIZE)
                .spawn(move || drop(value)),
        );
    }
}

/// The types of usage-lib's that hold no commands, and nest no levels.
macro_rules! plain {
    ($($rust:ty),+ $(,)?) => {$(
        impl Nested for $rust {}
    )+};
}

plain!(
    usage::parse::TokenBinding,
    usage::spec::cmd::SpecExample,
    usage::spec::cmd::SpecHeading,
    usage::spec::config::SpecConfig,
    usage::spec::config::SpecConfigChoice,
    usage::spec::config::SpecConfigFile,
    usage::spec::config::SpecConfigProp,
    usage::spec::config::SpecConfigSource,
    usage::spec::flagset::SpecFlagSet,
    usage::spec::flagset::SpecUse,
    usage::SpecArg,
    usage::SpecChoices,
    usage::SpecClause,
    usage::SpecComplete,
    usage::SpecEnv,
    usage::SpecExitCode,
    usage::SpecFlag,
    usage::SpecGroup,
    usage::SpecMount,
    usage::SpecOutput,
    usage::SpecUnknownEnv,
    usage::SpecView,
);

/// A command with one subcommand at each of `levels` levels, built without
/// recursion, for the tests of everything that drops one.
#[cfg(test)]
#[must_use]
pub fn nested_command(levels: usize) -> SpecCommand {
    let mut command = SpecCommand::default();
    for _ in 1..levels {
        let mut parent = SpecCommand::default();
        parent.subcommands.insert("c".to_owned(), command);
        command = parent;
    }
    command
}

#[cfg(test)]
mod tests {
    use super::{deep, nested_command as nested, on_stack, over, Nested, SHALLOW};
    use crate::Panic;
    use std::thread;

    #[test]
    fn deep_work_runs_on_another_thread_and_keeps_its_value() {
        let caller = thread::current().id();
        assert_eq!(deep(|| thread::current().id() == caller), Ok(false));
    }

    #[test]
    fn deep_work_that_panics_answers_the_panic() {
        assert_eq!(
            deep(|| -> u8 { panic!("inside") }),
            Err(Panic("inside".to_owned()))
        );
    }

    #[test]
    fn work_over_a_shallow_spec_runs_on_the_calling_thread() {
        let caller = thread::current().id();
        assert_eq!(over(SHALLOW, || thread::current().id()), Ok(caller));
        assert_ne!(over(SHALLOW + 1, || thread::current().id()), Ok(caller));
        assert_eq!(
            over(1, || -> u8 { panic!("near") }),
            Err(Panic("near".to_owned()))
        );
    }

    /// No system maps a stack of 4 EiB, so the thread never starts, and the
    /// work runs where usage-lib would have run it.
    #[test]
    fn work_runs_on_the_calling_thread_when_no_thread_can_start() {
        let caller = thread::current().id();
        assert_eq!(on_stack(1 << 62, || thread::current().id()), Ok(caller));
        assert_eq!(
            on_stack(1 << 62, || -> u8 { panic!("here") }),
            Err(Panic("here".to_owned()))
        );
    }

    #[test]
    fn a_command_counts_the_levels_it_nests() {
        assert_eq!(nested(1).levels(), 1);
        assert_eq!(nested(5).levels(), 5);
        let mut wide = nested(3);
        wide.subcommands.insert("d".to_owned(), nested(5));
        assert_eq!(wide.levels(), 6);
    }

    /// usage-lib's `Drop` recurses once per level, so a thread with a
    /// 64 KiB stack could not drop a command 100,000 levels deep.
    #[test]
    fn a_command_is_dismantled_without_recursion() {
        let command = nested(100_000);
        let dropped = thread::Builder::new()
            .stack_size(64 << 10)
            .spawn(move || command.dismantle())
            .unwrap()
            .join();
        assert!(dropped.is_ok());
    }
}
