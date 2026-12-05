<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-rfd

ferro-rfd binds rfd, Rusty File Dialogs: the system's dialogs for
opening and saving files, picking folders, and showing a message with a
few buttons, each with an async twin that answers later. This document
explains the gem to the people who change it: how its Ruby and Rust
halves divide the work, why each translation from Rust is the one it is,
how it keeps a dialog from stalling Ruby or crashing the process, where
the traps are, and what the gem leaves unbound. The rules every gem
follows are in [`translation.md`](../../../../docs/contributors/design/translation.md) and
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md); this document records how
ferro-rfd applies them and the cases they leave to the gem.

## Sources

The gem binds rfd 0.18.0, the latest release. Read the source Cargo
unpacks: run `cargo metadata --format-version 1` in `gems/rfd` and open
the directory of rfd's `manifest_path`. The same command finds the other
crates whose behavior the gem rests on, at the versions
`gems/rfd/Cargo.lock` pins:

- raw-window-handle 0.6.2, whose types `set_parent` reads;
- objc2 0.6.5 and dispatch2 0.3.1, rfd's macOS dependencies, which the
  gem also uses to check threads and look windows up;
- wayland-backend 0.3.17, which rfd's portal reads a Wayland parent
  through;
- windows-sys 0.61.2, which imports the task dialog;
- gtk4 0.11.5 and glib 0.22.11, behind rfd's `gtk4`;
- embed-resource 3.0.12, behind the gem's `common-controls-v6`;
- magnus 0.9.4 and rb-sys 0.9.130, the versions every Ferro gem locks.

Citations are `file:line` in rfd 0.18.0 unless they name another crate.
rfd is MIT, "Copyright (c) 2022 Bartłomiej Maryńczak" (its `LICENSE`),
so the gem's code is too, and prose or code taken from rfd, its panic
messages included, sits between SPDX snippet comments with that line.

## Ruby above, Rust below

Ruby holds the public API: every class, constant, RDoc, and RBS
signature. The extension defines a private module, `Ferro::Rfd::Native`,
holding a function per terminal call, per `debug` text, and per check,
and one wrapped type, `Native::Future`. It also defines `PLATFORM`, a
private constant naming the platform it was built for, as
`translation.md`'s platform row has it, and `apple.rb` defines the
macOS-only methods only where `PLATFORM` is `:macos`.

Values cross the boundary as plain Ruby data. A handle, a set of
buttons, or a result crosses as a tagged Array, such as `[:Win32, hwnd,
hinstance]` or `[:Custom, label]`, which the native layer matches back
to rfd's or raw-window-handle's type, and a finished future comes back
the same way. Nothing Ruby holds wraps a Rust value except a `Future`,
so the builders, enums, handles, and `FileHandle` are ordinary frozen
Ruby objects, and RDoc, RBS, and Steep read all of them.

## Builders

### Replay

rfd's four builders, `FileDialog`, `AsyncFileDialog`, `MessageDialog`,
and `AsyncMessageDialog`, are Ruby objects that keep the arguments their
setters received. A terminal method hands them to the native layer,
which builds rfd's builder through rfd's setters and runs the call. The
native side stays one function per terminal call, and each setter's
logic stays rfd's, because rfd's setter runs at replay: an empty
`set_directory` path clears the directory (`src/file_dialog.rs:64-76`),
and a second `set_title` replaces the first.

Each setter replaces an instance variable with a frozen value and never
changes one in place, so `dup` and `clone` give builders that share
nothing, as rfd's `Clone` does, and Ruby refuses a frozen builder's
setters with `FrozenError`. The async builders hold a sync one, as rfd's
do (`src/file_dialog.rs:203-212`, `src/message_dialog.rs:87-93`), and
each async setter replaces it with a changed copy rather than calling
the inner builder's setter. An async setter that changed the inner
builder would let a frozen async builder accept it.

A check in a setter runs again when the builder is replayed, so code
that reaches past the setter, such as `instance_variable_set`, cannot
bring rfd an input the setter would have refused.

### A builder works once

rfd's terminal methods take `self` (`src/file_dialog.rs:144-201`,
`:315-382`; `src/message_dialog.rs:81-84`, `:147-150`), so a Ruby
builder is used up by its terminal method, as `translation.md`'s row for
a method that consumes `self` has it: any later call on it, a setter, a
terminal method, or `debug`, raises `IOError` naming the method that
used it up, as a closed IO does. A private module, `Builder`, holds the
mark and the check. The mark is set as the call starts, so a call that
raises still uses the builder up, as Rust's move would. `dup` gives an
unused copy, as rfd's `Clone` does. There is no block form, since rfd
ties nothing to the end of a builder's scope.

A frozen builder is not used up, as the consumed-value row's last
sentence has it: a frozen object cannot record the mark without
changing, and rfd's builders are `Clone`, so Rust's move of a builder
nothing can change cannot be told from a call on a clone. Its terminal
methods run rfd's call at each call, and its setters raise
`FrozenError`. So a file dialog that `Ractor.make_shareable` froze, which
Ractors share, can be shown, where raising would leave it nothing to do
but `debug` and `dup`. A builder used up before it was frozen stays used
up.

## Debug and inspect

Every bound type that implements `Debug` has a `debug` method that
answers rfd's or raw-window-handle's text, formatted by Rust, and
`inspect` stays Ruby's, as `translation.md`'s `Debug` row has it. A
builder's `debug` replays the builder and formats the result, so its
text is rfd's account of the options it received. The tests read options
back through that text, which is why a setter that never reaches rfd
fails them: no test needs a dialog to see what rfd got.

| Type | rfd 0.18.0 or raw-window-handle 0.6.2 | Ruby |
|---|---|---|
| the four builders | derived (`src/file_dialog.rs:19`, `:209`; `src/message_dialog.rs:14`, `:92`) | `#debug` |
| `MessageLevel`, `MessageButtons`, `MessageDialogResult` | derived (`src/message_dialog.rs:153`, `:161`, `:179`) | `#debug` on each variant |
| `FileHandle` | implemented (`src/file_handle/native.rs:99-103`) | `#debug`, the path's text |
| the window and display handle structs | derived, on the line before each struct (raw-window-handle `src/windows.rs:11`, `:51`; `src/unix.rs:7`, `:47`, `:81`, `:121`, `:155`, `:183`; `src/appkit.rs:8`, `:87`; and so on through `src/lib.rs:121-209`, `:274-343`) | `#debug`, the struct's text, not the `RawWindowHandle` variant around it |
| `Future`, `Error`, the parent protocol | none in rfd | no `debug` |

`AppKitWindowHandle#debug` exists only on macOS. It looks the window up
as a dialog's parent is looked up ("AppKit windows by number"), with the
same errors, so its text shows the `ns_view` rfd would receive. Off
macOS a window number leads to no view, so the method is not defined.
`inspect` never looks a window up.

## Enums

rfd's unit variants are frozen constants named for the variant:
`MessageLevel::Warning`, `MessageButtons::YesNo`,
`MessageDialogResult::Cancel`. `MessageLevel` is a class whose three
constants are its instances. rfd derives `Copy` for it
(`src/message_dialog.rs:153`), so `dup` and `clone` answer the constant
itself, as the `Copy` row of the translation table has it, and
`clone(freeze: false)` raises `ArgumentError`. It is fieldless, so
`to_i` answers the integer Rust's `as` gives it, as the fieldless-enum
row has it; the native layer makes the cast, so the number follows
rfd's order, and a Rust test pins that order, which the RDoc lists.
`MessageButtons` and
`MessageDialogResult` have tuple variants as well, so each is a module,
which a private class for the unit constants and each tuple variant's
class include, and `is_a?(MessageButtons)` holds for every variant, as
every variant has the enum's type in Rust. A value of any other type
raises `TypeError` where rfd takes the enum, as Rust's type checker
refuses one. rfd's `Default` is `.default` on each, and
`MessageDialogResult#to_s` is rfd's `Display`
(`src/message_dialog.rs:189-203`), formatted by Rust as `debug` is, so
a later rfd that rewords it changes `to_s` with it.

The tuple variants, `MessageButtons::OkCustom`, `OkCancelCustom`, and
`YesNoCancelCustom`, and `MessageDialogResult::Custom`
(`src/message_dialog.rs:168-176`, `:186`), hold their labels by
position, as `translation.md`'s tuple-variant row has it: `new` takes
them by position and refuses anything but a String with `TypeError`, and
`deconstruct` and `to_a` give them back, so `in
MessageDialogResult::Custom[label]` reads as Rust's pattern does. They
have no readers, no keywords, and no `with`, because rfd's variants have
no field names. A private module, `TupleVariant`, holds and freezes
the fields and gives each variant its copies and Marshal hooks. Each of
the four classes defines `deconstruct` and `to_a` itself, a copy of two
three-line methods, since they are the one way to read a variant's fields
and so need reference entries, and RDoc documents no private module: RBS
parity refuses a signature on a class for a method only an included
module defines. The four share no public module to hold them, since
`MessageButtons` and `MessageDialogResult` also include their unit
variants, which hold no fields. Each value is frozen, and so are its
`dup`, `clone`, and `Marshal` copy. `set_buttons` takes a subclass of a custom set as the
variant it inherits.

`MessageDialogResult` derives `PartialEq` and `Eq` and no `Hash`
(`src/message_dialog.rs:179`), so its `==` compares by variant and
label, and a copy equals its original, while its `eql?` and `hash` stay
Ruby's identity: Ruby requires objects that are `eql?` to hash alike,
and Rust has no hash for them to agree with. `MessageButtons` derives no
`PartialEq`, `Eq`, or `Hash` (`:161`), so Rust code cannot compare two
sets, and its tuple variants keep Ruby's identity for `==`, `eql?`, and
`hash`, as `translation.md` has it for a type with no `PartialEq`: the
gem adds no equality the crate lacks. A `dup`, a `clone`, and a
`Marshal` copy are new objects that differ from their original, as they
are for any such value; `to_a` compares the labels. `TupleVariant`
therefore defines no equality. The `MessageDialogResult` module defines
the `==` rfd derives, and rfd's `Display` as `to_s`, once for `Custom` and
for the private `Value` class behind `Yes`, `No`, `Ok`, and `Cancel`,
since both are the enum's in Rust, and its reference entry is where a
reader of the enum looks for them. Each `Value` class freezes its
copies too, through `initialize_copy` and a Marshal hook, since Ruby's
`dup` and `Marshal.load` give an unfrozen object, which another Ractor
would receive as a copy rather than share.

### Equality

Against the crate's derives at the locked versions, the gem's
`Data.define` classes and its `==`, `eql?`, and `hash` methods in `lib/`
stand so: `MessageDialogResult` and its `Custom` follow `PartialEq` and
`Eq` alone, as above; `MessageLevel` (`src/message_dialog.rs:153`,
`Debug`, `Clone`, `Copy`, and `Default`) and `MessageButtons` define
none, so they compare by identity; `FileHandle`
(`src/file_handle/native.rs:9`, `Clone` alone) and the builders define
none. The handle classes are `Data.define` classes, one for each of
raw-window-handle 0.6.2's 29 window and display structs (`src/lib.rs:121-209`,
`:274-343`), each of which derives `PartialEq`, `Eq`, and `Hash`, so
`Data`'s `==`, `eql?`, and `hash` are what the derives give and the
classes add nothing.

## Strings and paths

An `impl Into<String>` argument takes a String, or an object that
converts to one implicitly, and anything else raises `TypeError`.
`add_filter`'s extensions are `&[impl ToString]`
(`src/file_dialog.rs:44-62`), so each element becomes a String with
`to_s`, since `ToString` formats any `Display` value.

A Rust `String` holds UTF-8 alone, so text that does not convert to it
has no Rust counterpart. magnus converts a Ruby String when the replay
hands it to rfd, transcoding one in another encoding and raising
`EncodingError` for one it cannot (the gem's copy of magnus 0.9.4,
`vendor/magnus_rfd/src/r_string.rs:1209-1222`, `:1276-1284`). The replay comes after the
terminal method has used the builder up, so each setter that keeps text
for a `String`, and `new` on the tuple variants, runs the same
conversion first (`Native.check_string`) and raises the same
`EncodingError`, leaving the builder as it was. On Windows a path goes
to rfd as UTF-8 too, so `set_directory` converts it first there
(`Native.check_path`). `FileHandle.from` does not: nothing uses a handle
up, so `file_name`, `debug`, `read`, and `write` raise the
`EncodingError` at each call, which the RDoc says.

`set_directory` and `FileHandle.from` take a String or any object with
`to_path`, through `File.path`, which refuses a NUL byte with Ruby's
`ArgumentError`. On Unix a path passes byte for byte, and a path rfd
returns comes back in the filesystem encoding. Windows stores paths as
UTF-16, so there a path goes to rfd as UTF-8 and comes back as UTF-8.
NTFS allows a name that is not valid UTF-16, with an unpaired surrogate,
and rfd's Windows dialogs turn each path they return into a `String`
with `String::from_utf16(...).unwrap()`
(`src/backend/win_cid/file_dialog/com.rs:25-34`, called at `:103`), so
a person who picks such a name makes rfd panic. A sync terminal method
catches the panic and raises `Error`; an async one runs the dialog on a
thread rfd starts (`src/backend/win_cid/file_dialog.rs:14-29`), whose
panic drops the channel's sender, so the future answers `None` and
`Future#value` `nil`, with the panic printed to standard error. No check
beforehand could refuse it, since the person chooses the name in the
dialog. `path_to_ruby` would turn an unpaired surrogate into U+FFFD, but
on Windows no path reaches it with one: rfd's paths have passed
`from_utf16`, and a `FileHandle`'s comes from Ruby as UTF-8.

A `bool` argument takes `true` or `false` only, and raises `TypeError`
for anything else, Ruby's truthy values included, as Rust's type checker
would. `FileHandle#write` copies its payload as a binary String that is
never interned, so a large payload is not kept for the life of the
process.

## Panics and errors

rfd has no error type: it reports nothing, and panics on a few inputs.
magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so every call into rfd and every poll of one of
its futures runs under `catch_unwind`, and a caught panic raises
`Ferro::Rfd::Error`, a class the gem defines, with the message `rfd
panicked: ` and the panic's text. Rust's panic hook still prints the
panic to standard error. `Error` carries nothing but rfd's panics, and
not all of them: rfd's two panics for a dialog started on a thread macOS
cannot show it from raise `ThreadError`, Ruby's class for a call from the
wrong thread, with the panic's text, as the error rule in `translation.md`
has for a call a crate panics on from the wrong thread ("Threads and
event loops"). The gem refuses first where a check can find the call, and
catches the panic where it cannot.

### Inputs rfd is known to panic on

The gem refuses each before rfd sees it, as the error rule in
`translation.md` requires, with `ArgumentError` and the panic's text
verbatim, in the terminal method, where rfd would panic. rfd's setters
take each of these inputs and its `Debug` shows them, so the gem's setters
take them too, and `debug` and `dup` of such a builder work as they do in
Rust; a setter that refused would make a builder Rust code can make
unreachable from Ruby. The terminal method has used the builder up by
then, as Rust's call that panics has moved it. Each refusal applies only
where rfd would panic: refusing what the crate accepts is not fidelity.

- **A NUL byte in a filter, with the portal.** The portal backend
  unwraps `CString::new` on each filter's name and on `*.extension` for
  each extension but `*` and the empty one
  (`src/backend/xdg_desktop_portal.rs:47-65`). The native layer runs the
  same conversions and words the panic as `Result::unwrap` does, such as
  ``called `Result::unwrap()` on an `Err` value: NulError(2, [116, 101,
  0, 120, 116])``. The gem refuses one in an `AsyncFileDialog` too,
  although rfd's async portal dialog panics on a thread it starts and
  its future answers `None` (`src/backend/xdg_desktop_portal.rs:19-34`):
  no input from Ruby may panic the crate on any thread, and that panic
  also prints to standard error. A Rust test on Linux drives rfd's real
  panic and compares texts; another checks the prediction on every
  platform.
- **A NUL byte in a title, a description, or a custom label, with
  GTK3.** GTK3 unwraps `CString::new` on a file dialog's title
  (`src/backend/gtk3/file_dialog/dialog_ffi.rs:26`) and on a message's
  labels, title, and description
  (`src/backend/gtk3/message_dialog.rs:44-82`), and the native layer
  checks them in that order, so the refusal carries the text of rfd's
  first panic. That panic happens inside a GLib callback, an `extern
  "C"` frame, where Rust aborts the process instead of unwinding, so
  `catch_unwind` could never see it and no test can drive it in process;
  a Rust test pins the text by driving the same
  `CString::new(...).unwrap()`. GTK3 passes filters, the file name, and
  the directory through `if let Ok` (`dialog_ffi.rs:43-103`), so those
  take a NUL byte.
- **A NUL byte in a file name beside a directory, with GTK4.** For a
  pick dialog, GTK4 joins the directory and the file name and hands the
  path to `gio::File::for_path` (`src/backend/gtk4.rs:96-98`,
  `:160-169`), and glib's conversion of a path to a C string expects no
  NUL byte, in release builds too (glib 0.22.11
  `src/translate.rs:735-743`). The panic happens in a task on GTK's
  thread, which glib catches, and rfd then panics on the calling thread
  with "GTK4 dialog task was dropped" (`gtk4.rs:71`, `:93`), so the
  process lives, but rfd has panicked. The refusal carries glib's text,
  the first panic's, `Invalid path with NUL bytes: NulError(...)`, which
  a run of the GTK4 build under Xvfb printed; a Rust test pins it by
  driving the same `CString::new(...).expect(...)`. `save_file` asks
  `Path::exists` of the joined path first, which is false for one with a
  NUL byte, and passes the name alone (`gtk4.rs:171-184`), so it takes
  the byte.
- **A window handle of another platform, on Windows and macOS.** rfd's
  Windows backend reaches `unreachable!` for anything but Win32
  (`src/backend/win_cid/file_dialog/dialog_ffi.rs:171`, `:183`;
  `src/backend/win_cid/message_dialog.rs:56`), and its macOS backend for
  anything but AppKit (`src/backend/macos/utils.rs:43`). The refusal's
  text includes `unreachable!`'s prefix, `internal error: entered
  unreachable code: `. A Rust test drives rfd's real panic with a parent
  of each kind of another system and compares: on macOS through `AsyncFileDialog::pick_file`,
  which converts the parent on the calling thread before it builds
  anything (`src/backend/macos/file_dialog.rs:51`), and on Windows
  through `FileDialog::pick_file`, which converts it before it shows
  anything. The portal and GTK ignore a kind they cannot use, so the gem
  refuses none on Linux.

Elsewhere rfd takes a NUL byte without panicking, so the gem does too:
titles and labels under the portal reach zenity as arguments, and GTK4
builds each title, label, filter name, and pattern with glib, which
checks a string for a NUL byte only with debug assertions on (glib
0.22.11 `src/gstring.rs:1950-1955`, `src/translate.rs:554-575`); the gem
builds in release mode, so GTK cuts the string at the NUL, as it does
for a Rust program built in release. A run of the GTK4 build under Xvfb
showed each such dialog open and close with Escape.

A zero where raw-window-handle holds a `NonZero` integer (an `hwnd` or
`hinstance`, an Xcb `window` or `visual_id`, a display or connection
address, or a Wayland address) is a value Rust's types cannot hold at
all. It raises `RangeError`, from `set_parent` and from the handle's
`debug`, with the text Rust's `TryFromIntError` gives, "number would be
zero for non-zero type".

Some panics cannot be refused, because no check beforehand could be
right. `FileHandle::read` unwraps the read's result
(`src/file_handle/native.rs:57`), so a file that cannot be read panics
in the poll, and `Future#value` raises `Error`; a path checked first
could change before the read. GTK4's `gtk4::init` fails without a
display, and rfd panics on the calling thread
(`src/backend/gtk4.rs:32-34`), which raises `Error`; rfd's `Once` is
then poisoned, so every later GTK4 dialog in the process raises `Error`
too, as in a Rust program.

### The errors the gem raises itself

A breach of Ruby's rules raises the class Ruby raises for it, as the
error rule says, and a wait that could never finish raises
`ThreadError`.

| Case | Class | Why |
|---|---|---|
| a call on a used builder or a used `Future` | `IOError` | Rust's move; a closed IO raises it |
| a frozen builder's setter | `FrozenError` | Ruby's class for it |
| a wrong type for an argument, a parent's handle, or an enum | `TypeError` | Rust's type checker |
| text that does not convert to UTF-8, at its setter or a tuple variant's `new`, and on Windows a path | `EncodingError` | magnus's conversion to a Rust `String`, run before the replay would ("Strings and paths") |
| a parent without `window_handle` or `display_handle`, or a handle missing a field of its kind | `NoMethodError` | Ruby's class for it, naming the method |
| a window number that matches no window, or a window without a content view | `ArgumentError` | a wrong argument; in Rust the parent would be a dangling `NSView` |
| a Wayland window with a Wayland display, for a file dialog in the default build | `ArgumentError` | rfd's portal would read both addresses as libwayland objects ("Wayland") |
| `Future#value` on macOS's main thread for a sheet | `ThreadError` | the main thread would wait on itself |
| a macOS dialog started on a thread rfd cannot show it from, refused or caught | `ThreadError`, with rfd's message | a call from the wrong thread ("Threads and event loops") |
| `AppKitWindowHandle#debug` from another thread with no running app | `ThreadError` | nothing would drain the main queue |
| `Future#dup` or `#clone` | `TypeError` | rfd's futures are not `Clone` |
| `FileHandle#write` failing | the `Errno` class for its OS error on Unix; `IOError` with Rust's message on Windows and for an error with no code | Windows' codes are not errno values |

The window-number messages, "no window of this app has window number 42"
and "window number 42 has no content view", and the Wayland message are
the gem's: rfd never makes the lookup, and never refuses the pair.

## Threads and event loops

What starts a dialog, and on which thread it may run, differs by
platform in rfd, and ferro-rfd keeps rfd's behavior except where rfd
would panic or deadlock.

| Platform and call | rfd 0.18.0 | ferro-rfd |
|---|---|---|
| macOS, sync, main thread | runs the dialog (`src/backend/macos/utils.rs:20-22`) | runs it, GVL released |
| macOS, sync, another thread, `NSApp` running | hands it to the main thread and waits (`utils.rs:23-27`) | the same, GVL released; the main thread has to be in its run loop |
| macOS, sync, another thread, no running `NSApp` | creates the application on that thread, then panics (`utils.rs:24-29`) | refuses first: `ThreadError`, with rfd's message |
| macOS, async file dialog, or async message with a parent window, another thread, no running `NSApp` | panics (`src/backend/macos/modal_future.rs:117`) | refuses first, the same way |
| macOS, async, another thread, running `NSApp` without a window | panics (`modal_future.rs:117`) | the panic is caught, and known by its text: `ThreadError`, with rfd's message |
| macOS, async, main thread, no running app or no window | prints a note and runs a modal dialog inside the terminal call (`modal_future.rs:104-115`) | the same, inside the terminal method, before `value` |
| macOS, async message without a parent window | shows an alert from a thread it starts (`src/backend/macos/utils/user_alert.rs:177-196`) | from any thread |
| macOS, `Future#value` on the main thread while a sheet is pending | would deadlock | refuses: `ThreadError` |
| Windows, any thread | initializes COM per call (`src/backend/win_cid/utils.rs:15-35`); a thread already in a multithreaded apartment gets `None` | as rfd |
| Linux and the BSDs, portal | asks the portal over D-Bus, else runs zenity; with neither, logs and answers `None` or `Cancel` | as rfd: `nil` or `Cancel` |

rfd asks `+[NSApplication sharedApplication]` before it panics, which
creates the application on the wrong thread (`utils.rs:24-25`). The
refusals exist only to spare that side effect, so they raise what the
caught panic would. To decide without creating an application, the gem
reads AppKit's `NSApp` global itself, null until an application exists,
and sends `isRunning` only to one that exists, through objc2, which rfd
already links; the main-thread test is objc2's `MainThreadMarker::new`.
AppKit writes `NSApp` after Rust code starts, so the gem declares it a
mutable extern static and reads it with an atomic acquire load: an
immutable extern static that changes is undefined behavior (the Rust
Reference, `items.extern.static.read-only`). A Rust test on macOS drives
rfd's real off-main panics on a spawned thread and compares their texts
with the gem's copies, and a Ruby test in a child process checks that
the refusals leave `NSApp` null, which tells a refusal from a caught
panic.

The check and rfd's hop race: an app that stops running between the
`isRunning` check and the hop leaves the thread waiting for a main queue
nobody drains. rfd's hop has the same window (`utils.rs:26-27`), and
AppKit offers no atomic "run on the main thread if it is running".

rfd recommends starting a dialog on the main thread and awaiting it on
another (`src/lib.rs:79-86`). On macOS with a running app and a window,
an async terminal call begins a sheet and returns at once, and the sheet
finishes in a completion handler on the main thread's run loop
(`modal_future.rs:79-103`). A `value` on the main thread could never see
it finish, so it raises `ThreadError` instead of waiting.

## The GVL

A dialog waits for a person, so holding Ruby's global VM lock through
one would stop every other Ruby thread until the person answers. A sync
terminal method runs rfd's call with the GVL released, with no
unblocking function: rfd cannot cancel a dialog, so Ctrl-C,
`Thread#raise`, and `Thread#kill` take effect when it closes, and
process exit waits for it. Making an async future releases the GVL on
macOS, where making one can run a whole modal or wait for the main
thread (`modal_future.rs:79-119`); on Windows and Linux making one never
blocks, so it keeps the GVL. A `debug` that looks an AppKit window up
releases it too, since the lookup may wait for the main thread. While
the GVL is released the native layer touches no Ruby object, and the
work catches its panics, since a panic cannot unwind out of the `extern
"C"` function Ruby calls.

On macOS a modal dialog on the main thread runs a nested run loop while
the GVL is released. Native code that the run loop calls, such as a host
application's event handlers, must not call Ruby without taking the GVL
first.

The release goes through `rb_thread_call_without_gvl`, which always runs
the work, inside magnus's `protect`. Ruby runs pending interrupts before
it releases the GVL and after it takes it back, and an interrupt that
raises leaves the call with `longjmp`; `protect` turns the jump into an
`Err` that magnus raises once the method's Rust values are dropped, and
the jump skips only the closure `protect` runs, which owns nothing.
`gvl.rs`'s module documentation cites the Ruby source for each step.

`rb_thread_call_without_gvl2` is the trap here. Ruby's documentation of
`rb_thread_call_without_gvl` recommends it for work that has finished,
but it skips the work whenever an interrupt is pending, and an interrupt
Ruby holds back stays pending: inside a user-defined
`Exception#backtrace`, Ruby marks the thread as raising, and a thread so
marked runs no interrupts. A design built on
`rb_thread_call_without_gvl2` that fell back to running the work with
the GVL held after a few skips stalled every Ruby thread for the whole
dialog. Tests in a child Ruby begin a dialog and a future's wait inside
`Exception#backtrace` with an interrupt pending, and fail if either
holds the GVL.

The cost is the trade Ruby's IO makes: an interrupt that arrives while a
sync dialog is open raises when it closes, and the person's answer is
discarded. The RDoc and README say so. A future's answer is not lost
that way ("Futures").

The design is ferro-arboard's ([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "The GVL and
the clipboard's lock"). ferro-global_hotkey copies ferro-rfd's, and
ferro-notify_rust takes ferro-rfd's wait on a future.

## Futures

rfd's async methods answer `impl Future`. Ruby has nothing to poll a
future with, and a method that blocked until the answer arrived would
lose the case rfd's docs recommend, a sheet started on macOS's main
thread, since blocking there would wait on that thread's run loop. So
each async terminal method, and `FileHandle#read` and `#write`, answers
a `Ferro::Rfd::Future`, which holds rfd's future unchanged, and
`Future#value` waits for it. `value` is Ruby's name for waiting on a
concurrent result (`Thread#value`, `Ractor#value`); Rust has no method
here, only `.await`.

`value` blocks, and the gem has no method that asks without waiting.
rfd's futures have one method, std's `Future::poll`, which takes a
`Context` holding a `Waker`: the handle an executor gives a future to
say when to poll again. Ruby has no executor, and a poll with no waker
would answer "not yet" with no way to learn when to ask again, so a
caller would have to spin. On Windows and under the portal the first
poll is also what starts the dialog
(`src/backend/win_cid/file_dialog.rs:14-29`,
`src/backend/xdg_desktop_portal.rs:19-34`), which a method that only asks
should not do. A Ruby program that must not block waits on another
thread, as `Thread.new { future.value }` does, and the RDoc shows that.

`value` is the whole of the counterpart because a Rust caller has nothing
more to ask of an rfd future. Its async methods answer `impl Future`, a
type that offers `.await`, `poll`, and a drop, and no more. `.await` is
`value`, and `poll` is the readiness check above. rfd has no way to
cancel: a Rust caller stops waiting by dropping the future, and what a drop
does is each backend's to say, not a call rfd offers (the GTK 3 message
dialog destroys its window as it drops, `src/backend/gtk3/message_dialog.rs:183-189`).
A `cancel` would
bind nothing the crate has, and would have to choose whether to close the
dialog. What stops a wait in Ruby is an interrupt, below, which leaves
the dialog open.

What starts the work is rfd's, and the gem keeps it. rfd's call that
makes the future runs when the terminal method runs, not at the first
poll, so macOS opens its sheet at once, as rfd does. On Windows and with
the portal nothing happens until the future is polled
(`src/backend/win_cid/file_dialog.rs:14-29`,
`src/backend/xdg_desktop_portal.rs:19-34`), so a `Future` dropped
unasked never opens its dialog there. The GTK backends start the dialog
as the future is made (`src/backend/gtk3/gtk_future.rs:54-65`,
`src/backend/gtk4.rs:61-72`), without blocking.

`.await` takes the future, so the `value` that answers, or raises the
exception the work finished with, uses the `Future` up, and a later
`value` raises `IOError`. A Ruby `Mutex` lets one thread wait at a time;
a second waiter gets that `IOError` once the first has the answer.

A frozen `Future` is not used up, as the consumed-value row's last
sentence has it: a frozen object cannot record the mark. The native
future already answers the same outcome at every call, so the Ruby
`Future` keeps no copy of it, and `value` on a frozen one asks again. A
`Future` used up before it was frozen stays used up. `freeze` also drops
the `Mutex`, which no Ractor can share, so `Ractor.make_shareable`, which
calls it, can make a `Future`. A frozen `Future`'s waiters, in one
Ractor or several, then call the native layer together, and it makes
each wait ("Waiters").

`value` polls once with the GVL held, in case the answer is there, then
waits with the GVL released and an unblocking function that unparks the
waiting thread. So Ctrl-C, `Thread#raise`, `Thread#kill`, and `Timeout`
end the wait without closing the dialog, the future stays pending, and a
later `value` waits on, as a Rust future polled through `Pin<&mut _>`
stays pollable until it is ready. An interrupt that raises nothing, such
as `Thread#wakeup`, starts the wait again. The waiting thread is
recorded where it parks, inside the released region, because a Ruby
thread can resume on another native thread after Ruby runs its
interrupts, as under the M:N scheduler, and the waker must unpark the
thread that parked.

An interrupt can raise just as rfd's future finishes, after `poll` was
ready. Each poll therefore stores what rfd's future finished with, or
the panic it raised, in the native future, in place of rfd's future,
before the interrupt's jump can drop it, and rfd's future is never
polled again. A finished Rust future that was polled again would
panic ("`async fn` resumed after completion"), and keeping that panic
would report an error for a write that succeeded. Ruby also checks for
interrupts as a C method returns, which can discard the tagged Array
before the Ruby `Future` keeps it, so the native future answers the same
outcome on every call, building the Array anew.
`Thread.handle_interrupt` around the wait cannot close that gap:
`:never` would keep the wait from being interrupted at all, and
`:on_blocking` defers an interrupt pending before the wait past the
check that comes before the GVL is released, so the wait would run until
the dialog closed. One gap remains: an interrupt that lands after the
Ruby `Future` has recorded the answer and before `value` returns loses
it, as Rust's cancellation of a dropped future would.

The native layer answers a finished future as a tagged Array (`[:handle,
path]`, `[:handles, paths]`, `[:result, result]`, `[:bytes, bytes]`,
`[:written, nil]`, `[:raise, exception]`) rather than raising, so an
exception that escapes the native call is always an interrupt's and is
never kept as the outcome.

A `Future` cannot be copied: rfd's futures are `Send` and not `Clone`
(`src/backend.rs:63-67`), so a copy that shared the native future would
answer twice. `dup` and `clone` raise `TypeError` in the words Ruby uses
for `Thread`, and `Future.new` is private.

### Waiters

The error rule in `translation.md` has a second waiter wait, as Ruby's
`Mutex` makes a second thread wait, and a frozen `Future` has no Ruby
lock to make it. So the native future lets any number of threads wait
at once, and holds no lock while any of them waits. Its lock guards
rfd's future only while one thread polls it once, or reads what it
finished with. Between polls each thread parks with the GVL released,
as one waiter does.

rfd's future, like any Rust future, wakes only the waker of its latest
poll, so a thread that polled with a waker that wakes only that thread
would go unwoken once another thread polled after it. The native future
polls rfd's with one waker that wakes every thread in a list of
waiters, and each thread adds its waker to that list before it polls. A wake empties
the list, and each woken thread adds its waker back when it polls
again; a wait that ends, by an answer or an interrupt, takes its waker
out, so an interrupted thread leaves nothing behind for a wake to reach.
An interrupt ends one waiter and no other, and whichever thread polls
after rfd's future finishes stores what it finished with for the rest.

A thread takes the lock with the GVL held, for the poll that comes
before the wait, and that is sound because its holder needs nothing a
Ruby thread has. The lock is never held while Ruby code runs, a Ruby
object is made, or a thread waits, and rfd's polls are brief and never
call Ruby: they check a channel, start the thread a file is read on, or
read a dialog's state. The tagged Array is built from a shared reference
to the outcome once the lock is let go. Building it under the lock could
hang every Ractor: making a Ruby object can start a garbage collection,
which waits until each Ractor's running thread checks its interrupts
(`rb_vm_barrier`, `gc.c:180`, and `rb_ractor_sched_barrier_start`,
`thread_pthread.c:1448-1485` at Ruby v4.0.9), and a thread of another
Ractor blocked on the lock with its Ractor's GVL held never checks them. A
wake takes only the list's lock, so rfd's thread can wake the waiters
while a waiter holds the future's lock.

These were rejected:

- Waiting for the native lock with the GVL released: a Rust `Mutex`
  cannot be interrupted, so Ctrl-C, `Thread#raise`, and `Timeout` would
  not end the second thread's wait until the first thread's ended, which
  can be when the dialog closes.
- A native lock that a waiter could leave on an interrupt, with a
  condition variable the unblocking function signals: a second
  implementation of Ruby's `Mutex`, which still orders waiters that need
  no order, since every one gets the same outcome.
- futures-util's `Shared`, which needs a `Clone` output and a new
  dependency, and would still need this layer's wait and interrupt
  handling around it.

## FileHandle

rfd's `FileHandle` wraps a path in a private field
(`src/file_handle/native.rs:8-10`), so the Ruby `FileHandle` is a class,
not `Data`, holding the path, frozen and shareable, as are its `dup`,
`clone`, and `Marshal` copy, and each method
rebuilds rfd's handle from the path and runs rfd's code on it.
rfd gives `FileHandle` no public constructor: `wrap` is `pub(crate)`
(`native.rs:12-18`), and Rust code outside rfd makes a handle through
`From<PathBuf>` (`:105-109`). So `From<PathBuf>` becomes
`FileHandle.from(path)`, as `translation.md`'s `From` row has it, and
`new` is private, as the `Default` row gives a type `new` only where
the crate has one. The handles a dialog returns come through `from`
too. `From<FileHandle> for PathBuf` converts
into std's `PathBuf`, whose Ruby counterpart is a String, a core class
the gem does not change, so it becomes `FileHandle#to_path`, Ruby's
conversion of an object to a path, which `File.read(handle)` calls, by
`translation.md`'s row for a `From` impl into a type of Rust's standard
library. rfd's methods borrow the handle
(`native.rs:20-96`), and `From<&FileHandle> for PathBuf` exists beside
the consuming one (`:105-121`), so a handle stays reusable. `read` and
`write` answer futures, as `async fn` does; rfd runs each on a thread it
starts when the future is first polled (`native.rs:36-82`).

## Parent windows

### The protocol, and handles from any gem

rfd's `set_parent` takes `&W` where `W: HasWindowHandle +
HasDisplayHandle`, and copies both raw handles out at once, keeping each
only if reading it succeeds (`src/file_dialog.rs:96-108`). A trait bound
is a duck type in Ruby, so `set_parent` takes any object that answers
`window_handle` and `display_handle`, each a handle value or `nil`,
which is rfd's `.ok()` turning an error into `None`. The handle values
are raw-window-handle's structs as `Data` classes holding Integers, with
raw-window-handle's field names. raw-window-handle's structs are
`#[non_exhaustive]`, so its `new` is how Rust code makes one, and it
fills the optional fields: `hinstance` with `None`, Xlib's `visual_id`
with 0, Xcb's with `None` (raw-window-handle `src/windows.rs:83-88`,
`src/unix.rs:71-76`, `:145-150`). The Ruby values default those fields
the same way, so `Win32WindowHandle.new(hwnd)` works as Rust's does.

`translation.md` binds a `#[non_exhaustive]` struct that the crate takes
back into itself as a class that wraps the native value, with a writer
per field, and rfd's `set_parent` takes these structs back. The handle
classes are `Data` classes all the same. That row keeps a struct's hidden state, which
`Data` would drop, and keeps Rust's ownership rules for a value Rust
code changes in place. raw-window-handle's structs have neither: every
field is public, and each derives `Copy`, `PartialEq`, `Eq`, and `Hash`
(raw-window-handle `src/windows.rs:49-56`, and the others alike), so the
`Copy` row's first exception, a `Copy` type bound as a `Data` class,
applies. Rust code sets an optional field by assignment after `new`
(`let mut h = Win32WindowHandle::new(hwnd); h.hinstance = Some(i);`),
which changes a copy no one else holds; `with`, or `new` with every
field, makes the same value. `#[non_exhaustive]` keeps Rust code
outside raw-window-handle from writing a struct literal, and `Data`'s
`new` with every field is that literal, but it makes no value `new` and
assignment cannot, so it adds nothing the crate lacks. The RDoc says
which Ruby call stands for the assignment.

A handle is read by its kind, not by its class. Its kind is the name of
the raw-window-handle struct it mirrors, which is also the variant rfd
matches on: the last segment of the name of the handle's class or its
nearest named ancestor, among the struct names the gem binds. Its fields
are then read by raw-window-handle's names. So a value from a window
library, such as one named `Tokra::RawWindowHandle::Win32WindowHandle`,
reaches rfd as it is, and so does a subclass of ferro-rfd's class. A
value of another kind, or of an unnamed class, raises `TypeError`, and
one missing a field of its kind raises `NoMethodError` naming it. The
kind cannot come from the fields alone, since Xlib and Xcb windows both
have `window` and `visual_id`. [`repository.md`](../../../../docs/contributors/design/repository.md),
"Window handles between gems", says why handles cross between gems this
way rather than through a shared gem.

Soundness does not rest on the value's class: every kind the gem takes
is either checked by the platform or never followed by rfd, so any
object that passes the kind check is as safe as one of ferro-rfd's.

`set_parent` takes any parent whose handles Rust's types can hold, as
rfd's does, and the terminal method refuses one this build's rfd would
panic on, or read through, as "Inputs rfd is known to panic on" has it.
The parent counts only while its window exists, and on Windows a
dialog owned by another thread's window waits on that thread's message
loop.

### Which kinds are sound

A raw handle is an Integer from Ruby that could be anything, and a
pointer rfd follows would corrupt memory when wrong. So the gem binds
every kind raw-window-handle has, and lets one cross as Integers only
where rfd never follows it as a pointer; where rfd would, the gem
resolves it itself or refuses it:

| Kind | What rfd does with it | ferro-rfd |
|---|---|---|
| `Win32WindowHandle` | passes the `HWND` to `IFileDialog::Show` and `MessageBoxW` (`src/backend/win_cid/file_dialog/dialog_ffi.rs:129-131`, `src/backend/win_cid/message_dialog.rs:207-208`); Windows checks an `HWND`, and a bad one fails the call, which rfd answers as `nil` or `Cancel` | bound as raw-window-handle has it |
| `XlibWindowHandle`, `XcbWindowHandle` | the portal formats the window ID as text, `x11:<hex>`, and never reads the display (`src/backend/xdg_desktop_portal/window_identifier/mod.rs:24-43`) | bound as raw-window-handle has it |
| `AppKitWindowHandle` | retains `ns_view` as an `NSView` and asks it for its window (`src/backend/macos/utils.rs:34-45`) | translated: a window number the gem looks up |
| `WaylandWindowHandle` with `WaylandDisplayHandle` | the portal built with `wayland` reads both as libwayland objects for a file dialog | refused for a file dialog in that build; bound everywhere else |
| `UiKitWindowHandle`, `OrbitalWindowHandle`, `OhosNdkWindowHandle`, `DrmWindowHandle`, `GbmWindowHandle`, `WinRtWindowHandle`, `WebWindowHandle`, `WebCanvasWindowHandle`, `WebOffscreenCanvasWindowHandle`, `AndroidNdkWindowHandle`, `HaikuWindowHandle` | the portal and GTK3 match none of them and ignore the parent (`window_identifier/mod.rs:39-41`, `src/backend/gtk3/utils.rs:179`), GTK4 ignores every parent (`src/backend/gtk4.rs:251`), and Windows and macOS panic with `unreachable!` before reading one (`src/backend/win_cid/file_dialog/dialog_ffi.rs:171`, `:183`; `src/backend/win_cid/message_dialog.rs:56`; `src/backend/macos/utils.rs:43`) | bound as raw-window-handle has them; taken on Linux, refused on Windows and macOS ("Inputs rfd is known to panic on") |

Display handles carry addresses that rfd reads only in the Wayland pair,
so every other display kind, `GbmDisplayHandle`'s device and the X11
displays included, is bound as raw-window-handle has it, with its
addresses kept and never followed. rfd's `parent` is the window
handle, and the display rides beside it (`src/message_dialog.rs:72-79`),
so to rfd a parent that answers only a display is no parent: on macOS an
async message with one shows the alert rfd shows without a window, not a
sheet. Message dialogs under the portal run zenity with no parent at all
(`src/backend/xdg_desktop_portal.rs:291-341`). Without a parent, rfd's
macOS async file dialogs attach to the app's main window, or its first
window, anyway (`src/backend/macos/modal_future.rs:70-75`).

### AppKit windows by number

raw-window-handle's `AppKitWindowHandle` holds `ns_view:
NonNull<c_void>`, a pointer that has to stay valid for the lifetime of
the `WindowHandle<'a>` that borrows it (raw-window-handle
`src/appkit.rs:46-110`, `src/borrowed.rs:200-257`). Ruby has no lifetime
to tie an Integer to, and no way to check that an address is a live
`NSView`, and rfd retains whatever the pointer points at, which is
undefined behavior the moment it is not a view. `translation.md` drops
lifetimes "documented where they change behavior"; here dropping it
would make the handle unsound.

So ferro-rfd's `AppKitWindowHandle` holds `window_number`, the
`NSInteger` that `-[NSWindow windowNumber]` answers, which identifies a
window without pointing at it. The class keeps raw-window-handle's name,
since the kind is the variant rfd matches on, and translates the field.
When the dialog runs, the gem asks `-[NSApplication
windowWithWindowNumber:]` for the window, which answers `nil` for a
number that matches none of the app's windows, takes the window's
`contentView`, holds both retained while rfd runs, and hands rfd an
`AppKitWindowHandle` holding that view. rfd asks the view only for its
window (`utils.rs:39-41`), so it shows the same dialog it would for a
Rust caller's handle to any view in that window. A wrong or stale number
raises `ArgumentError` instead of reaching rfd as a pointer. With no
`NSApplication` at all, the gem reads `NSApp` as the thread refusals do,
and no number matches a window, without creating one.

The window is looked up when the dialog runs, not when `set_parent` is
called, which is when rfd copies a handle: no Ruby value can keep an
`NSView` alive, on the main thread, until the call. That is sounder than
Rust's, where the pointer copied at `set_parent` can dangle by the time
of the call.

Only the main thread may use `NSApplication` and `NSWindow`
(objc2-app-kit marks them `MainThreadOnly`), so the lookup, rfd's call,
and the release run there together, in one closure that returns Rust
values only:

- on the main thread, directly;
- on another thread, when an `NSApplication` runs, through
  `dispatch2::run_on_main`, the hop rfd itself makes for a sync dialog
  from another thread (`utils.rs:23-27`). rfd then finds itself on the
  main thread and runs as it would there. For an async dialog this moves
  rfd's window lookup, which rfd makes on the calling thread against
  `MainThreadMarker::new_unchecked` (`utils.rs:35-36`, "TODO: Move this
  requirement up"), onto the main thread, where `ModalFuture::new`
  starts the sheet as rfd's `run_on_main` call would
  (`modal_future.rs:79-103`);
- on another thread with no running app, never: the gem's thread
  refusals ("Threads and event loops") fire first, and `debug`, which
  has no rfd refusal, raises `ThreadError`.

The GVL is released for the whole closure. A hop waits for the main
thread's run loop with no unblocking function, as rfd's hop does: if the
main thread is blocked in Ruby instead, say joining the calling thread,
the call never returns, and neither Ctrl-C nor `Thread#kill` reaches it.
Ferro::Rfd's RDoc says so, in its "Parent windows" section, which each
`set_parent` entry links to.

The lookup sends three messages through objc2's `msg_send!` on
`AnyObject` rather than adding objc2-app-kit's typed classes, as the
`NSApp` check does, and takes dispatch2, already rfd's, as a direct
dependency for `run_on_main`. Off macOS nothing is looked up: on Windows
an AppKit handle is refused with rfd's panic text, and on Linux the
portal ignores it, so it is no parent. The refusal type off macOS is
uninhabited, so the compiler proves no lookup refusal reaches a dialog
there.

### Wayland

rfd reads a Wayland parent in one build only, and only for a file
dialog. With the portal and `wayland`, the default, a file dialog's
`from_raw_handle` takes a Wayland window with a
Wayland display (`window_identifier/mod.rs:33-38`), hands the display
pointer to wayland-backend's `unsafe fn from_foreign_display`, which
calls libwayland's `wl_display_create_queue` on it (wayland-backend
0.3.17 `src/sys/client_impl/mod.rs:271-283`), and reads the surface
pointer as a `wl_proxy` (`window_identifier/wayland.rs:25-44`), to
export it through xdg-foreign and name it to the portal. Wayland has no
call that checks that an address is a live `wl_display` or `wl_surface`,
and a wrong one is undefined behavior inside libwayland-client. Nothing
can be looked up in its place, as an AppKit window is by number: a
Wayland surface has no name outside its connection, and the connection
is the pointer. rfd builds the exported handle itself, and the type that
would carry one, `WindowIdentifierType::Wayland(String)`, lives in a
private module (`src/lib.rs:132`, `mod backend`), so no public rfd API
takes an exported handle. Passing one to the portal from the gem would
bypass rfd. That pair, in that build, is the one parent Ruby cannot bind
soundly.

Everywhere else rfd never follows the pointers. The portal without
`wayland` matches only X11 windows and ignores the rest
(`window_identifier/mod.rs:39-41`), and with `wayland`, a Wayland window
with no display, or with another kind of display, falls to the same arm.
The portal's message dialogs run `zenity`, which takes no parent, and
never read the parent in any build (`src/backend/xdg_desktop_portal.rs:292-320`).
GTK3 compares the surface pointer with GTK's toplevel windows' and reads
nothing through it (`src/backend/gtk3/utils.rs:127-189`). GTK4 opens
every dialog with `None::<&Window>` (`src/backend/gtk4.rs:251`).

So `WaylandWindowHandle` and `WaylandDisplayHandle` are bound as
raw-window-handle has them, with a non-zero address each, and every
build takes them, except that in the portal built with `wayland` a file
dialog's terminal method refuses a Wayland window with a Wayland display
with `ArgumentError`. A message dialog takes the pair in that build too,
since rfd never reads it there: refusing it would refuse what the crate
accepts. Every build is sound; only what a build accepts differs, as
GTK3's NUL refusals differ from the portal's. A Rust test pins which
builds refuse, and the Ruby tests run in the default build and in each
option set's CI job.

## Backends and Cargo features

rfd's features sort as [`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md) has
it. `cargo metadata` lists fourteen for rfd 0.18.0: `default`, the six
others in its `[features]` table (`Cargo.toml:38-56`), and seven that
Cargo makes for optional dependencies that no feature lists with `dep:`
(`Cargo.toml:91-134`):

| rfd 0.18.0 feature | Kind | ferro-rfd |
|---|---|---|
| `xdg-portal` (default) | offered | the default Linux backend |
| `wayland` (default) | offered | built by default; left out by `--no-default-features --features=xdg-portal` |
| `gtk3` | offered | `--no-default-features --features=gtk3` |
| `gtk4` | offered | `--no-default-features --features=gtk4` |
| `common-controls-v6` | offered | `--features=common-controls-v6`, beside the defaults |
| `file-handle-inner` | built in | on the dependency line, so `--no-default-features` cannot remove it |
| `glib-sys`, `gobject-sys`, `gtk-sys` | dropped | `gtk3` turns them on |
| `pollster` | dropped | `xdg-portal` turns it on |
| `wayland-backend`, `wayland-client`, `wayland-protocols` | dropped | `wayland` turns them on |

Each of the seven dropped features only compiles a dependency. rfd's
source checks none of them with `cfg(feature = ...)`, and its build
script counts only `gtk3`, `gtk4`, and `xdg-portal` (`build.rs:21-30`),
so alone one reaches nothing rfd's code or Ruby reads; the feature that
uses the crate turns it on. The gem's `[features]` table leaves them out,
so Cargo refuses one at install as it refuses any name the gem lacks.

rfd's build script panics unless exactly one of `gtk3`, `gtk4`, and
`xdg-portal` is on (`build.rs:21-30`), so the GTK sets replace the
defaults, and that panic is the refusal an installer sees for two
backends or none. On macOS and Windows rfd's GTK and Wayland crates are
target-gated off, so the Linux sets change nothing there, and the gate's
Clippy run per set checks the code the features gate in the gem.

`wayland` links the system's `libwayland-client` (wayland-sys probes it
with pkg-config), so the default build needs `pkg-config` and
libwayland's development files to build on Linux, and the library at run
time, even under X11. rfd uses it only to name a Wayland parent
(`window_identifier/mod.rs:8-9`). The `xdg-portal` set builds the portal
without it, and there a Wayland parent is no parent.

`FEATURES` lists the features of the gem's `[features]` table its
extension was compiled with, read with `cfg!`, and a Rust test fails
when that list and the table in `ext/ferro_rfd/Cargo.toml` differ, so a
feature added there cannot be missing from `FEATURES`. Which backend
serves a build follows rfd's `cfg` (`src/backend.rs:8-22`): the portal
on Linux and the BSDs unless `gtk3` or `gtk4` is built. The native
layer's constants for the portal, GTK3, and "reads Wayland" decide the
NUL and Wayland refusals, and the Ruby tests branch on `FEATURES`, so
each build fails when its side of a gated behavior is wrong.

### The GTK backends

Both run GTK on a thread rfd starts (`src/backend/gtk3/utils.rs:17-50`,
`src/backend/gtk4.rs:15-43`) and post each dialog to it, so a dialog's
code runs inside a GLib callback, and a GTK host app would have two
threads driving GTK. Neither backend panics on a handle: GTK3 looks for
GTK's toplevel windows and ignores other handles, and GTK4 ignores the
parent, so the gem refuses no kind under either.

GTK3 without a display waits forever: `gtk_init_check` fails, the GTK
thread ends (`utils.rs:30-34`), and nothing runs the callback rfd waits
for (`utils.rs:77-82`). rfd does the same in a Rust program, so the gem
adds no refusal, and the RDoc and README say so. GTK4 without a display
raises `Error` ("Panics and errors").

### common-controls-v6

With the feature, rfd shows a Windows message dialog through
`TaskDialogIndirect`, which shows custom button labels
(`src/backend/win_cid/message_dialog.rs:70-198`); without it, through
`MessageBoxW`, whose custom sets show the system's labels and answer the
standard results (`:204-222`). Only version 6 of ComCtl32 exports
`TaskDialogIndirect`, and rfd's documentation tells the application to
carry a manifest that selects it (`src/lib.rs:88-98`), linking an
example that embeds one with embed-resource. windows-sys imports the
function when the module that calls it loads (windows-sys 0.61.2
`src/Windows/Win32/UI/Controls/mod.rs:282`, through windows-link's
`raw-dylib`), so an extension built with the feature and no manifest
fails to load in `ruby.exe`, whose manifest selects no Common Controls:
`require` raises `LoadError`, "127: The specified procedure could not be
found", on RubyInstaller's build of Ruby's master of 2026-11-10.

A Rust application is an executable, and its manifest selects ComCtl32 6
for the process. The gem's extension is a DLL in `ruby.exe`'s process,
which the gem cannot change. Windows reads a manifest from a DLL too:
the loader takes a DLL's resource 2
(`ISOLATIONAWARE_MANIFEST_RESOURCE_ID`) and resolves that DLL's imports
under the activation context it makes from it, where an executable's is
resource 1 (`CREATEPROCESS_MANIFEST_RESOURCE_ID`), which sets the
process's default context. So with the feature, the extension carries
the manifest rfd asks for, as resource 2, and its import binds to
ComCtl32 6 while every other module in the process keeps what it had.
This is `translation.md`'s row for something the crate needs from the
host application: the gem supplies, for its DLL, what rfd asks the
application to supply.

`ext/ferro_rfd/common-controls-v6.manifest` declares the dependency on
`Microsoft.Windows.Common-Controls` 6.0.0.0, as Microsoft's "Enabling
Visual Styles" gives it, and nothing else. `common-controls-v6.rc` lists
it as resource 2, and as resource 1 for Cargo's test harness, an
executable that otherwise dies on start with
`STATUS_ENTRYPOINT_NOT_FOUND`; each binary reads the one its kind takes.
`build.rs` compiles the `.rc` only with the feature on a Windows target,
through embed-resource's `compile_for_everything` and
`manifest_required`, which links it into every binary the package builds
and fails the build when no resource compiler runs, so a build never
produces an extension `ruby.exe` cannot load. embed-resource is the tool
rfd's example uses, and it finds the resource compiler for each
toolchain: MinGW's `windres`, which comes with the MSYS2 toolchain
RubyInstaller compiles gems with, or `rc.exe` or `llvm-rc` for MSVC. It
is an optional build dependency that only the feature turns on, so the
default build neither compiles nor runs it. Calling `windres` by hand
would be shorter for MinGW alone, and would be code the repository
carries in place of the library rfd points to.

These were rejected:

- An activation context made in the extension's Rust before the import
  resolves: the loader resolves a load-time import before
  `Init_ferro_rfd` runs, so no code in the extension runs first.
- Delay-loading `TaskDialogIndirect`: the import is windows-sys's, made
  with `raw-dylib`, which the gem does not control; GNU ld, which
  RubyInstaller's toolchain links with, has no `/DELAYLOAD`; and the
  delayed call would still need a context the gem activates around each
  dialog, `unsafe` FFI on every call.
- Fiddle, or a second native module, activating a context around
  `require`: it works, but it is code in Ruby or a second DLL, with
  `CreateActCtxW` and a temporary manifest file, where a resource is
  data the loader reads.

## Ractors

rfd's builders are `Send` (`src/file_dialog.rs:32-35`,
`src/message_dialog.rs:24-26`), and each call builds a new one, so a
call may come from any thread, macOS's checks included, and the
extension marks itself Ractor-safe. The file builders and `FileHandle`
are `Sync` as well (`src/file_dialog.rs:34-35`,
`src/file_handle/native.rs:9-10`), which a frozen one's sharing needs, and
`ext/ferro_rfd/src/lib.rs` asserts it where it compiles, so a release of
rfd that took `Sync` away fails the build. The `SAFETY` comment on that block
in `ext/ferro_rfd/src/lib.rs` gives the reasons from Ruby's
`extension.rdoc`.

Every value but a `Future` and the message builders is a Ruby object
holding only Ruby values: the file builders, the enum values, the handle
values, and `FileHandle`. A frozen one is shareable, and another Ractor
gets the object itself; an unfrozen file builder reaches another Ractor
as a copy Ruby makes, which Ruby makes without a Marshal hook because the
object wraps nothing native.

rfd's `MessageDialog` is `Send` and not `Sync`: it implements `Send`
alone (`src/message_dialog.rs:24-26`), since its raw handles are neither,
and `AsyncMessageDialog` holds one. So by `translation.md`'s row for such
a type, another Ractor is refused a message builder, frozen or not. Each
`MessageDialog` holds a `Native::NoClone`, a typed data object with no
Marshal hook, as ferro-arboard's builders do, and `AsyncMessageDialog`
reaches one through the dialog it holds: Ruby 4.0's copy fails to
allocate one, Ruby 4.1's has no hook to copy it with, and
`Ractor.make_shareable` cannot make it shareable. `dup` and `clone` stay
rfd's `Clone`, sharing the `NoClone`, which holds nothing, and `Marshal`
refuses a message builder as Ractors do, which rfd's lack of a
serialization leaves no reason to keep.
`FileHandle`, the `MessageButtons` and `MessageDialogResult` values, and
their `TupleVariant` answer private `marshal_dump` and `marshal_load` for
Marshal alone: each is frozen down to its fields and shareable, so another
Ractor receives the object itself, and Ruby's master, which copies a plain
object field by field and asks it for no hook, never has one to copy.

The one native class, `Native::Future`, holds rfd's future, which is
`Send` and not `Clone`. Rust can move one to another thread and cannot
copy one, so no copy exists for a Ractor to receive, and the gem defines
no Marshal hook that would make one. A `Future` is therefore refused to
another Ractor, with `TypeError` on Ruby 4.0, which copies through
`initialize_copy`, and `Ractor::Error` on Ruby 4.1, which copies a typed
data object only through `_dump_data` and `_load_data`, as
`translation.md`'s row for a `Send` value without `Clone` has it.

A frozen `Future` is shareable, and another Ractor gets the object
itself, though rfd's future is `Send` and not `Sync`
(`src/backend.rs:65`, `DialogFutureType`): the gem holds it behind a
`Mutex`, which is `Sync` for what is `Send`, so a second
Ractor that calls `value` takes the lock only for a poll, and waits
beside the first ("Waiters").
`Native::Future` is magnus's
`frozen_shareable`: its two `Mutex`es, around rfd's future and around
its waiters' wakers, are `Sync` because what they hold is `Send`, and
the gem mutates a frozen one only under those locks, as
`arboard.md`'s "Ractors" reads Ruby's rule against mutating a
frozen-shareable object's data. Ruby's `Mutex` is the other thing that
would keep `Ractor.make_shareable` from making one, which "Futures"
says `freeze` drops.

`Init_` resolves magnus's lazy class lookup for each wrapped type, `Future`
and `NoClone`, on the main Ractor, so that Ractors which each make their
first object at once never race for it ([ferro-arboard's
design](../../../arboard/docs/contributors/design.md), "Ractors", has the hang). The test helper's
`ClassLookups.watch` fails a test in which magnus looks a class up, so a
wrapped type added later without the line fails the suite that wraps it.

On Windows, the Ractor tests run in a child Ruby, because Ruby 4.0.9's
Windows scheduler can hang when a Ractor starts a garbage collection
while the main Ractor has another thread asleep and its main thread
waits in `Ractor#value`. [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor
barrier on Windows", traces the bug, and the gem's README describes it
for users.

## Builds and dependencies

The extension depends on:

- rfd `=0.18.0` with `default-features = false` and `file-handle-inner`,
  its defaults and offered features forwarded through the gem's
  `[features]` table, as `cargo-features.md` describes;
- raw-window-handle 0.6.2, the version rfd depends on, to hand rfd a
  parent;
- objc2 0.6.5 and dispatch2 0.3.1 on macOS, rfd's dependencies, for the
  thread checks and the window lookup;
- magnus 0.9.4 with `bytes`, for a String's bytes whatever its encoding,
  and `rb-sys`, for `protect`, which adds no crate;
- rb-sys 0.9.130;
- embed-resource 3.0.12, an optional build dependency only
  `common-controls-v6` turns on.

The gem carries magnus 0.9.4 in `vendor/magnus_rfd`, patched to pass and read
Ruby 4.1's lengths at their width on Windows, and `extconf.rb` keeps
rb_sys's Makefile from passing, on Windows, environment variables whose
names differ only in case. Every Ferro gem carries the same change, for
the reasons in [`repository.md`](../../../../docs/contributors/design/repository.md), "Builds", and the
comments in `Cargo.toml` and `extconf.rb` say when each goes.
`extconf.rb` also reads Cargo's `--features` and `--no-default-features`
and hands them to rb_sys, refusing a bare `--features`, as
`cargo-features.md` describes.

With the workspace's release profile, Cargo keeps symbols and leaves out
debug information, so a backtrace from an installed gem lists the names
of Ferro's and rfd's functions.

## Tests

Dialogs wait for a person, so most tests drive what runs without one:
the builders, read back through rfd's `Debug` text; the values; and the
refusals. The tests that open a real dialog close it themselves, and run
in a child Ruby, so whatever they leave queued on the platform's event
loop dies with it, and a child still running after its time limit is
killed and fails the test.

- **Linux, the portal.** With D-Bus pointed at a socket that does not
  exist and a fake `zenity` first on `PATH`, rfd's code runs end to end:
  every file dialog call, the arguments rfd passes, canceling, a missing
  `zenity`, every set of buttons mapped to rfd's result, an async dialog
  that starts only when `value` runs, and other threads running while a
  dialog is open.
- **Linux, GTK.** A desktop test opens a real GTK dialog on the X
  display in a child Ruby, focuses it with `xdotool`, and presses
  Escape.
- **macOS.** A desktop test sends `-[NSApplication abortModal]` to the
  main thread through Fiddle while a panel is open there; the panel
  closes with `nil`, which proves the GVL was released. The AppKit
  parent tests make an `NSApplication` with the Prohibited activation
  policy and an `NSWindow` never ordered front, so no window, Dock icon,
  or menu bar appears, and only the refusal tests run a terminal call,
  each refusing before rfd opens anything. A test that the lookup's hop
  releases the GVL proves it by order, not by rate, so a loaded machine
  cannot fail it. A desktop test that needs a running app runs
  `-[NSApplication run]` on the main thread through Fiddle, which
  releases the GVL for the call, and calls Ruby back on the main thread
  from inside the loop through an Objective-C method whose body is a
  Fiddle closure. `-run` never returns, so the child writes its answer
  and exits from that closure.
- **Windows.** A desktop test shows each custom set and presses a button
  through window messages, and checks the labels and answers of the
  build it runs in, with `common-controls-v6` or without.
- **Futures.** A read that finishes only when the test says controls
  exactly when rfd's future finishes, so the interrupt tests can order
  everything around it. `BlockingSource` makes it: a FIFO where there is
  one, which blocks rfd's reader thread opening it until a writer comes,
  and on Windows, which has none, a named pipe made through Fiddle,
  whose read blocks until its server writes. The server closes its end
  once the reader has the bytes, which the reader takes as the end of the
  file; disconnecting the pipe fails the reader's next read instead.
- **Consumption.** A terminal method must find its dialog used up, so
  each test makes one first call that opens nothing
  (`where_no_dialog_opens` in `test/test_helper.rb`). On macOS the call
  runs on a Ruby thread with no running app, where the gem's refusal
  fires first. Under GTK it runs with no display, where GTK3's thread
  ends and GTK4 raises `Error`. Under the portal it runs with D-Bus
  pointed at nothing and no `zenity` on `PATH`, so rfd answers `nil` or
  Cancel at once. On Windows an async dialog starts nothing until it is
  polled. A sync call on Windows and under GTK3 shows a real dialog
  whatever the test arranges (GTK3 without a display waits forever), so
  those two builds run the same checks in `test/desktop`, which close
  the dialog (a window message on Windows, Escape under GTK3), and the
  core suite leaves them out there.
- **No display in the core suite.** GTK3's one thread starts the first
  time a dialog is asked for, and reads `DISPLAY` when it first runs
  (`src/backend/gtk3/utils.rs:24-34`), which may be after the test that
  started it has put `DISPLAY` back. Under Xvfb that thread then opened a
  real dialog while the process exited, and the process crashed. So a
  test process that is not a desktop run starts with `DISPLAY` and
  `WAYLAND_DISPLAY` removed (`test/test_helper.rb`), and the desktop
  tests keep theirs.

Fiddle is a bundled gem that the Gemfile names, so the test process
loads it for `BlockingSource` on Windows, and child processes, which run
outside Bundler, find it through `BUNDLED_PATHS` in `test/test_helper.rb`.

### What no test reaches

These paths have no automated test, because no test can answer or close
the dialog they show, and a change to them is checked by hand:

- macOS message dialogs, which rfd shows with
  `CFUserNotificationDisplayAlert` in another process, where no
  `abortModal` reaches;
- a macOS sheet's answer: a desktop test begins one, from inside a
  running app's event loop on a window never ordered front, and checks
  that `Future#value` there raises `ThreadError`, but nothing presses the
  sheet's buttons, so the answer it gives is checked by hand;
- Windows' file dialogs, and a Win32 parent placing any dialog;
- the XDG portal itself, which CI has no backend for, and an X11 parent
  placing the portal's dialog.

## What the gem does not bind

The gem binds every public item of rfd 0.18.0 that a system Ruby runs on
compiles, and defers nothing. rfd has no `#[doc(hidden)]` or
`#[deprecated]` item. rfd's public surface is what `src/lib.rs:133-148`
re-exports. No type it exports implements std's `Error`, so the
translation table's row for that trait gives the gem no methods to bind;
the two types that do, in the table below, are private to rfd.

| rfd 0.18.0 | Citation | Why |
|---|---|---|
| the backend traits | `src/backend.rs:28-96` | `pub` inside the private `backend` module, so no caller can name them |
| `Filter` | `src/file_dialog.rs:8-13` | `pub(crate)` |
| `oneshot`'s `Sender`, `Sender::send`, `Receiver`, `channel`, and `Canceled` | `src/oneshot.rs:10-111`, `src/lib.rs:138` | `pub` inside the private `oneshot` module, which rfd's async backends use to hand a result to a future. `Canceled` implements std's `Error` (`:119`), and has no counterpart for that reason |
| `ZenityError`, which implements std's `Error` | `src/backend/linux/zenity.rs:8-14` | `pub` inside the private `backend` module, which the Linux backend that runs `zenity` uses and no caller can name |
| `DialogFutureType` | `src/backend.rs:63-67` | `pub` inside the private `backend` module; the `impl Future` the async terminal methods answer is its public face, which Future binds |
| WebAssembly: `FileHandle` over a JavaScript `File`, async-only dialogs | `src/file_handle/web.rs`, `src/backend/wasm.rs` | Ruby does not run there |
| `Send` and `Sync` on the builders | `src/file_dialog.rs:32-35`, `src/message_dialog.rs:24-26` | translated: the extension is Ractor-safe |

From raw-window-handle 0.6.2, the gem binds every window and display
struct, since rfd's `set_parent` takes a parent of any kind
("Which kinds are sound"). raw-window-handle deprecates
`HasRawWindowHandle` and `HasRawDisplayHandle` (`src/lib.rs:79`,
`:226`); rfd takes the borrowed `HasWindowHandle` and
`HasDisplayHandle`, which the parent protocol translates.

rfd's seven features for optional dependencies are dropped, and every
other is built in or offered ("Backends and Cargo features").
