<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-global_hotkey

ferro-global_hotkey binds global-hotkey 0.11.0, the Tauri project's crate
for system-wide keyboard shortcuts, as `Ferro::GlobalHotkey`. Each file in
the `src/` of its three crates opens with a comment on its design,
and the RDoc in `sig/` gives what a caller sees. What follows spans those
files or sits in none of them: the designs the gem turned down, the
choices the translation table
([`translation.md`](../../../../docs/contributors/design/translation.md))
leaves open, what the gem leaves to its caller, and what its tests can't
reach. Citations such as `macos/mod.rs:69-76` are to global-hotkey's
`src/platform_impl/` at 0.11.0.

## The crates

`ext/ferro_global_hotkey_dylib` is a Rust `dylib` that depends on
global-hotkey from crates.io, re-exports it, and holds what another gem's
Rust needs to use it as this gem does: the Ruby object that stands for its
manager, the manager's calls, and the waits that release the GVL.
`ext/ferro_global_hotkey` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_global_hotkey_core` holds the Rust that calls
nothing in Ruby: catching a panic, the failures the gem raises,
global-hotkey's manager and where it may drop, and the waits, Carbon's
lock among them. The library links the core, and rustc has the extension
take it from there, so a process holds one Carbon lock and one list of
managers waiting to drop, whichever gems use them. A file of one name in
two crates holds the halves of one part, and this document names a file
without its crate.

An extension or library that links magnus's shared library can't build a
Rust test binary, since that library leaves Ruby's C API for the process to
supply (#554). The core has no magnus, so its unit tests stay Rust tests.
Test hooks, the other way to keep them, would put a native function and a
Ruby test behind each.

The extension and the library run on the shared libraries of `std`,
rb-sys, and magnus, with bytes below magnus, so ferro-global_hotkey
requires ferro-std, ferro-rb_sys, ferro-bytes, and ferro-magnus, and builds
as each of those gems' design documents lists for a gem that uses it,
ferro-magnus's among them
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). The library links Ruby's C API as
ferro-percent_encoding's does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"How the libraries are linked").

global-hotkey's library takes each crate in its program that has a gem of
its own from that gem's library: bitflags, crossbeam-channel,
crossbeam-utils, once_cell, and thiserror on every system, rustix and
x11rb on Linux, and on macOS objc2, block2, objc2-app-kit,
objc2-core-foundation, objc2-foundation, and what those libraries are built
on: libc, dispatch2, objc2-core-graphics, and
objc2-uniform-type-identifiers. global-hotkey's program doesn't ask for
those last four. ferro-objc2_app_kit's library brings them, since it is
built with the features of every program that uses it
([`gems/objc2_app_kit/docs/contributors/design.md`](../../../objc2_app_kit/docs/contributors/design.md),
"objc2-app-kit's features"). Each library crate the gem depends on, its
code refers to, since rustc links a crate only where code refers to it, and
`lib/ferro/global_hotkey.rb` requires each gem before the extension, so the
loader answers with the copy that gem loaded.

The other crates of global-hotkey's program that have code stay inside its
library: global-hotkey, keyboard-types, xkeysym, and windows-sys 0.59,
which Cargo treats as incompatible with the 0.61 that ferro-windows_sys
holds. So do x11rb-protocol and gethostname, inside ferro-x11rb's library,
and linux-raw-sys, inside ferro-rustix's.

## One channel and one handler

global-hotkey keeps its event channel and its handler in statics
(`src/lib.rs:87-89`), and a process holds one copy of the library, so
every gem's extension reads the one channel and meets the one handler, as
every part of a Rust program does. The crate drops a handler it ignores
and says nothing, so the gem's native handler holds a count that falls when
the crate drops it, and Ruby starts the thread that calls a Ruby handler
only for one the crate kept. A flag in Ruby, set by the first call, would
miss a handler that another gem's extension set, and the "no handler" that
the crate's first event sets.

## Plain Ruby objects

A `HotKey`, a `GlobalHotKeyEvent`, a `HotKeyState`, a `Code`, and a
`Modifiers` are objects of classes written in Ruby, two of them `Data`
classes, so none has a type record of magnus's for the library to hold, as
it holds the manager's
([ADR 010](../../../../docs/contributors/adr/010.md)). The library holds
their conversions instead: `RubyValue` (`values.rs`) gives each of the
crate's types `from_ruby` and `into_ruby`, which carry every field across.
The crate's two error types cross the same way (`error.rs`), as exceptions
of the classes the gem raises, each by the field its variant holds. This
gem's extension takes and answers all of them by the same conversions, so
its tests are the conversions' tests too, and `test/test_sharing.rb` passes
each type both ways through another extension.

`RubyValue` is a trait of the library's, and not magnus's `TryConvert` and
`IntoValue`, for two reasons. Rust lets a crate implement another crate's
trait only for a type that crate defines, and these types are
global-hotkey's. And `IntoValue` can't fail, where making one of these
objects calls Ruby methods, any of which an interrupt can end with an
exception. So a function that Ruby calls takes a `Value` and converts it in
its first line.

A conversion asks the object for its fields by its public methods and makes
one by its class's `new`, so the checks in Ruby hold for a value that any
extension made. It looks each class up by its constants every time, since a
class kept in a static would be found first by whichever Ractor asks first
([`translation.md`](../../../../docs/contributors/design/translation.md),
"Ractors"). An `Error::OsError` crosses by two private methods of its class
instead. Its `io::Error` is a `SystemCallError` on Unix and an `IOError`
elsewhere, and in Ruby the tests can pass any system in.

Other ways lost:

- **A wrapped type behind each value,** with the Ruby class a reader over
  it. magnus would do the crossing, but a `HotKey` is a struct with public
  fields and so a `Data` class
  ([`translation.md`](../../../../docs/contributors/design/translation.md),
  "Structs, enums, and builders"), whose pattern matching, `with`, and
  `Marshal` copies its users have.
- **A wrapper type for each value,** `RubyHotKey(HotKey)`, which can
  implement `TryConvert`, so a function could take one as its argument. It
  saves that first line, still can't implement `IntoValue`, and gives every
  type of the crate a second name.
- **A Ruby method that takes a value apart into plain ones,** as the gem's
  Ruby handed its extension the bits, the name, the `repeat`, and the id.
  Each other gem would call it from its Ruby and put the parts together in
  its Rust, which is the conversion written again.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_global_hotkey_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/global_hotkey.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

## A gem that uses ferro-global_hotkey

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-global_hotkey and
without it. Such a gem uses every gem `needs.yml` lists, and does for each
what its design document lists. For global-hotkey it:

- holds `ferro_global_hotkey_dylib` at `ext/ferro_global_hotkey_dylib` and
  `ferro_global_hotkey_core` at `ext/ferro_global_hotkey_core`, the paths
  they have here, since Cargo hashes a path into the names of their
  symbols, both copied from the ferro-global_hotkey it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_global_hotkey_dylib` and refers to it in its code;
- takes and makes the crate's values as Ruby objects with `RubyValue`'s
  `from_ruby` and `into_ruby`, and raises an error of the crate's with
  `error::raised`;
- takes the manager a Ruby `GlobalHotKeyManager` holds with
  `NativeManager::held_by`, and gives Ruby one with
  `NativeManager::into_ruby`;
- makes a manager with `NativeManager::new` and calls one through
  `NativeManager::with`, never through a `GlobalHotKeyManager` it makes
  itself, which would skip Carbon's lock on macOS, hold the GVL while X11
  answers on Linux, and drop on a thread that can't drop it on Windows;
- asks global-hotkey for no feature;
- locks global-hotkey and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-global_hotkey at its exact version, and requires
  `ferro/global_hotkey` before its extension.

## Dropping a manager

The garbage collector frees a manager on whichever thread sweeps it, and
`owned.rs` keeps global-hotkey's drop out of the sweep: a macOS manager
drops at the next native call on any thread, and a Windows one on the
thread that made it. Two designs that look simpler fail.

Waiting for the thread that made a macOS manager to end fails under M:N
scheduling, which every thread of a non-main Ractor runs under. A Ruby
thread's end leaves its native thread in a pool, so the gem would never
see the end, and the manager's Carbon handler and hotkeys, which belong
to the process (`macos/mod.rs:69-80`), would stay until it exits.

Closing a Windows manager's window from the sweeping thread, by posting
`WM_CLOSE`, would spare the wait for its owner. But global-hotkey keeps
the window's `HWND` private (`windows/mod.rs:25-27`), so the gem would
have to find the window among its owner's windows, and a handle reused
by then could close another program's window.

### The Windows manager and Send

magnus needs every wrapped type to be `Send`, and a Windows manager holds
an `HWND`, so `manager.rs` asserts `Send` for it, with a `SAFETY` comment
and an approved Clippy exception. A table of managers owned by each
thread, with the Ruby object holding only a key, would need neither, and
lost for two reasons. A call from another thread would come up empty
under its key, and the gem would raise an error global-hotkey never
returns; as built, the call reaches Win32 and fails with the crate's
`Error::OsError` or `Error::FailedToUnRegister`. And the collector still
frees the Ruby object on any thread, so the table would still have to
hand each manager to the thread that made it, as `Owned` does.

## Panics

No input that Ruby can pass is known to panic global-hotkey 0.11.0, so
the gem refuses an input before a call only where Rust's standard library
would panic: the `Duration` and `Instant` conversions of `recv_timeout`
and `recv_deadline` (`events.rs`). The `Mutex` unwraps in the macOS
backend panic only on a lock that an earlier panic poisoned.
`HotKey::new` shifts a `u32` left by 16 (`src/hotkey.rs:131`), which
drops the high bits. magnus raises `RangeError` for an Integer outside a
`u32` before the crate sees it. Every call still runs under
`catch_unwind` (`lib.rs`), for a panic nobody has found.

## Choices the translation table leaves open

### The order of `HotKey.new`'s arguments

`HotKey.new` takes `(mods, key, repeat, id)` by position, the order of
the crate's fields, which `Data`'s `to_h`, `deconstruct`, and `inspect`
follow too. Three other layouts lost. With `id` third and `repeat`
fourth, `new` would disagree with the struct literal Rust writes and
with `Data`'s order of members. A `repeat` taken only by keyword would
leave a member out of `Data`'s positional forms. Taking `id` only by
keyword would break more code and gain nothing.

### `new`, not `initialize`

`HotKey`, `GlobalHotKeyEvent`, and `Modifiers::Flag` check their fields
in an override of `new`, because Steep mis-checks an override of
`initialize` on a `Data` class. Each builds its value through `Data`'s
own `initialize`.

### `Modifiers::Flag` is a `Data` class

bitflags' `Flag` has two private fields and one constructor (bitflags
2.13.2 `src/traits.rs:14-28`). The table's row for a struct with a
private field covers one the crate takes back into itself, and bitflags
never takes a `Flag` back. So `Flag` is a `Data.define(:name, :value)`,
as `HotKey` and `GlobalHotKeyEvent` are, and keyword construction,
`to_h`, and `with` work alike on every value of the gem. Rust code can't
call those on a `Flag`, which is the price of the choice.

### The methods of a tuple variant

The private module `TupleVariant` gives eight error classes `new`,
`to_a`, `deconstruct`, and `debug`, and the RDoc documents them once, in
a section of `Error` and one of `Hotkey::HotKeyParseError`. A public
module can't hold them: `Error` is the class its variants subclass, and
a `deconstruct` on `Error` or on `FailedToWatchMediaKeyEvent` would be
one that Rust's unit variants lack. Nor can each class's signature list
them, since RBS parity refuses a signature on a class for a method that
only an included module defines.

### `each` without `Enumerable`

`GlobalHotKeyEventReceiver` and `Hotkey::Modifiers` answer `each`, as
Rust's `IntoIterator` has them, and don't include `Enumerable`. Without
a block, `each` answers an Enumerator, which has every `Enumerable`
method already, and neither object is an iterator in the crate.

### Deprecated constants

A caller who sets `Warning[:deprecated]` should see a warning for each
deprecated constant their code uses, never for the gem's, so
parsing `"Super"` stays quiet. So code inside the gem must not name
`Code::Hyper`, `Super`, or `Turbo`, or `Modifiers::HYPER` or `SUPER`.
Ruby warns for `const_get` as for a name in the source, so `Code::ALL`
and `Modifiers::FLAGS` are built above the `deprecate_constant` line in
their files, and must stay there.

## What the gem leaves to its caller

A gem raises its crate's errors only for what the crate returns
(`translation.md`, "The error rule"), so where global-hotkey fails
quietly or waits for good, the gem does too, and the RDoc says so. Each
case has a fix a contributor might reach for, and each fix lost.

- **A macOS manager made off the main thread** registers its hotkeys and
  never gets an event. The gem doesn't refuse it, because the crate
  doesn't (`src/lib.rs:15-18`).
- **A forked child that uses a manager it inherited** waits for good on
  Linux, where the child has no X11 thread, and on macOS uses Carbon,
  which Apple's `fork(2)` calls unsafe until `exec`. A child forked
  while another thread held Carbon's lock (`carbon.rs`) inherits the
  lock held. The gem doesn't look for a fork, which would take
  `pthread_atfork` or a stored process id, and doesn't reset its lock in
  the child: either would make one step of something unsupported less
  likely to hang, with no promise the gem could keep. It makes both
  waits end on Ruby's interrupts instead, so `Timeout`, a signal, and
  the process's exit end them.
- **A Linux manager whose X11 thread can't connect**, for want of an X
  server or a file descriptor, answers `Ok` for every later call
  (`x11/mod.rs:31-53`), and the crate keeps the reason to itself unless
  it is built with `tracing`. A check before `new` would guess at a
  failure the gem can't see.
- **A handler that raises** ends the handler's thread, and the events
  after it are dropped. Restarting the thread, or sending later events
  to the receiver, would keep delivery alive where a Rust handler's
  panic ends the crate's thread or the process.
- **A Linux call that an interrupt abandons** leaves its thread
  (`wait_thread.rs`) waiting for the X server. A caller that retries a
  hung call piles those threads up, and the gem doesn't cap them, since
  the crate's calls have no cap either.

## Builds and dependencies

Each dependency's reason is written here, as CONTRIBUTING.md's "Reuse
before you build" asks of a new dependency.

- global-hotkey `=0.11.0`, with neither of its features ("What the gem
  does not bind"). Cargo hashes a crate's features into the names of its
  symbols, so the library that other gems use could offer none
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
- crossbeam-channel 0.5, the channel crate global-hotkey already uses, from
  ferro-crossbeam_channel's library. The event wait selects over the
  crate's channel and a cancel channel (`gvl.rs`), since a crossbeam `recv`
  can't be canceled from outside, and the handler forwards events on a
  channel of its own (`events.rs`).
- magnus with its `rb-sys` feature, for `protect`, which catches the
  `longjmp` an interrupt makes out of `rb_thread_call_without_gvl`
  (`gvl.rs`). The feature doesn't add a crate.
- bitflags `=2.13.2`, the version keyboard-types locks, as a
  dev-dependency only. A Rust test checks `flag_debug` against bitflags'
  own `Debug` for every flag, and reading the flag table takes bitflags'
  `Flags` trait, which neither keyboard-types nor global-hotkey
  re-exports.

magnus is ferro-magnus's copy, patched for Ruby 4.1, and the Windows
build workarounds in `extconf.rb` are every gem's
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Builds").

### Test hooks

The handler tests and the macOS lock tests read state inside the native
layer, for which global-hotkey has no method, so the hooks exist only in
the repository's builds. They are all in the extension: a feature of the
library's would change the names of its symbols, and an extension built as
another gem's is wouldn't find them. So the count of the calls inside
Carbon's lock runs in the operation the extension hands
`NativeManager::with` (`probe.rs`), which runs it under the lock. The chain
runs through several files:

1. `Cargo.toml` declares an empty feature, `test-hooks`, which gates the
   hooks, private singleton methods of `Native`. `rbs:parity` checks only
   public methods, so the shipped signatures leave them out.
2. `extconf.rb` adds the feature when mkmf's
   `enable_config("test-hooks", false)` is true, that is, when the build
   gets `--enable-test-hooks`. rb_sys 0.9.130 passes `--features` only
   for a list that isn't empty (`cargo_builder.rb:77`), so a Make
   variable alone can't add it.
3. `tasks/ferro_gems.rb` gives the gem `test_hooks: true`, so the
   compile tasks pass the option through rake-compiler's
   `config_options`, Clippy runs with the feature and without it, and
   the Rust tests run with it.
4. RubyGems passes the option only when the person installing gives it,
   so an installed gem has no hooks. A build with them defines
   `Native::TEST_HOOKS`, and the packaging check, which compiles the
   unpacked package with no options, fails if the gem's smoke script
   finds it defined.

## Tests

Most of what the tests need is in `test/test_helper.rb` and each file's
opening comment. Two traps span files.

Every Linux test shares one private Xvfb server. A test that stops it
with `SIGSTOP`, so that a call waits, resumes it in an `ensure`, since
every later test needs it.

A Linux `unregister` returns before the X server lets go of the keys:
global-hotkey sends its ungrabs without waiting for a reply
(`x11/mod.rs:211-215`), and x11rb sends a request only when a later one
waits for a reply, such as that manager's next `register`. A test that
grabs a combination another manager in its process just unregistered
gets `AlreadyRegistered`. So a test that checks a grab runs its managers
in a child Ruby, or grabs a combination no other test in its process
grabs.

### What no test reaches

These need a person or a permission, so check a change to them by hand:

- a held key's repeats on Windows (`windows/mod.rs:82`), which need the
  system's key repeat;
- the macOS media-key swallow (`macos/mod.rs:441-444`), which needs the
  event tap and so the Input Monitoring permission;
- the window server's match of a pressed key against a registered hot
  key on macOS;
- a media key's event tap once the process has the Accessibility or
  Input Monitoring permission (`macos/mod.rs:218-258`), where the tap
  would take the session's media keys;
- a macOS manager made off the main thread.

To check the window server's match by hand, register Control-Option-Shift-Command-F19 on
the main thread, run Carbon's `RunCurrentEventLoop` there through Fiddle
in short slices, read the receiver with `try_iter` between them, and
press the combination.

## What the gem does not bind

The gem binds every public item of global-hotkey 0.11.0 and defers
nothing. global-hotkey has no `#[doc(hidden)]` or `#[deprecated]` item.
Its three backends sit behind one private module
(`src/platform_impl/mod.rs:5-33`), so it has no public item for one
platform, and the gem has no signature file for one. Only `CMD_OR_CTRL`
(`src/hotkey.rs:33-36`), the `CmdOrCtrl` of a parsed hotkey, and each
backend's behavior differ by platform.

These have no Ruby counterpart:

| global-hotkey 0.11.0 | Citation | Why |
|---|---|---|
| `Result<T>` | `src/error.rs:27-28` | an alias for a `Result`, which a Ruby method expresses by answering or raising |
| feature `serde`: `Serialize` and `Deserialize` for `HotKey`, `HotKeyState`, `GlobalHotKeyEvent` | `Cargo.toml` `[features]`; `src/hotkey.rs:80-101`, `src/lib.rs:65`, `:75` | dropped ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)): it reaches only Rust's serde, and a Ruby program serializes with Ruby's tools; the text serde writes for a `HotKey` is `HotKey#to_s`, and `HotKey.from_str` reads it |
| feature `tracing` | `Cargo.toml` `[features]`; `x11/mod.rs:34-37` | dropped ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)): it logs only why the X11 thread stopped, to a tracing subscriber a Ruby process doesn't have |
| `Send` and `Sync` on every type | auto traits | translated: the extension is Ractor-safe, the values are shareable, and a manager is shareable where the crate's is `Sync` |
| `UnwindSafe` and `RefUnwindSafe` for the receiver | crossbeam-channel `src/channel.rs:739-740` | dropped: unwind safety is the Rust compiler's check on a value that crosses `catch_unwind`, and has no Ruby meaning |

global-hotkey's `GlobalHotKeyEventHandler`, its two statics, and
`GlobalHotKeyEvent::send` are private (`src/lib.rs:85-89`, `:126`).
`hotkey` re-exports only `Code` and `Modifiers` from keyboard-types
(`src/hotkey.rs:30`), so the rest of keyboard-types is outside
global-hotkey's API.

Three other crates' items are outside it too, and stay unbound:

- crossbeam's `Select`, which waits on several receivers at once. A Rust
  program reaches it only by depending on crossbeam-channel, which
  global-hotkey doesn't re-export.
- bitflags' `parser` module: `to_writer` and `from_str`, with their
  `_truncate` and `_strict` forms, `ParseError`, `WriteHex`, and
  `ParseHex` (bitflags 2.13.2 `src/parser.rs`). They are free functions
  generic over `Flags`, not methods global-hotkey or keyboard-types
  gives `Modifiers`, and a Rust caller reaches them only by depending on
  bitflags.
- bitflags' `#[doc(hidden)]` items that `Modifiers` carries:
  `Iter::__private_const_new` and `IterNames::__private_const_new`
  (`src/iter.rs:27-36`, `:85-96`), and the `BitFlags` trait
  (`src/traits.rs:460-474`). `BitFlags` is `#[deprecated]` too, and the
  table's row for a hidden item applies. `Flags`, the trait it points
  to, is bound.
