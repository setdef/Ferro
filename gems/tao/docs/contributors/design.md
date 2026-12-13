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
`build`, `EventLoopWindowTarget`, `ControlFlow`, `StartCause`, the
variants of `Event` that need no window, the device events
("Device events"), the `dpi` module ("The dpi module"), and of the
keyboard `KeyCode`, `NativeKeyCode`, `RawKeyEvent`, and `ModifiersState`
("The keyboard"), `MouseScrollDelta`, `MouseButton`, and `TouchPhase`. `EventLoop#run_return` raises
`NotImplementedError` when tao hands it `WindowEvent`,
`RedrawRequested`, or `Opened`, since no Ruby class stands for them
yet; the exception ends the loop as any other from the block does.

## Device events

On Windows, tao's `EventLoop::new` registers for raw input with the
default filter, `Unfocused`, which asks for `RIDEV_DEVNOTIFY`
(`src/platform_impl/windows/event_loop.rs:200`,
`src/platform_impl/windows/raw_input.rs:128-160`), and Windows then
queues a `WM_INPUT_DEVICE_CHANGE` for each mouse and keyboard already
attached, which tao hands the loop as `DeviceEvent::Added`
(`src/platform_impl/windows/event_loop.rs:2316-2330`). So every loop's
first turn there has device events, before the block can do anything,
and a gem that refused them could run no loop on Windows at all. On a
Windows machine of the build pool, under Ruby 4.1, a loop with no window
got four `Added` in its first turn.

So the event-loop slice binds `Event::DeviceEvent`, `DeviceId`,
`ElementState`, and the variants of `DeviceEvent` that need no other
type: `Added`, `Removed`, `MouseMotion`, `Motion`, `Button`, and `Text`;
`Key` came with the keyboard ("The keyboard"), and `MouseWheel` with
`MouseScrollDelta`. These lost:

- **`set_device_event_filter` with `DeviceEventFilter::Always`, called
  by a program, or by the tests, before `run_return`.** The filter is a
  method of the target, which exists only once `EventLoop::new` has
  registered, and the arrivals are queued by then. On the same Windows
  machine, `Always` set at once, or half a second after the loop was
  built, still let the four `Added` through, and `Unfocused` or `Never`
  set again queued four more. On Linux and macOS tao ignores the filter
  (`src/event_loop.rs:274-288`), and its macOS loop hands the block
  mouse motion and buttons as device events
  (`src/platform_impl/macos/app.rs:49-120`), so the filter would not have
  kept the loop alive there either.
- **Dropping the events the gem does not bind,** rather than raising:
  the block would miss what tao hands a Rust closure, with nothing to say
  so.

tao's `DeviceId` holds a field private to tao, so Ruby holds the Rust
value, wrapped, and compares, hashes, and formats it through tao's
derives; its `Ord` is the platform's id, which only the Rust value can
compare. tao marks `DeviceId::dummy` unsafe because a dummy passed into a
tao function is undefined behavior, and no method of the gem passes a
`DeviceId` to tao. The struct variants of `DeviceEvent` keep tao's `Debug`
text, taken when tao hands them over, as `StartCause`'s do, since Rust
formats an `f64` differently from Ruby, and nothing outside tao can build them
again.

`MouseScrollDelta::LineDelta` holds two `f32`s, the only `f32` fields
of tao's events. Its `new` takes Floats and rounds each to an `f32`, as
magnus converts one (magnus 0.9.4 `src/try_convert.rs:181-186`), so the
value holds what a Rust `LineDelta` holds, and `==` and `debug` agree
with Rust's for a value Ruby built and one tao handed over. An Integer
raises `TypeError`, as the dpi module refuses one where its pixel type is
a float, since Rust doesn't compile an integer into an `f32` field.
Keeping the Float unrounded lost: `LineDelta.new(0.1, 0.0)` would then
differ from the same delta handed over by tao, and its `debug` would
print digits no `f32` holds.

tao's Cargo features are not yet sorted into built in, dropped, and
offered ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)),
so the extension builds tao's defaults: `rwh_06`, `x11`, and `dbus`
(`Cargo.toml:59-77`).

## The dpi module

tao re-exports the dpi crate as `tao::dpi` (`src/lib.rs:170`), at the
version tao locks, 0.1.2, so the gem binds it as `Ferro::Tao::Dpi`.
Citations in this section are `file:line` in dpi 0.1.2.

### The pixel type is the class of the fields

dpi's structs are generic over a pixel type `P`, which dpi implements
`Pixel` for on six integer types and two floating-point ones
(`src/lib.rs:80-126`). A Ruby value holds Integers or Floats, all of one
class, and that class stands for `P`. Every method of dpi reads a value
through `Into<f64>` before it does anything else, as `to_physical`,
`to_logical`, and `cast` do (`src/lib.rs:176-184`, `:410-421`), and every
integer a pixel type holds, and every `f32`, is exact as an `f64`. So
which integer type `P` is changes no result, and the native layer builds
each value with `f64` fields. Where a Rust call writes out a pixel type that no
argument carries, the target of `cast::<X>()` or the `Self` of
`from_physical`, the Ruby method takes it first, as the const-generic
row of `translation.md` has it, spelled as serde's data model spells the
same types (`:u32`, `:f64`). tao's API uses only `u32`, `i32`, and
`f64` pixels, so no value the gem receives has `f32` fields to tell
apart.

These lost:

- **`P` as a value each object holds,** given at `new` or by a keyword.
  Rust code compares `size == PhysicalSize::new(800, 600)`, and Rust
  infers the literals' type from `size`'s; a Ruby value holding a
  default type would answer `false` for the same comparison. The held
  type would change only the range check and the `Debug` text, which
  the class of the fields already gives.
- **A class for each pixel type**, such as `PhysicalSizeU32`: a name dpi
  doesn't have.
- **Any Numeric, unchecked:** a Rational, or an Integer past `u32`, is a
  value no `P` holds, and has no `Debug` text dpi would print.

dpi derives `Eq`, `Hash`, and `Ord` for every `P` that has them
(`src/lib.rs:148`), so the integer types have them and the floats have
only `PartialEq` and `PartialOrd`. A value of Integers therefore has
`eql?`, `hash`, `max`, `min`, and `clamp`, and a value of Floats has
Ruby's identity for the first two and none of the rest: `respond_to?`
answers `false` for them and a call raises `NoMethodError`, as
ferro-urlpattern does for a method Rust gives only some parameters.
`<=>` and the four operators follow `PartialOrd` for both, without
`Comparable`, whose `<` raises where Rust's `lt` answers `false`.

### What would panic

dpi asserts `validate_scale_factor` in every scale conversion
(`src/lib.rs:177`), `Size::clamp` panics where `f64::clamp` does
(`src/lib.rs:713-724`), and the derived `Ord::clamp` panics for a `min`
above its `max`. The gem refuses each first with `ArgumentError` and the
panic's text, and a Rust test in `dpi.rs` drives each real panic to pin
the text.

### Enums are classes

dpi's `PixelUnit`, `Position`, `Size`, and `Insets` each have a `new`
that picks the variant for a struct (`src/lib.rs:348`, `:695`, `:750`,
`:894`). So each is a class whose `new` answers a variant, and each
variant a subclass with a `new` of its own. A module, as `Event` is,
would do as well in Ruby, but RBS parity checks a `self.new` only on a
class.

### One copy of the shared methods

The eight structs share their checks and comparisons, and the four enums
their variants' methods. RBS parity fails a public method that the
class whose signature documents it doesn't own, and RDoc publishes only
what a public class's signature declares, so `internal/dpi/record.rb` writes
each shared method once and `Shared.define` defines it on every class
that uses it, as `Data.define` defines readers on its class. Writing the
methods into each class would have repeated about a hundred of them.

## The keyboard

tao defines its keyboard types itself, in `src/keyboard.rs`, adapted
from winit's, and depends on no keyboard crate: its `Cargo.toml` has no
keyboard-types. So `Ferro::Tao::KeyCode` is no relative of
ferro-global_hotkey's `Hotkey::Code`, which binds keyboard-types'
`Code`. The two enums name keys differently (`SuperLeft` against
`MetaLeft`) and hold different keys, and neither gem converts between
them, since neither crate does.

### Enums are modules of constants

`KeyCode` and `NativeKeyCode` follow `ElementState` and `DeviceEvent`:
a module, a frozen constant for each unit variant, and a class for each
variant with a field (`KeyCode::Unidentified`, `NativeKeyCode::Gtk`). A
class of constants, as ferro-global_hotkey's `Code` is, suits
keyboard-types' enum, whose variants are all units and which derives
`Ord`. tao's `KeyCode` has a variant with a field and no order, so a
class would need a subclass for `Unidentified` all the same, and its
values would read differently from the gem's other enums.

`==`, `eql?`, and `hash` compare the class and the `Debug` text. tao
derives all three, and the derived `Debug` text names the variant and
its field, so two values have the same text exactly when the derives
call them equal, and one method serves the constants and the variants
with fields.

### The constants are generated

`KeyCode` has 194 unit variants. `tasks/tao_keyboard.rb` (`rake
codes:tao`) writes their constants and signatures from the tao that
`Cargo.lock` pins, and a tooling test fails when the committed files
differ, as `tasks/keyboard_types_codes.rb` does for
ferro-global_hotkey. A hand-written list could miss a variant, or keep a
removed one, at the next tao release, and nothing else would notice:
outside tao, a `match` on a `#[non_exhaustive]` enum needs a wildcard,
so the compiler cannot check one for completeness.

The native layer keeps no table. A unit variant crosses as its name,
which is its derived `Debug` text, and the Ruby side looks up the
constant. Nothing yet hands a Ruby `KeyCode` back to tao; `to_scancode`,
which will, needs a way from a name to the Rust value.

The signatures link each variant's documentation on docs.rs instead of
copying it. tao carries those docs under the W3C Software and Document
License (tao 0.38.0 `src/keyboard.rs:7-74`), which asks for its full
notice beside every copy, and no file in Ferro is under that license.
The names are bound, since the crate's names are the gem's (ADR 006).
The enums' docs are winit's and tao's, under Apache-2.0, and are
quoted.

### What Ruby builds

`KeyCode::Unidentified`, the `NativeKeyCode` variants, `RawKeyEvent`,
and `DeviceEvent::Key` have a public `new`: none is `#[non_exhaustive]`,
so Rust code builds them too. A `NativeKeyCode` variant asks the native
layer for its `Debug` text when it is built, which converts the number
through magnus, so a number its field cannot hold raises magnus's
`RangeError`, with no range written in Ruby. The other texts, and
`KeyCode::Unidentified`'s quoted `Display`, are written in Ruby, and a
Rust test in `keyboard.rs` pins them against tao's.

### ModifiersState is ferro-global_hotkey's Modifiers again

tao's `ModifiersState` is a bitflags type, as keyboard-types' `Modifiers`
is, at the same bitflags release, 2.13.2. So the class has the shape
ferro-global_hotkey gave `Modifiers`
([`gems/global_hotkey/docs/contributors/design.md`](../../../global_hotkey/docs/contributors/design.md),
"`Modifiers::Flag` is a `Data` class"): frozen values, a `Flag` `Data`
class for `FLAGS`, an `Enumerator` subclass for each of bitflags'
iterators, and a table in the RDoc for the `&mut self` methods a frozen
value answers with a new one. A reader who knows one class knows the
other. Neither gem can load the other's code, since each gem ships alone
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Builds"), so the code is a second copy.

The derives differ, and so do the classes. keyboard-types derives `Eq`,
`Hash`, and `Ord`; tao derives only `PartialEq`
(`src/keyboard.rs:109`). So `ModifiersState` has `==` by its bits and
keeps Ruby's identity for `eql?` and `hash`, as `translation.md`'s
equality rows have it, and has no `Comparable`, `max`, or `min`. Two equal
values are then two Hash keys, which surprises a Rubyist, and a Rust
program can't use one as a `HashMap` key at all.

### Where a key arrives as a device event

When GTK connects to an X server, tao's Linux loop starts a thread that
asks it for every raw key event on the display, whichever program has
focus, and hands each over as `DeviceEvent::Key`
(`src/platform_impl/linux/event_loop.rs:260-285`,
`src/platform_impl/linux/device.rs:13-65`). On Wayland tao starts no
such thread, and the loop meets no `DeviceEvent::Key`. tao's Windows
loop sends one for raw keyboard input
(`src/platform_impl/windows/event_loop.rs:2591`), which Windows
delivers only while the program is in the foreground under the default
filter (`raw_input.rs:128-142`), and its macOS loop sends none. So a
loop on an X11 desktop meets one at the first key press.

The test of it runs its loop on an Xvfb server of the suite's own and
presses a key there with xdotool, as ferro-global_hotkey's tests do, so
it is a core test and holds in a Wayland session as well. Two options
lost. A desktop test that presses a key on the session's display fails
under CI's Wayland pass, where the loop runs on Wayland and receives
no key event ([#469](https://github.com/setdef/Ferro/issues/469)). A
desktop test that expects no key event there would check only that
nothing happened.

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
- bitflags `=2.13.2`, the version tao locks, as a dev-dependency only. A
  Rust test reads `ModifiersState`'s flag table through bitflags' `Flags`
  trait, which tao doesn't re-export, to check `Flag#debug` against
  bitflags' derived `Debug`.
