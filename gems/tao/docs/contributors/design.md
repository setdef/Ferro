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

The gem binds tao a part at a time. It binds the event loop: `EventLoop`, `EventLoopBuilder`'s `new` and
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
`DeviceId` to tao. "Values across the boundary" says what the struct variants of
`DeviceEvent` keep.

`MouseScrollDelta::LineDelta` holds two `f32`s, the only `f32` fields
of tao's events. Its `new` rounds each Float to an `f32`, as magnus
converts one (magnus 0.9.4 `src/try_convert.rs:181-186`), so the value
holds what a Rust `LineDelta` holds, and `==` and `debug` agree with
Rust's for a value Ruby built and one tao handed over. Keeping the Float
unrounded lost: `LineDelta.new(0.1, 0.0)` would then
differ from the same delta handed over by tao, and its `debug` would
print digits no `f32` holds.

## The dpi module

tao re-exports the dpi crate as `tao::dpi` (`src/lib.rs:170`), so
`Ferro::Tao::Dpi` is a constant that names ferro-dpi's module, as
`Ferro::Url::FormUrlencoded` names ferro-form_urlencoded's. ferro-tao
binds no item of dpi's, and ferro-dpi's design document holds what the
binding decides
([`gems/dpi/docs/contributors/design.md`](../../../dpi/docs/contributors/design.md)).
tao locks the dpi that ferro-dpi binds, and `test/test_gem.rb` fails when
the two differ.

tao's library uses dpi from ferro-dpi's. None of
dpi's values cross the extension: a `MouseScrollDelta::PixelDelta`'s
position is built in Ruby from two Floats.

## The rwh_06 module

tao re-exports raw-window-handle 0.6 as `tao::rwh_06` (`src/lib.rs:155-156`),
so `Ferro::Tao::Rwh06` is a constant that names ferro-raw_window_handle's
module, as `Ferro::Tao::Dpi` names ferro-dpi's. The name is tao's in Ruby's
case, as `FormUrlencoded` is form_urlencoded's. ferro-tao binds no window
yet, so no handle crosses its extension.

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

`KeyCode` has 194 unit variants, and `tasks/tao_keyboard.rb` writes
their constants and signatures, as `tasks/keyboard_types_codes.rb` does
for ferro-global_hotkey. A hand-written list could miss a variant, or
keep a removed one, at the next tao release, and nothing else would
notice: outside tao, a `match` on a `#[non_exhaustive]` enum needs a
wildcard, so the compiler cannot check one for completeness.

A unit variant crosses to Ruby as its name, which is its derived `Debug`
text, and the Ruby side looks up the constant. The way back needs a table:
tao's `FromStr` doesn't read the names (`src/keyboard.rs:672-822`), and its
`serde` feature, which does, is dropped ("tao's features"). The same script
writes the table, `ext/ferro_tao_core/src/keyboard/units.rs`, so it has the
variants Ruby has.

The signatures link each variant's documentation on docs.rs instead of
copying it, for the license reason `tasks/tao_keyboard.rb` gives. The
names are bound, since the crate's names are the gem's (ADR 006). The
enums' docs are winit's and tao's, under Apache-2.0, and are quoted.

### What Ruby builds

`KeyCode::Unidentified`, the `NativeKeyCode` variants, `RawKeyEvent`,
and `DeviceEvent::Key` have a public `new`: none is `#[non_exhaustive]`,
so Rust code builds them too. A `NativeKeyCode` variant asks the native
layer for its `Debug` text when it is built, which converts the number
through magnus, so a number its field cannot hold raises magnus's
`RangeError`, with no range written in Ruby. The other texts, and
`KeyCode::Unidentified`'s quoted `Display`, are written in Ruby.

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
equality rows have it, and has no `Comparable`, `max`, or `min`.

### Where a key arrives as a device event

tao's Linux loop meets a `DeviceEvent::Key` on X11 and none on Wayland,
as `gems/tao/test/test_keyboard_runs.rb` says. tao's Windows
loop sends one for raw keyboard input
(`src/platform_impl/windows/event_loop.rs:2591`), which Windows
delivers only while the program is in the foreground under the default
filter (`raw_input.rs:128-142`), and its macOS loop sends none. The
test runs on an Xvfb server of the suite's own, so it is a core test and
holds in a Wayland session as well. Two options lost. A desktop test that presses a key on the session's display fails
under CI's Wayland pass, where the loop runs on Wayland and receives
no key event ([#469](https://github.com/setdef/Ferro/issues/469)). A
desktop test that expects no key event there would check only that
nothing happened.

## The crates

`ext/ferro_tao_dylib`, the library, is a Rust `dylib` that depends on tao from
crates.io, re-exports it, and holds what another gem's Rust needs to use tao as
this gem does: the Ruby objects that hold tao's event loop and its target, the
loop's run, the conversions of tao's values, and the exceptions its panics
become. `ext/ferro_tao` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_tao_core` holds the Rust that calls nothing in Ruby:
catching panics, the table of thread-bound values, and the texts and numbers
that cross to Ruby. The library links the core, and rustc has the extension
take it from there, so a process holds one table of those values, whichever
gems use it.

tao and the crates that only tao uses, such as GTK's on Linux and
core-graphics on macOS, are compiled into the library. Every other crate of
tao's program comes from the shared library of its gem: tao's library depends
on the library crates and refers to each, so that rustc links against them
instead of building copies. `extconf.rb` copies into `ext/` the library crates
of the gems `needs.yml` lists, and into `vendor/magnus_magnus` the patched
magnus, and the gem carries none of their libraries. `needs.yml` lists the gems
for every system, since a gemspec has one list of dependencies, and on a
system that doesn't use a crate its gem loads nothing
([`repository.md`](../../../../docs/contributors/design/repository.md),
"A crate that only some systems use"). The library's `Cargo.toml` gives each
library crate the systems whose tao uses its crate.

smallvec is the crate whose features tao's program changes: glib asks for
`const_new` and `union`, which ferro-smallvec's library builds, so tao uses
that library as ferro-idna does (#504).

The core is separate for the tests. An extension or library that links magnus's
shared library can't build a Rust test binary (#554), so every Rust test is in
`ferro_tao_core`, which links tao and no Ruby and so drives tao's real panics.
Test hooks, the other way to keep the tests, lost as they did for ferro-idna. A
file of one name in two crates holds the halves of one part, and this document
names a file without its crate.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it, and
  the extension carries a run-time search path of `$ORIGIN`. The library links
  with the LLD that rustup's toolchain has, so that it records each shared
  library it imports from
  ([ferro-std's design](../../../std/docs/contributors/design.md), "The linker
  on Linux"). A toolchain with none links with the C compiler's linker, and
  its library may lack a record, as an extension built there may. On musl it
  is the LLD on `PATH` (ferro-std's design, "Linux with musl").
- macOS: the library's install name is `@rpath/libferro_tao_dylib.dylib`, and
  the extension carries an rpath of `@loader_path`.
- Windows: `lib/ferro/tao.rb` adds the extension's folder to the DLL search,
  with ferro-std's `DllFolders`, before it requires the extension.

Beside a library it wasn't built against, the extension imports names the
library lacks, and Ruby raises `LoadError` as it requires the gem, on every
system: on macOS because `build.rs` links the extension with `-bind_at_load`.

## tao's features

tao's features (`Cargo.toml:59-77`) sort as
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
has it:

| tao 0.38.0 feature | Kind | Why |
|---|---|---|
| `rwh_06` (a default) | built in | adds the window and display handles that ferro-raw_window_handle binds, and excludes nothing |
| `x11` (a default) | offered | with it, a loop on X11 delivers `DeviceEvent::Key` (`src/platform_impl/linux/event_loop.rs:259-285`) |
| `dbus` (a default) | offered | with it, tao hears of a change of the system's theme (`src/platform_impl/linux/event_loop.rs:289-296`), and links libdbus, which not every machine has |
| `serde` | dropped | reaches only Rust's serde; it also turns on dpi's `serde`, which ferro-dpi's library lacks |
| `rwh_04`, `rwh_05` | dropped | give the same handles as types of raw-window-handle 0.4 and 0.5, which Cargo treats as other crates, and which no Ferro gem binds |

The library is built with `rwh_06`, `x11`, and `dbus`, tao's defaults, in every
install. `x11` and `dbus` are still to be offered (#347, item 8). Each changes
what tao answers, so a library that other gems share may offer them. The
library then records the installer's choice with ferro-std's `LibraryFeatures`,
as ferro-rfd's does
([its design](../../../rfd/docs/contributors/design.md), "Backends and Cargo
features"), since Cargo hashes the features into the names of tao's symbols.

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
gem's `run` is the same composition with Ruby's `exit`, in the library's
`run_block`. Calling tao's
`run` would end the process from inside the extension, skipping Ruby's
`at_exit` blocks and losing Ruby's buffered output, where Rust's `exit`
flushes Rust's own (`library/std/src/process.rs:2585-2588`); `exit!`
would lose the output too. Ruby's `exit` also runs `ensure` clauses,
which Rust's exit does not run for the stack it leaves, and a `rescue
SystemExit` can stop it, as it can any Ruby program's `exit`.

## Values across the boundary

The library hands Ruby each event and control flow as a tagged Array, a
variant's name as a Symbol and then its fields (`raw.rs`), and the gem's Ruby
builds the values, so the enums are plain frozen Ruby objects that RDoc, RBS,
and Steep read. An `Instant` crosses as a signed count of nanoseconds from a
reading of now that each side takes, as ferro-time's do, so a time can differ
from Rust's by the microseconds between the two readings.

tao marks `StartCause`'s struct variants, those of `DeviceEvent`,
`Event::DeviceEvent`, and `Event::Reopen` `#[non_exhaustive]`, so no code
outside tao can build one, and their Ruby `new` is private. Each but `Reopen`,
whose text Ruby writes, keeps tao's `Debug` text, taken when tao hands it over,
since Rust prints an `Instant` in each system's form and an `f64` differently
from Ruby. The other values' `debug` is the text Rust's derived `Debug` prints
for their fields, and `ControlFlow::WaitUntil`'s is formatted from an `Instant`
built again from its time.

## Values in another gem

`RubyValue` (`values.rs`) gives each of tao's types that a plain Ruby object
stands for `from_ruby` and `into_ruby`, which carry every field across, as
ferro-global_hotkey's does
([its design](../../../global_hotkey/docs/contributors/design.md), "Plain Ruby
objects", has the ways that lost). The loop's run gives a block its events and
reads its control flows with the same conversions. An object of
`ModifiersState::Flag`, bitflags' `Flag`, doesn't cross: tao doesn't re-export
the type, and none of its functions takes or answers one.

A value that only tao builds can't be built again from the fields Ruby has. So
its Ruby object holds tao's value as well, in a private `Native::Kept`
(`kept.rs`), and `from_ruby` answers that value, with its times to the
nanosecond. A `Kept` is frozen and holds a value that is `Send` and `Sync`, so
the object that holds it is shareable where it was. Marshal leaves the value
out, as it does usage's in ferro-usage_lib's `KdlError`: the copy answers what
Ruby reads, and `from_ruby` refuses it with a `TypeError` that says why. The
hooks Marshal calls are written in Ruby, since a Ractor other than the main one
may not call a method of this extension's.

Other ways for such a value to cross lost:

- **A type of the library's for each such variant,** with the fields public.
  Another gem would get something that no function of tao's takes, where #470
  asks for the crate's value.
- **A patched tao without the attribute.** The gem would bind a tao that isn't
  the release.
- **No crossing.** Another gem's method couldn't take an event that ferro-tao's
  loop handed a Rubyist.

## A loop in another gem

`NativeEventLoop` (`event_loop.rs`) makes a loop, takes the one a Ruby
`EventLoop` holds (`held_by`), and gives Ruby one (`into_ruby`). `run_return`
and `run` take a handler written in Rust, which gets tao's event, the target,
and the control flow, and answers the control flow to store or an error.
`run_return_block` and `run_block` take a Ruby block, which they give Ruby's
values, and are what ferro-tao's methods call. All four check the thread,
hand the GVL over at the end of each turn, catch a panic, and end the loop after
an error, an exception, or a `break`, so the other gem's author writes none of
it (#470). `create_proxy` answers tao's proxy of the loop. The library has a
function for each part of the loop that ferro-tao binds, and a part it comes to
bind, such as a window, brings the functions that part needs.

`UserEvent` is an alias for the user event's type, tao's `()` until #347 binds
`with_user_event`, so that another gem's Rust follows a change of it.

A panic in another gem's handler unwinds through tao's code, and raises
`Ferro::Tao::Error` as one of tao's does.

Other ways for another gem to run a loop lost:

- **The forms for a block alone.** A gem whose Rust handles events, as one that
  puts a web view in a window does, would make Ruby objects of every event, or
  call tao's `run_return` itself and write the hand-off and the refusals again.
- **A closure lent tao's loop,** beside the four or in place of them. The
  closure could call tao's `run_return` itself, and skip the hand-off, the
  refusals, and the end after an exception.

`test/through_another_gem.rb` runs the gem's tests again with each method that
reaches tao replaced by a fixture's, which stands for another gem's, so a test
of a promise in the reference is a test of what that gem's users get.

## A gem that uses ferro-tao

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-tao and without it.
Such a gem uses every gem `needs.yml` lists, and does for each what its design
document lists. For tao it:

- holds `ferro_tao_dylib` at `ext/ferro_tao_dylib` and `ferro_tao_core` at
  `ext/ferro_tao_core`, the paths they have here, since Cargo hashes a path
  into the names of their symbols, both copied from the ferro-tao it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_tao_dylib` and refers to it in its code;
- takes and makes tao's values as "Values in another gem" says, and runs a loop
  as "A loop in another gem" says, never with tao's `run_return` or `run`;
- makes every other call into tao through `error::caught`, which raises a panic
  as this gem does;
- asks tao for no feature the library lacks;
- locks tao and every crate below it at the versions this gem's `Cargo.lock`
  locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-tao at its exact version, and requires `ferro/tao` before its
  extension.

On Linux such a gem's build links the library, which links the system's GTK 3
and D-Bus, so whoever compiles it needs their development packages, as whoever
compiles ferro-tao does.

## Dependencies

- tao `=0.38.0`, the crate the gem binds.
- magnus 0.9.4 and rb-sys 0.9.130, as every gem
  ([ADR 009](../../../../docs/contributors/adr/009.md)).
- objc2 0.6.5, on macOS only, which tao already locks, for the test of
  the main thread ("Threads").
- bitflags `=2.13.2`, the version tao locks, as a dev-dependency only. A
  Rust test reads `ModifiersState`'s flag table through bitflags' `Flags`
  trait, which tao doesn't re-export, to check `Flag#debug` against
  bitflags' derived `Debug`.
