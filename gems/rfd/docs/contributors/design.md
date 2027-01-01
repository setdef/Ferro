<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-rfd

ferro-rfd binds rfd 0.18.0, the system's file and message dialogs. This
document holds what the code, its comments, and the RDoc cannot say in
one place: how the Ruby and Rust halves divide the work, the choices a
reader would otherwise make differently, and the records Ferro asks of
every gem. [`translation.md`](../../../../docs/contributors/design/translation.md)
holds the rules the gem follows; this document records only where
ferro-rfd had to decide. Citations are `file:line` in rfd 0.18.0 unless
they name another crate.

## Ruby above, Rust below

The native functions on the private `Ferro::Rfd::Native` take and return
plain Ruby data: a set of buttons or a dialog's answer crosses as a tagged
Array, such as `[:OkCustom, label]`, which the native layer matches back to
rfd's type, and a parent window as its two handles of
ferro-raw_window_handle's. Only
`Native::Future` wraps a Rust value (`Native::NoClone`, under
"Ractors", holds nothing). So the builders, the enum values, the
handles, and `FileHandle` are ordinary Ruby objects: RDoc, RBS, and
Steep read all of them, and a frozen one is shareable between Ractors
with no Marshal hook.

## The crates

`ext/ferro_rfd_dylib`, the library, is a Rust `dylib` that depends on rfd from
crates.io, re-exports it, and holds what another gem's Rust needs to use rfd as
this gem does: the calls that show a dialog, the Ruby object that holds one of
rfd's futures and the wait on it, and the conversions of rfd's values to and
from Ruby's. `ext/ferro_rfd` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_rfd_core` holds the Rust that calls nothing in Ruby:
rfd's builders and calls, its futures and the polls that threads share, the
parent's handles, and the refusals. The library links the core, and rustc has
the extension take it from there.

The extension reads what a Ruby builder kept, calls the library, and answers
plain Ruby data, so a dialog that ferro-rfd shows and one that another gem
shows run the same code. The library wraps rfd's future, so a process has one
type record for it
([ADR 010](../../../../docs/contributors/adr/010.md)), and each gem waits on
the futures another makes.

An extension or library that links magnus's shared library can't build a Rust
test binary (#554), so the Rust tests are all in the core. A file of one name
in two crates holds the halves of one part, and this document names a file
without its crate.

## The crates it shares

A process holds one copy of each crate
([ADR 008](../../../../docs/contributors/adr/008.md)), so ferro-rfd's
program takes every crate that another Ferro gem holds from that gem's shared
library. `needs.yml` lists the gems, and rustc links what is left into rfd's
library: rfd and the crates that only rfd's program uses, such as Wayland's and
pollster. ferro-tao's program contains GTK's crates too, and no gem holds them
(#602), so a process with a GTK build of ferro-rfd has a second copy of
them beside ferro-tao's.

The list is one for every build. A gemspec's dependencies can't follow an
install's option flags, so the gem requires the gems of memchr, futures-core,
futures-io, and pin-project-lite, which only the GTK4 build's program
contains. For the same reason each target's library crates are linked whatever
the backend: a list per option set would have to follow rfd's dependencies
through each of them, and a library a build doesn't call is still the one copy
in the process. objc2-core-graphics is on the list because ferro-objc2_app_kit
builds objc2-app-kit with it.

A build that asks a crate below rb-sys's build script for another feature
changes the names of rb-sys's and magnus's symbols, as GTK4's macros do
([ferro-rb_sys's design](../../../rb_sys/docs/contributors/design.md),
"Crates that only a build uses").

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it, and
  the extension carries a run-time search path of `$ORIGIN`. The library links
  with the LLD that rustup's toolchain has, so that it records each shared
  library it imports from
  ([ferro-std's design](../../../std/docs/contributors/design.md), "The linker
  on Linux"). A toolchain with none links with the C compiler's linker, and
  its library may lack a record, as an extension built there may. On musl it
  is the LLD on `PATH` (ferro-std's design, "Linux with musl").
- macOS: the library's install name is `@rpath/libferro_rfd_dylib.dylib`, and
  the extension carries an rpath of `@loader_path`.
- Windows: `lib/ferro/rfd.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

Beside a library it wasn't built against, the extension imports names the
library lacks, and Ruby raises `LoadError` as it requires the gem, on every
system: on macOS because `build.rs` links the extension with `-bind_at_load`.

## Values in another gem

`RubyValue` (`values.rs`) gives each of rfd's types `from_ruby` and
`into_ruby`, which carry every field across, as ferro-global_hotkey's does
([its design](../../../global_hotkey/docs/contributors/design.md), "Plain Ruby
objects", has the ways that lost). They rest on the functions the extension
reads and writes the same values with (`parts.rs`).

- **A dialog crosses as its settings:** a `FileDialog` as the core's
  `FileSettings`, a `MessageDialog` as `MessageSettings`, and each async one as
  those in a type of its own. `from_ruby` copies the settings, and the Ruby
  dialog stays usable. `Dialog::take` uses it up, under the name the caller
  gives, unless it is frozen, for a function that shows the dialog, as rfd's
  terminal methods take `self`. Both refuse a dialog already used up with the
  gem's `IOError`. `into_ruby` answers a dialog that nothing has used.
- **A parent is in those settings,** as the numbers its handles hold
  (`handles::parent_of`), so it is looked up as the dialog runs ("AppKit
  windows by number").
- **A future crosses as itself:** `Future::into_ruby` gives Ruby a
  `Ferro::Rfd::Future`. `Future::value_of` waits on one as `Future#value` does
  and uses it up as that does, under its lock, once it has the answer, so an
  interrupt leaves it pending. A gem that keeps a future in Rust waits with
  `Future::answer`. Each answers what rfd's future finished with, or raises
  rfd's panic.

Another gem shows a dialog with the functions of `dialogs.rs`, which take the
settings. The library sees every field, so it refuses what rfd would panic on,
looks the parent up, releases the GVL, checks the thread, and raises a panic,
and the other gem's author writes none of it (#470).

Other ways for a gem to show a dialog lost:

- **A closure that runs rfd's builder,** which the library would call with the
  parent looked up, the GVL released, and panics caught. rfd's builders keep
  their fields to the crate (`src/file_dialog.rs:20-30`), so the library
  couldn't see a title or a filter, and each author would write the refusals
  again. In the GTK3 build, a NUL byte that one missed would end the process
  ("Inputs rfd is known to panic on").
- **The settings, and that closure for a gem whose crate calls rfd itself.** It
  has the closure's fault, and no Ferro gem binds such a crate, so nothing
  shows what one would need.

Other ways for a dialog to cross lost:

- **As rfd's `FileDialog`.** Its parent would be a pointer, copied before the
  dialog runs, and no refusal could read its fields.
- **Not at all.** Another gem's method couldn't take a dialog that a Rubyist
  built.

And one for a future lost: **a wait that leaves the Ruby `Future` usable.** A
second gem would get an answer that rfd's `.await` gives once.

`test/through_another_gem.rb` runs the gem's tests again with each method that
reaches rfd replaced by a fixture's, which stands for another gem's, so a test
of a promise in the reference is a test of what that gem's users get.

## A gem that uses ferro-rfd

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-rfd and without it.
Such a gem uses every gem `needs.yml` lists, and does for each what its design
document lists. For rfd it:

- holds `ferro_rfd_dylib` at `ext/ferro_rfd_dylib` and `ferro_rfd_core` at
  `ext/ferro_rfd_core`, the paths they have here, since Cargo hashes a path
  into the names of their symbols, both copied from the ferro-rfd it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_rfd_dylib` and refers to it in its code;
- takes and makes rfd's values, shows its dialogs, and waits on its futures as
  "Values in another gem" says, and never calls a terminal method of rfd's
  itself;
- asks rfd for no feature the library lacks;
- has a feature for each of the library's, which turns that one on, since its
  `Cargo.lock` lists only the crates its features can reach;
- locks rfd and every crate below it at the versions this gem's `Cargo.lock`
  locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain;
- builds with the features the installed ferro-rfd was built with, and records
  them ("Backends and Cargo features");
- requires ferro-rfd at its exact version, and requires `ferro/rfd` before its
  extension; and
- checks its record against `Ferro::Rfd::FEATURES` before it requires its
  extension.

## Replay

A Ruby builder keeps the arguments its setters received, and its
terminal method hands them to one native function, which builds rfd's
builder through rfd's setters and makes the call. Wrapping rfd's
builder instead would mean a native method per setter, and would keep
the gem's builders out of Ruby's reach. Replaying keeps each setter's
logic rfd's: an empty `set_directory` path clears the directory
(`src/file_dialog.rs:64-76`) because rfd's setter does so at replay.

Each setter replaces an instance variable with a frozen value rather
than changing one in place, so `dup` gives a builder that shares
nothing, as rfd's `Clone` does. The async builders hold a sync one, as
rfd's do, and each async setter replaces it with a changed copy instead
of calling its setter, so Ruby raises `FrozenError` for a frozen async builder
rather than letting the change through to the builder inside. A setter's checks
run again at replay, so state set past the setter, such as with
`instance_variable_set`, cannot bring rfd an input the setter would raise for.

A terminal method marks its builder used up before it calls the native
layer, so a call that raises still uses the builder up, as Rust's move
happens whatever the call does.

## Enums

`MessageLevel` has only unit variants, so it is a class whose three
constants are its instances. `MessageButtons` and `MessageDialogResult`
also have tuple variants, which need a class each with
positional fields, and Ruby has single inheritance. So each is a module,
included by a private `Value` class whose instances are the unit
constants and by each tuple variant's class, and `is_a?` holds for every
variant, as every variant has the enum's type in Rust. The
`MessageDialogResult` module defines the `==` and `to_s` rfd gives the
whole enum once, for both kinds of variant.

## Panics and errors

rfd has no error type, so the gem's errors are translation.md's error
rule applied to rfd's panics. Every call into rfd and every poll of its
futures runs under `catch_unwind` (`lib.rs`).

### Inputs rfd is known to panic on

Each refusal of an input rfd panics on lives in the terminal method,
never in the setter: rfd's setters and its `Debug` take these inputs, so
refusing at the setter would make builders Rust code can make
unreachable from Ruby. Each applies only in the build whose backend
panics. `refuse_file` and `refuse_message` in `dialogs.rs` gather them,
and their helpers say which backend panics on what: NUL bytes for the
portal, GTK3, and GTK4, and, through `handles::refuse_parent`, a window
of another platform on Windows and macOS. The portal's async dialog
panics on a thread rfd starts, where the panic would only make the
future answer `nil`, and the gem refuses there too: no input from Ruby
may panic the crate on any thread.

Some panics depend on what happens after the call starts, so the gem
catches them instead: a
`FileHandle` read that fails (`src/file_handle/native.rs:57`), GTK4
without a display, and on Windows a chosen name that is not valid
UTF-16. On macOS a dialog started from a thread rfd cannot show it from
is refused where `platform.rs` can tell, without creating the
`NSApplication` that rfd's path creates before it panics, and caught
by its text where it cannot.

### Errors the gem raises where rfd does not

rfd returns none of these. Each follows translation.md's error rule or
a row of its table, as the list says, and the RDoc gives the Ruby
caller's side.

- `Future#value` on macOS's main thread, for a sheet that is still
  pending, raises `ThreadError`: the sheet finishes in a completion
  handler on that thread's run loop (`src/backend/macos/modal_future.rs:79-103`),
  which cannot run while the thread waits, so the wait could never end.
  This is the error rule's bullet for a wait that could never finish.
  The message is the gem's, `WAIT_ON_MAIN` in `platform.rs`, and
  `platform::refuse_wait` raises it before the wait starts.
- A window number that no window of the app has, or a window without a
  content view, raises `ArgumentError`. rfd never makes this lookup, since the
  gem's number stands in for a pointer rfd would follow, so it follows
  the translation row for a raw pointer the crate follows: the input is
  refused where the crate would read through it. The class is the error
  rule's for a wrong argument. The messages are the gem's, "no window of
  this app has window number 42" and "window number 42 has no content
  view"; ferro-raw_window_handle's lookup raises them.
- An `AppKitWindowHandle` looked up from a thread other than the main
  one, while no `NSApplication` runs to reach the main thread through,
  raises `ThreadError`, by the same bullet as the wait: nothing would
  drain the main queue. The message is ferro-raw_window_handle's.
- Zero for a field that raw-window-handle holds as a `NonZero` integer
  raises `RangeError`, from `set_parent` and from the handle's `debug`.
  Rust's types cannot hold the value, so there is no crate error to
  raise; the class is the one the translation table gives a standard
  library error, `TryFromIntError`, and the message is `TryFromIntError`'s
  text. ferro-raw_window_handle's library raises it.

The refused Wayland pair is under "Wayland", and the panics the gem
refuses or catches are above.

## The GVL

`gvl.rs` releases the GVL in two ways, and its module documentation
gives the mechanism and the rejected `rb_thread_call_without_gvl2`. The
calls that go through it are spread over the native layer: a sync
terminal method (`dialogs::show`), making an async future on macOS,
where making one can run a whole modal (`dialogs::make`), a `debug` that
looks an AppKit window up (`dialogs::describe`), and `Future#value`'s
wait (`future.rs`).

ferro-global_hotkey copies this module, and ferro-notify_rust copies the
future wait, so a fault fixed here is likely theirs too.

## Futures

rfd's async methods return `impl Future`, and `Ferro::Rfd::Future`
holds one unchanged; `value` waits for it.

Nothing asks a future without waiting. Rust's only way to ask is
`poll`, with a `Waker` an executor supplies to say when to ask again;
Ruby has no executor, so a poll with no waker would leave the caller to
spin. On Windows and with the portal the first poll also starts the
dialog (`src/backend/win_cid/file_dialog.rs:14-29`,
`src/backend/xdg_desktop_portal.rs:19-34`), which a method that only
asks must not do. Nor is there a `cancel`: rfd has none, and a Rust
caller stops waiting by dropping the future, and what a drop does
differs by backend. An interrupt ends a wait in Ruby and leaves the dialog open.

The native layer returns a finished future's outcome as a tagged Array,
`[:raise, exception]` included, rather than raising it, so an exception
that escapes the native call is always an interrupt's and the Ruby
`Future` never keeps it as the outcome.

### Waiters

The Ruby `Future` lets one thread wait at a time with a `Mutex`, but a
frozen `Future` has none, since no Ractor can share a `Mutex`. So the
native future lets any number of threads wait at once. Its lock guards
rfd's future only for one poll, and a thread may take it with the GVL
held, for the poll before its wait. That is sound because nothing done under the lock needs a Ruby thread:
no Ruby code runs, no Ruby object is made, and rfd's polls are brief.
Making a Ruby object under the lock could hang every Ractor: an
allocation can start a garbage collection, which waits until every
Ractor's running thread checks its interrupts (`rb_vm_barrier`,
`gc.c:180`, and `rb_ractor_sched_barrier_start`,
`thread_pthread.c:1448-1485`, at Ruby v4.0.9), and a thread blocked on
the lock with its Ractor's GVL held never does. So the tagged Array is
built after the lock is let go.

These were rejected:

- Waiting for the native lock with the GVL released: a Rust `Mutex`
  cannot be interrupted, so Ctrl-C, `Thread#raise`, and `Timeout` would
  not end a second thread's wait until the first's ended, which can be
  when the dialog closes.
- A native lock a waiter could leave on an interrupt, with a condition
  variable the unblocking function signals: a second implementation of
  Ruby's `Mutex`, which would order the waiters though every one
  gets the same outcome.
- futures-util's `Shared`, which needs a `Clone` output and a new
  dependency, and would still need this layer's wait and interrupt
  handling around it.
- `Thread.handle_interrupt` around the wait, to close the gap between
  rfd's future finishing and `value` returning: `:never` would keep the
  wait from being interrupted at all, and `:on_blocking` doesn't close
  the gap, since Ruby still runs an interrupt as the wait takes the GVL
  back. On Ruby 4.0, `:on_blocking` also defers an interrupt pending
  before the wait past the check before the GVL is released, so the wait
  would run until the dialog closed; Ruby 4.1.0 runs it there
  (ruby/ruby@ffff57f8ad). The native future stores the outcome in place
  of rfd's future instead.

## Ractors

A Ruby `MessageDialog` holds a `Native::NoClone`, and an
`AsyncMessageDialog` holds a `MessageDialog`, so Ruby refuses to copy
either to another Ractor or to make it shareable, as translation.md's
Ractor rows require of a type that is `Send` and not `Sync`, as rfd's
`MessageDialog` is. The same object makes
`Marshal` refuse a message builder, which costs nothing rfd offers,
since rfd has no serialization.

## Parent windows

### The protocol, and handles from any gem

`set_parent` takes any object that answers `window_handle` and
`display_handle`, standing in for rfd's trait bound, and reads each answer as
ferro-raw_window_handle does: its classes, its `WindowHandle` and the rest, or
a project's own class named for one of raw-window-handle's structs
([ferro-raw_window_handle's design](../../../raw_window_handle/docs/contributors/design.md),
"How a handle crosses"). A `HandleError` from either method is the crate's
`Err`, which rfd reads as no handle (`src/file_dialog.rs:105-106`).

`set_parent` keeps the answers as new handles of that gem's, as rfd's copies
the raw handles then, so a later change to a project's object doesn't reach the
dialog.

ferro-rfd takes each handle's raw form, not the library's `with_held`, which
refuses every handle that holds a pointer. rfd follows none of the pointers
such a handle holds but one pair ("Wayland"), so refusing them would refuse
what the crate takes. `ext/ferro_rfd_core/src/handles.rs` says why each kind
is safe.

### AppKit windows by number

The gem looks the window up when the dialog runs, not when `set_parent`
is called, which is when rfd copies a handle: no Ruby value can keep an
`NSView` alive until the call. Rust's pointer, copied at `set_parent`,
can dangle by then, so the lookup is the sounder of the two. The lookup is
ferro-raw_window_handle's
([its design](../../../raw_window_handle/docs/contributors/design.md),
"AppKit windows by number").

The lookup, rfd's call, and the release of the window run in one closure
on the main thread (`handles::with_parent`). For an async dialog this
also moves rfd's window lookup onto the main thread: rfd makes it on
the calling thread under `MainThreadMarker::new_unchecked`
(`src/backend/macos/utils.rs:34-36`, marked "TODO: Move this requirement
up").

### Wayland

In the default build, a file dialog hands a Wayland window's surface
and a Wayland display's `wl_display` to libwayland-client
(`src/backend/xdg_desktop_portal/window_identifier/mod.rs:33-38`), which
has no call that checks an address, and a wrong one is undefined
behavior there. Unlike an AppKit window, a Wayland surface has no name
outside its connection to look it up by, and the connection is the
pointer. The gem cannot export the surface itself and hand the portal
the result either: the type that carries one,
`WindowIdentifierType::Wayland(String)`, is in rfd's private `backend`
module (`src/lib.rs:132`), so doing it would bypass rfd. So that build's
file dialogs refuse the pair. Its message dialogs run `zenity`
and never read the parent, so they take it, and every other build takes it,
because refusing what the crate accepts is not fidelity.

## Backends and Cargo features

rfd's features sort as
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
has it. `cargo metadata` lists fourteen for rfd 0.18.0: `default`, the
six others in its `[features]` table (`Cargo.toml:38-56`), and seven
Cargo makes for optional dependencies (`Cargo.toml:91-134`).

| rfd 0.18.0 feature | Kind |
|---|---|
| `xdg-portal`, `wayland` (the defaults) | offered |
| `gtk3`, `gtk4` | offered, each in place of the defaults |
| `common-controls-v6` | offered |
| `file-handle-inner` | built in |
| `glib-sys`, `gobject-sys`, `gtk-sys`, `pollster`, `wayland-backend`, `wayland-client`, `wayland-protocols` | dropped |

Each dropped feature only compiles a dependency that another feature
turns on: rfd's source tests none of them with `cfg(feature = ...)`, and
its build script counts only `gtk3`, `gtk4`, and `xdg-portal`
(`build.rs:21-30`).

The library is built with the installer's choice, so a process's one rfd has
it. A gem that uses the library builds with the same choice, from the record
that `extconf.rb` keeps with ferro-std's `LibraryFeatures`, and raises
`LoadError` once ferro-rfd has been installed with another
([ferro-std's design](../../../std/docs/contributors/design.md), "The features
a library was built with"). A precompiled gem holds the default build, so
whoever installs ferro-rfd with another choice installs each gem that uses its
library from source.

Other ways to serve the builds lost:

- **One library with every backend.** rfd's build script refuses a build with
  more than one.
- **A library for each choice,** each under another file name. A gem built for
  one, beside a ferro-rfd of another, would put two copies of rfd in a process,
  and each would refuse the other's futures.
- **No choice,** the rule for a crate that gems share. Whoever installs a GTK
  build, or Windows' task dialogs, would lose them.

### The GTK backends

GTK3 without a display waits forever: its thread ends at
`gtk_init_check` (`src/backend/gtk3/utils.rs:30-34`), and nothing runs
the callback rfd waits for. A Rust program waits the same way, so the
gem does not refuse it, and the RDoc says so. GTK4 without a display panics, which
the gem catches.

### common-controls-v6

With the feature, windows-sys imports `TaskDialogIndirect` when rfd's library
loads (windows-sys 0.61.2
`src/Windows/Win32/UI/Controls/mod.rs:282`, through `raw-dylib`), and
only version 6 of ComCtl32 exports it. `ruby.exe`'s manifest selects no
Common Controls, so unless the library carries a manifest, it fails to
load: `require` raises `LoadError`, "127: The specified procedure could
not be found", on RubyInstaller's build of Ruby's master of 2026-11-10. rfd asks the application to
carry that manifest (`src/lib.rs:88-98`); the gem, a DLL in a process it
does not own, carries it as its resource 2, which Windows applies to
the DLL alone (`build.rs`). Doing so is translation.md's row for
something the crate needs from the host application.

These were rejected:

- An activation context made in the gem's Rust before the import
  resolves: Windows resolves a load-time import before `Init_ferro_rfd`
  runs, so no code in the gem's DLLs runs first.
- Delay-loading `TaskDialogIndirect`: windows-sys makes the import with
  `raw-dylib`, which the gem does not control; GNU ld, which
  RubyInstaller's toolchain links with, has no `/DELAYLOAD`; and the
  delayed call would still need a context activated around each dialog,
  `unsafe` FFI on every call.
- Fiddle, or a second native module, activating a context around
  `require`: it works, but it is code in Ruby or a second DLL, with
  `CreateActCtxW` and a temporary manifest file, where a resource is data
  Windows reads.
- Calling `windres` by hand instead of embed-resource: shorter for
  MinGW alone, but code the repository carries in place of the library
  rfd's example uses, which also finds `rc.exe` or `llvm-rc` for
  MSVC.

## Running out of memory

[ferro-arboard's design document](../../../arboard/docs/contributors/design.md),
"Running out of memory", has the designs that lost and why: patching the
vendored magnus, copying into Rust and catching the failure, and formatting
`debug` text with `format!`. This gem takes the same mechanism, so this
section holds only what differs in ferro-rfd.

`memory.rs` begins with arboard's functions, less the ones this gem doesn't
call, and ends with six of its own: `check_text`, `list`, `symbol`,
`display_str`, `path_str`, and `path_array`. A Rust test pins the length
check, as arboard's does.

- **The settings are copied once, at the terminal call.** A setter keeps a
  frozen copy of the text in Ruby, and the native function
  converts each text to a Rust `String` with `owned_text`, which reserves
  with `try_reserve_exact`. `file_dialog_of`, `message_dialog_of`, and the
  async pair take the settings by value and move each text into rfd's
  `impl Into<String>` setters, so the replay leaves each text with the one copy. A dialog
  that is shown again, as a frozen one is, converts its settings again.
- **`check_string` and `check_path` copy nothing.** A setter has to refuse
  text that is not UTF-8 before the dialog is used up, and a copy made only
  to be dropped would cost as much as the one the terminal call makes, so
  `check_text` validates in place. `owned_text` does the same checks
  before it copies.
- **`FileHandle#write` makes one copy.** The caller's String goes to the
  native function as it is, and `owned_bytes` copies it into the buffer the
  future owns before the call returns, so a change to the String afterward
  reaches nothing. The Ruby side checks the class only. A copy of the String
  in Ruby first would hold the bytes twice more before rfd saw them.
- **`debug` text comes from the dialog.** `describe` runs its job, which
  may wait for the main thread with the GVL released, and answers the rfd
  builder, which is `Send`. `debug_text` then formats it with `debug_str`
  where the GVL is held, since Ruby objects can't be made from the job.
  `Display` text, the one `MessageDialogResult#to_s` answers, takes the
  same route through `display_str`. The `Debug` text of a window or display
  handle, and a `FileHandle`'s file name, are a few dozen bytes whatever
  the caller gives, so Rust formats or reads them and only the Ruby String
  is made under `protect`.
- **Counts are covered too.** `list` reserves the Rust `Vec` that a Ruby
  Array of filters or extensions becomes, with the same retry as `reserved`.
  The Arrays the gem answers, such as the paths of `pick_files`, are made
  with `path_array`, and the tag Arrays of a Future's outcome with `array`.
- **A Future's outcome is rebuilt at each call.** `native_value` builds the
  Array again every time, as "Futures" says, so a `NoMemoryError` there
  loses nothing: the outcome stays in the native future, and the Ruby
  `Future` marks itself used up only after `native_value` returns.
- **Paths are Strings of the filesystem's encoding on Unix.** `path_str`
  needs its own length check, since no arboard function makes a String in
  an encoding.

rfd's allocations stay rfd's: the file `FileHandle#read` holds, the
Vecs and Strings rfd's setters make from what they are given, and what its
backends allocate.

`test/test_out_of_memory.rb` runs the copies that fail without a dialog in
a child that `MemoryLimit` (`tasks/memory_limit.rb`) holds to what it uses
plus half the copy, or, for `debug`, plus one and a half. No test reaches
the copies of what rfd returns: `FileHandle#read`'s String, the paths a
dialog answers, `file_name`, and the handles' `debug` text. Ruby raises
`NoMemoryError` from each of them with or without `protect`, so a child that
survives the failure doesn't tell the two apart, and a limit that lets rfd
finish and fails the copy would depend on how much rfd allocates on each
system.

## Dependencies

- rfd `=0.18.0`, the crate the gem binds.
- raw-window-handle 0.6.2, the version rfd takes, to hand rfd a parent, and
  ferro-raw_window_handle's core crate, for the numbers a handle holds.
- objc2 0.6.5 and dispatch2 0.3.1, on macOS only, both rfd's already, which
  ferro-raw_window_handle's lookup uses.
- magnus 0.10.0 with `bytes`, to take a String's bytes whatever its
  encoding, and `rb-sys`, for `protect`, which brings in no other crate.
- rb-sys 0.9.130, for the calls magnus does not wrap, such as
  `rb_ext_ractor_safe`, and for `rb_thread_call_without_gvl`, which magnus
  wraps only under its `gvl` feature.
- embed-resource 3.0.12, an optional build dependency only
  `common-controls-v6` turns on ("common-controls-v6").

## What no test reaches

No test makes a choice in a real dialog; only the stand-in `zenity` on
Linux returns a chosen path. These paths have no automated test at all,
so check a change to them by hand:

- macOS message dialogs, which rfd shows with
  `CFUserNotificationDisplayAlert` in another process, where no test can
  close or answer them;
- a macOS sheet's answer: a desktop test can begin one, but nothing
  presses its buttons;
- a Win32 parent placing any dialog;
- the XDG portal itself, which CI has no backend for, and an X11 parent
  placing the portal's dialog.

## What the gem does not bind

The gem binds every public item of rfd 0.18.0 that compiles for a
system Ruby runs on, and defers nothing. rfd has no `#[doc(hidden)]` or
`#[deprecated]` item, and its public surface is what `src/lib.rs:133-148`
re-exports. These are outside it:

| rfd 0.18.0 | Citation | Why |
|---|---|---|
| the backend traits | `src/backend.rs:28-96` | `pub` in the private `backend` module |
| `DialogFutureType` | `src/backend.rs:63-67` | `pub` in the private `backend` module; `Future` binds the `impl Future` that is its public face |
| `ZenityError`, which implements std's `Error` | `src/backend/linux/zenity.rs:8-14` | `pub` in the private `backend` module |
| `Filter` | `src/file_dialog.rs:8-13` | `pub(crate)` |
| `oneshot`'s `Sender`, `Sender::send`, `Receiver`, `channel`, and `Canceled`, which implements std's `Error` | `src/oneshot.rs:10-111`, `src/lib.rs:138` | `pub` in the private `oneshot` module |
| WebAssembly: `FileHandle` over a JavaScript `File`, and the async-only dialogs | `src/file_handle/web.rs`, `src/backend/wasm.rs` | Ruby does not run there |

No type rfd exports implements std's `Error`, so the translation row for
that trait binds nothing here.
