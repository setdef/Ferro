<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-tao

ferro-tao binds tao 0.38.0, which opens windows and runs the event loop
that delivers their events. This document holds what the code, its
comments, and the RDoc cannot say in one place: the choices a reader
would otherwise make differently, and the records Ferro asks of every
gem. [`translation.md`](../../../../docs/contributors/design/translation.md)
holds the rules the gem follows; this document records only where
ferro-tao had to decide. Citations are `file:line` in tao 0.38.0 unless
they name another crate.

## What the gem binds so far

The gem binds tao a part at a time, and lands each part with no
CHANGELOG entry until the parts make a release a user can build on
(`docs/contributors/design/repository.md`, "Releasing through Cutter").
It binds the event loop: `EventLoop`, `EventLoopBuilder`'s `new` and
`build`, `EventLoopWindowTarget`, `ControlFlow`, `StartCause`, and the
variants of `Event` that need no window. `EventLoop#run_return` raises
`NotImplementedError` when tao hands it `WindowEvent`, `DeviceEvent`,
`RedrawRequested`, or `Opened`, since no Ruby class stands for them yet;
the exception ends the loop as any other from the block does.

tao's Cargo features are not yet sorted into built in, dropped, and
offered ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)),
so the extension builds tao's defaults: `rwh_06`, `x11`, and `dbus`
(`Cargo.toml:59-77`).

## Threads

tao's `EventLoop` and `EventLoopWindowTarget` are neither `Send` nor
`Sync` (`src/event_loop.rs:35-55`), and magnus wraps only `Send` types
(magnus 0.9.4 `src/typed_data.rs:415-417`). `thread_bound.rs` keeps each
value in a table of its thread's own and gives Ruby only the key, so
another thread's call finds nothing and raises `ThreadError`, and a key
the garbage collector frees on another thread leaves the value to its
thread. An `unsafe impl Send` around the value would do the same with a
Clippy exception and a promise the compiler cannot check; the table
needs neither.

tao builds a loop only on the main thread. On Linux and Windows its test
is the first statement of `EventLoop::new`
(`src/platform_impl/linux/event_loop.rs:211-214`,
`src/platform_impl/windows/event_loop.rs:172-182`), so the gem catches
the panic, which has touched nothing yet, and raises `ThreadError` with
its text, as the error rule asks. A check of its own before the call
would need `unsafe` code to read the thread's id on Linux, and tao's
private static on Windows. On macOS tao registers its run loop observers
before its test (`src/platform_impl/macos/event_loop.rs:161-168`), so the
gem makes the same test first, with objc2's `MainThreadMarker`.

## The block and the control flow

tao calls a closure with the event, the target, and `&mut ControlFlow`.
Ruby has no mutable reference to a frozen value, so the block answers
the control flow, and the native layer writes it through tao's
reference. That is translation.md's row for a `&mut` into a place Ruby
holds as a frozen value: the block is the scope of the borrow, and what
it answers is stored, with `TypeError` for any other class. These lost:

- A mutable holder yielded in place of the value, with a setter: a type
  and methods tao does not have.
- Keeping the previous control flow when the block answers something
  else: a block that answers `nil` by mistake would leave the loop in a
  state nobody chose, where the row refuses it.
- A setter on the target, as later winit releases have: tao 0.38.0 has
  none.

The block is called inside AppKit's, GTK's, or Win32's frames, which a
Ruby exception must not cross by `longjmp`. magnus calls the block under
`rb_protect`, so an exception, `break`, or `throw` comes back as a
value. The native layer keeps it, sets `ControlFlow::Exit`, calls Ruby no
more, and returns it once `run_return` has returned, where magnus raises
it or resumes the jump. A Rust panic in tao's closure ends the loop the
same way on macOS (`src/platform_impl/macos/event_loop.rs:224-233`,
`:269-296`), and unwinds out of `run_return` on Linux, so no
`LoopDestroyed` follows it there either.

## The GVL

The loop keeps the GVL and hands it over once each turn, as
translation.md's error rule records for a crate's run loop, with the
reasons in Tokra's ADR 012. The hand-off is `Thread.pass`, which magnus
calls under `rb_protect`, after the block has answered
`RedrawEventsCleared`, the last event of each turn on every platform. An
interrupt it runs, such as `Interrupt` from Ctrl-C, ends the loop as an
exception from the block does.

Ruby's timer would still preempt the main thread at a Ruby method call
about every 100 ms without the hand-off, so a busy thread is not starved
outright, but a turn of the loop would let it in that rarely. While tao
waits in the system for the next event, no turn ends and no other Ruby
thread runs; the RDoc tells the user to poll or wait until a time where
another thread must run.

## What tao does on one system alone

The gem passes two of tao's behaviors through unchanged, since a Rust
program meets them too, and the RDoc tells the user. On Linux, a
`WaitUntil` with nothing queued waits for GTK's next event and sets no
timer for its time (`src/platform_impl/linux/event_loop.rs:1118-1143`,
`:1186`), so a loop with no window sleeps past it. On macOS, a second
`run_return` keeps the first one's `ExitWithCode`, which tao hands the
block only a copy of (`src/platform_impl/macos/app_state.rs:95-106`,
`:271-281`), though tao's docs say each call starts from `Poll`
(`src/event_loop.rs:136-140`). So each desktop test runs one loop in a
child process of its own, and the test of a deadline uses one already
past.

## Run, and the end of the process

tao's `run` is `run_return` and then `std::process::exit` with its code
on every platform (`src/platform_impl/macos/event_loop.rs:196-202`,
`linux/event_loop.rs:1027-1033`, `windows/event_loop.rs:221-227`). The
gem's `run` is the same composition with Ruby's `exit`. Calling tao's
`run` would end the process from inside the extension, skipping Ruby's
`at_exit` blocks and losing Ruby's buffered output, where Rust's `exit`
flushes Rust's own (`library/std/src/process.rs:2585-2588`); `exit!`
would lose the output too. Ruby's `exit` also runs `ensure` clauses,
which Rust's exit does not run for the stack it leaves, and a `rescue
SystemExit` can stop it, as it can any Ruby program's `exit`.

## Values across the boundary

The native layer hands Ruby each event and control flow as a tagged
Array, a variant's name as a Symbol and then its fields (`raw.rs`), and
the gem's Ruby builds the values, so the enums are plain frozen Ruby
objects that RDoc, RBS, and Steep read. An `Instant` crosses as a signed
count of nanoseconds from a reading of now that each side takes, as
ferro-time's do, so a time can differ from Rust's by the microseconds
between the two readings.

tao marks `StartCause`'s struct variants and `Event::Reopen`
`#[non_exhaustive]`, so no code outside tao can build one, and their
Ruby `new` is private. A `StartCause` with times keeps tao's `Debug`
text, taken when tao hands it over, since nothing can build the Rust
value again to format it, and Rust prints an `Instant` in each system's
own form. The other values' `debug` is the text Rust's derived `Debug`
prints for their fields, and `ControlFlow::WaitUntil`'s is formatted from
an `Instant` built again from its time.

## Dependencies

- tao `=0.38.0`, the crate the gem binds.
- magnus 0.9.4 and rb-sys 0.9.130, as every gem
  ([ADR 003](../../../../docs/contributors/adr/003.md)).
- objc2 0.6.5, on macOS only, which tao already locks, for the test of
  the main thread ("Threads").
