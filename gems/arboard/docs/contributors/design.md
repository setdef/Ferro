<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-arboard

This document holds the choices in ferro-arboard that its code, tests,
and comments cannot explain alone: the ones that span files, and the
ones whose alternative a reader would propose. Citations are to arboard
3.7.0, the version `Cargo.lock` pins.

## Ruby above, Rust below

`Get`, `Set`, and `Clear` are Ruby objects that collect their settings.
A terminal call reaches a private native method, which calls the library, and
the library makes arboard's builder and finishes it inside that call.

On Windows that is forced. arboard opens the system clipboard when it
makes its platform `Get`, `Set`, or `Clear` (`src/platform/windows.rs:571-582`,
`:665-672`, `:888-890`) and holds it until the builder is consumed, which
Rust's borrow checker ends within the caller's scope. A Ruby builder that
is never finished lives until the garbage collector frees it, and an open
clipboard blocks every other program's copy and paste for that long. A
native builder object would hold the clipboard open the same way. With
the split, every public method also has a Ruby definition that RDoc and
Steep read.

Nothing observable moves. arboard keeps the result of opening in its
builder and returns it from the terminal call (`windows.rs:567-573`,
`:582`, `:588`, `:667`, `:675`), so
`ClipboardOccupied` comes from the terminal call either way. On Linux and
macOS, making a builder opens nothing.

The builders do not take a block. A block form exists where Rust ties
something to the end of a scope (the translation table's consumed-value
row), and here nothing is open before the terminal call.

## The crates

`ext/ferro_arboard_dylib`, the library, is a Rust `dylib` that depends on
arboard from crates.io, re-exports it, and holds what another gem's Rust needs
to use arboard as this gem does: the Ruby object that holds a clipboard, the
clipboard's calls, and the conversions between arboard's values and Ruby's.
`ext/ferro_arboard` is the extension Ruby loads, a `cdylib`, for the reasons
ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_arboard_core` holds the Rust that calls nothing in
Ruby: catching a panic, the class a failure raises, the settings of each call,
the image shapes and deadlines the gem refuses, a clipboard's lock, the loop
around the call that releases the GVL, and the threads a slow drop and a write
that waits run on. The library links the core, and rustc has the extension take
it from there. This document names a file without its crate.

The extension turns what a Ruby builder kept into settings, calls the library,
and answers plain Ruby data, so a call through ferro-arboard and one through
another gem run the same code. A process holds one copy of the library, and with
it one of each thing that arboard's calls share:

- the gate the system's calls take turns at ("The system's lock"), without
  which one gem's call would crash beside another's;
- the count of the clipboards dropping on threads of their own, and the exit's
  wait for them (`exit.rs`);
- the type record of the wrapped clipboard, by which each gem takes the
  clipboards another makes
  ([ADR 010](../../../../docs/contributors/adr/010.md)); and
- on Linux, arboard's X11 connection and the thread that serves it, which
  arboard keeps once for a program.

An extension or library that links magnus's shared library can't build a Rust
test binary, since that library leaves Ruby's C API for the process to supply
(#554), so the Rust tests are all in the core, which doesn't link magnus. Test
hooks, the other way to keep them, would put a native function and a Ruby test
behind each.

The library runs on the shared libraries of `std`, rb-sys, and magnus, with
bytes below magnus, and takes every other crate of arboard's program that has a
gem from that gem's library, so it builds as each of those gems' design
documents lists for a gem that uses it. Through `objc2-app-kit`'s library, macOS
also gets libc, block2, dispatch2, and objc2-uniform-type-identifiers, which
arboard doesn't ask for. rustc links a library crate only where code refers to
it, so the library's `lib.rs` refers to each. memchr and thiserror are in
arboard's program only with `wayland-data-control`, so the library depends on
theirs only then, though the gem requires both gems in every build, since a
gemspec's dependencies are fixed when it is built.

`image` comes from ferro-image's library, with the crates below it that
have gems, crossbeam-utils, either, and smallvec among them, from theirs.
arboard asks `image` for `png`, `bmp`, or `tiff`, by system, and arboard's
library builds it with every feature ferro-image's library has, which
hold those, so arboard's image code is the same
([ferro-image's design](../../../image/docs/contributors/design.md),
"image's features"). Cargo adds `image`'s other codecs to `Cargo.lock` at
the versions ferro-image's lock has, and `test/test_lockfile.rb` fails
where one of them builds another way. nom, which the Wayland build reaches
through tree_magic_mini, has no gem (#602).

## Where the library is found

As ferro-rfd's is
([its design](../../../rfd/docs/contributors/design.md), "Where the library is
found"): by a soname that is its file name and a run-time search path of
`$ORIGIN` on Linux, where it links with the toolchain's LLD so that it records
each library it imports from; by an install name of
`@rpath/libferro_arboard_dylib.dylib` and an rpath of `@loader_path` on macOS;
and on Windows through ferro-std's `DllFolders`, which `lib/ferro/arboard.rb`
gives the extension's folder before it requires the extension.

## Values in another gem

`RubyValue` (`values.rs`) gives arboard's `ImageData`, `LinuxClipboardKind`, and
`Error` a `from_ruby` and an `into_ruby`, which carry every field across, as
ferro-global_hotkey's does
([its design](../../../global_hotkey/docs/contributors/design.md), "Plain Ruby
objects", has the ways that lost). An error crosses as its variant and, for
`Unknown`, its description, so a message a Ruby caller gave the exception stays
in Ruby. `Ferro::Arboard::Error` itself, which the gem raises for a panic, is no
variant of arboard's, and is refused.

Another gem uses the clipboard with `Clipboard`'s functions (`clipboard.rs`),
which take the settings of a call and not arboard's builder. The library then
makes the builder after the clipboard's turn has come and with the GVL released,
so it refuses the images arboard would panic on, serves a write that waits on a
thread of its own, and raises an error or a panic, and the other gem's author
writes none of it (#470). A closure over arboard's builder, which a gem would
hand the library to run, lost: only arboard can read what a builder was told, so
the library couldn't tell a write that waits, whose Ruby call would then hold up
an interrupt and the process's exit.

**A `Get`, a `Set`, or a `Clear` crosses as its clipboard and its settings**
(`Builder`). Taking one uses it up, under the name the caller gives, since
arboard's builders have no `Clone` and its terminal methods take `self`, so
there is no `from_ruby` that leaves the Ruby object usable, as there is for one
of rfd's dialogs. `Builder::check` is apart from `Builder::take` so that a
function which also takes what to write can refuse a used `Set` first, and an
argument it can't convert before it uses the `Set` up, as `Set#text` does. Not
letting builders cross lost: a method of another gem's that takes arboard's
`Set` in Rust couldn't take a Rubyist's.

A deadline is an `Instant` in Rust and a reading of the monotonic clock in Ruby,
which share no number, so each crossing converts the time left, and moves the
deadline by the time between two readings of the clock.

`test/through_another_gem.rb` runs the gem's tests again with each method that
reaches arboard replaced by a fixture's, which stands for another gem's, so a
test of a promise in the reference is a test of what that gem's users get.
`test/desktop/test_desktop_sharing.rb` has what needs both gems in one process,
such as their threads at the system's gate.

## A gem that uses ferro-arboard

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-arboard and without it.
Such a gem uses every gem `needs.yml` lists, and does for each what its design
document lists. For arboard it:

- holds `ferro_arboard_dylib` at `ext/ferro_arboard_dylib` and
  `ferro_arboard_core` at `ext/ferro_arboard_core`, the paths they have here,
  since Cargo hashes a path into the names of their symbols, both copied from
  the ferro-arboard it requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_arboard_dylib` and refers to it in its code;
- opens a clipboard with `Clipboard::new`, takes one from Ruby as a
  `&Clipboard`, uses it as "Values in another gem" says, and never makes an
  `arboard::Clipboard` itself, which would miss the system's gate, and on Linux
  the exit's wait for its contents;
- raises an error of arboard's with `error::raised`;
- marks its extension Ractor-safe, where the rest of it is, so that a Ractor
  other than the main one can call it;
- asks arboard for no feature the library lacks;
- has a feature for `wayland-data-control`, which turns the library's on, since
  its `Cargo.lock` lists only the crates its features can reach;
- locks arboard and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile and ferro-std's toolchain, whose
  `rustflags` it gives every crate;
- builds with the features the installed ferro-arboard was built with, and
  records them ("Dependencies and Cargo features");
- requires ferro-arboard at its exact version, and requires `ferro/arboard`
  before its extension; and
- checks its record against `Ferro::Arboard::FEATURES` before it requires its
  extension.

## ImageData

An image holds its bytes frozen, and `dup`, `clone`, and `with` share
them. arboard's `Clone` gives each copy bytes of its own
(`src/common.rs:126`), so no Rust copy can change its original. Copying
the String in `dup`, `clone`, and `with` would also keep copies apart,
but each image's bytes would stay open to change through the String
`bytes` returns, where every other member of a `Data` value is fixed.
With the bytes frozen, copies stay apart, and the image is shareable
between Ractors.

## LinuxClipboardKind

The selections are a class with three frozen constants, not Symbols, so
`LinuxClipboardKind::Primary` reads as it does in Rust. `:primary` would
follow a Ruby idiom, and ADR 006's order puts the crate's name ahead of
Ruby's idioms.

## Text and paths

`Set#html` takes the alternative text as a required second argument,
`nil` for none, because arboard's `alt_text` is a required `Option`
parameter (`src/lib.rs:110-116`). A default of `nil` would follow a Ruby
idiom, and would put Ruby's idioms ahead of the crate.

On Windows, `Get#file_list` converts each path with `to_string_lossy`, so
an unpaired surrogate becomes U+FFFD. That is the String Ruby's `Dir`
gives for such a name (Ruby v4.0.9 `win32/win32.c:2113-2125`,
`:2193-2235`). Raising instead would make a whole list unreadable for
one name, and a binary String of the raw UTF-16 units would be a path no
Ruby method opens.

## The system's lock

arboard asserts that its `Clipboard` is `Send` and `Sync`
(`src/lib.rs:510-516`), yet on macOS and Windows two threads that each
call arboard through a `Clipboard` of their own crash the process. This
program, with no Ruby in it, shows that. `repro 2` runs two threads, each
with a `Clipboard`, that call `set_text` and `get_text` 200 times, and
`repro 8 mutex` runs eight with one `Mutex` around each pair of calls:

```rust
use std::sync::Mutex;
use std::thread;

static GATE: Mutex<()> = Mutex::new(());

fn main() {
    let mut args = std::env::args().skip(1);
    let threads: usize = args.next().expect("threads").parse().expect("number");
    let gated = args.next().as_deref() == Some("mutex");
    let handles: Vec<_> = (0..threads)
        .map(|n| {
            thread::spawn(move || {
                let mut clipboard = arboard::Clipboard::new().expect("new");
                let mut errors = 0;
                for i in 0..200 {
                    let _turn = if gated { Some(GATE.lock().unwrap()) } else { None };
                    if clipboard.set_text(format!("t{n}-{i}")).is_err() {
                        errors += 1;
                    }
                    if clipboard.get_text().is_err() {
                        errors += 1;
                    }
                }
                errors
            })
        })
        .collect();
    let errors: i32 = handles.into_iter().map(|h| h.join().expect("thread")).sum();
    println!("finished, {errors} arboard errors");
}
```

Without the mutex, every run with 2, 4, or 8 threads died on both
systems: on macOS with a segmentation fault or an abort after
`NSPasteboard` errors, and on Windows with a corrupted heap
(`0xC0000374`). With it, eight threads finished on both. So the fault is
arboard's or the platform's, not the gem's GVL release or its lock, and
the gem cannot fix it. A lock for each `Clipboard` would not help, since
the crashes come from calls on separate ones, so on macOS and Windows
every `Clipboard`'s lock takes its turns from one gate in the process
(`SYSTEM_GATE` in `clipboard.rs`), whichever gem made the clipboard. Issue #238
records the fix.

## A write that waits

A write with `wait`, `wait_until`, or `wait_once` runs on a thread the
gem starts (`wait_thread.rs`). At exit, the library waits only for the
clipboard drops already running on a background thread
(`background_drop.rs`). A clipboard whose write
still waits has not dropped, since the write's thread holds it, so the
exit does not wait for it, and its contents go with the process, as a
Rust program's do. A write whose wait ends while the process exits may
begin a drop, which the exit then waits for, up to arboard's 100 ms.

Other calls stay on the calling thread. None of them waits for the
person to copy something else, and a thread for every call would cost a
thread start per call.

## The count of releases

The core counts each call that releases the GVL, in every build, and only the
gem's tests read the count, through a hook that the repository's build of the
extension has (`native_gvl_releases`). It costs each call one atomic addition.
Two other ways for a test to see that a call releases the GVL lost:

- **A `test-hooks` feature of the library's.** Cargo hashes a crate's features
  into the names of its symbols, so an extension built as another gem's is
  wouldn't load beside the repository's build.
- **A hook that holds a clipboard's turn,** while the test looks for another
  Ruby thread that runs. It shows that a call waits for its turn with the GVL
  released, and not that arboard's call runs so. The test of a slow owner shows
  that for a read alone, and nothing would for a write or a clear.

## A clipboard's lifetime

The gem does nothing about `fork`, and its RDoc tells a caller not to use
a clipboard in a forked child. On Linux, arboard keeps one X11
connection and the thread that serves it per process, and the child has
the connection without the thread. On macOS, arboard alone, with no Ruby,
hangs or crashes in a forked child: with another thread calling
`get_text` in the parent, a few children hung in
`Clipboard::new().get_text()`, and with none, every child crashed.
CoreFoundation prints "The process has forked and you cannot use this
CoreFoundation functionality safely. You MUST exec()", and Apple's
`fork(2)` says the same under CAVEATS.

So the gem's lock is not what hangs a forked child, and freeing the
system's turn in the child, or making the lock aware of the fork, would
make one step of something macOS does not support less likely to hang,
while arboard, AppKit, and CoreFoundation stay unsafe there.

## Running out of memory

Every copy between a Ruby String and Rust goes through `memory.rs`,
whose comments say how each one raises `NoMemoryError`. Three other
designs lost:

- **Patching the vendored magnus** so that `str_new` and
  `str_from_slice` run under `rb_protect` would fix every String magnus
  makes, in every gem that carries the patch, for a cost per String that
  nobody has measured. The library wraps its own calls instead
  (setdef/Ferro#488 tracks magnus).
- **Copying into Rust and catching the failure** cannot work: Rust's
  allocator aborts, and `catch_unwind` catches only a panic that unwinds.
  So a copy whose result is a Ruby String never passes through a Rust
  buffer, and a buffer Rust must own, which arboard takes, is reserved
  with `try_reserve_exact`.
- **Formatting `ImageData#debug` with `format!`** and copying the text
  into Ruby would hold the text twice, about eight bytes for each pixel
  byte, the first copy in a Rust buffer that aborts. The appender gathers
  arboard's `Debug` output in a buffer on the stack and hands Ruby 8 KiB
  at a time, since `Debug` calls `write_str` about twice for each pixel
  byte, and a call into Ruby under `rb_protect` for each would be about 16
  million of them for 1920 by 1080 pixels.

arboard's own allocations, such as the PNG it encodes for `Set#image`,
still abort when memory runs out: they are the crate's, and a Rust caller
meets them the same way.

`test/test_out_of_memory.rb` and `test/desktop/test_out_of_memory.rb`
run each copy in a child that `MemoryLimit` (`tasks/memory_limit.rb`)
holds to what it uses plus half the copy. The copies a read makes of what
arboard returns have no such test, since arboard allocates the text or
pixels first, and a limit that lets arboard finish and fails the copy
would depend on how much arboard allocates on each system.

## Dependencies and Cargo features

arboard 3.7.0 declares six features (`Cargo.toml:32-45`), sorted by
the rules in [`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md):

| Feature | Kind | Why |
|---|---|---|
| `image-data`, arboard's default | built in | it adds `ImageData` and the image methods, which Ruby reaches |
| `core-graphics`, `image`, `windows-sys` | built in | `image-data` implies each |
| `wayland-data-control` | offered | it changes which clipboard a Ruby caller reaches on a Wayland session |
| `wl-clipboard-rs` | dropped | it only turns on the optional dependency of that name, which no arboard code is gated on (`src/platform/linux/mod.rs:8`, `:22`, `:127-133`); `wayland-data-control` implies it |

The library is built with the installer's choice, so a process's one arboard
has it. A gem that uses the library builds with the same choice, from the record
that `extconf.rb` keeps with ferro-std's `LibraryFeatures`, and raises
`LoadError` once ferro-arboard has been installed with the other
([ferro-std's design](../../../std/docs/contributors/design.md), "The features a
library was built with"). A precompiled gem holds the default build, so whoever
installs ferro-arboard with `wayland-data-control` installs each gem that uses
its library from source. Two other ways to serve both builds lost:

- **A library for each choice,** each under another file name. A gem built for
  one, beside a ferro-arboard of the other, would put two copies of arboard in a
  process, and each would refuse the other's clipboards.
- **`wayland-data-control` in every build.** arboard leaves it off, and on a
  Wayland session it changes which clipboard a Ruby caller reaches, so the
  default build would no longer be the crate's.

## What the gem does not bind

Every public item of arboard 3.7.0 is bound or translated, and none is
deferred. These items have no Ruby counterpart:

- **`private::Sealed`** (`src/common.rs:174-181`), the sealed trait the
  extension traits require, is crate-internal.
- **`impl TryInto<wl_clipboard_rs::{copy, paste}::ClipboardType> for
  LinuxClipboardKind`** (`src/platform/linux/wayland.rs:30-54`), compiled
  only with `wayland-data-control`, converts into a type of
  wl-clipboard-rs, which arboard does not re-export. No Ferro gem binds
  wl-clipboard-rs, so by the translation table's other-crate row it is
  impossible to bind. `LinuxClipboardKind`'s RDoc says what a Rust caller
  has there.
- **`#[must_use]`** on `Get`, `Set`, and `Clear` (`src/lib.rs:182`,
  `:221`, `:267`): Ruby has no lint for an unused value.
- **macOS's `UnwindSafe` and `RefUnwindSafe` for `Clipboard`**
  (`src/platform/osx.rs:107-108`): unwind safety has no Ruby meaning.
- **The platform modules' other `pub` items** (`platform::Clipboard`,
  `Get`, `Set`, `Clear`, `WaitConfig`): arboard re-exports from its
  private `platform` module only what `src/lib.rs:18-34` lists.
