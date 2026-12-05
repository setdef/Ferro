<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-arboard

ferro-arboard binds arboard, the clipboard crate 1Password maintains, to
Ruby as `Ferro::Arboard`. arboard reads and writes text, HTML, images,
and file lists through NSPasteboard on macOS, X11 selections on Linux
(and Wayland's data-control protocol in a build that offers it), and the
Win32 clipboard on Windows. This document explains how the gem is built
and why, for the people who change it. The translation rules every gem
follows are in [`translation.md`](../../../../docs/contributors/design/translation.md); this document
records how ferro-arboard applies them, the cases they leave open, and
the traps in arboard and in Ruby that shape the code.

## Sources

The gem binds arboard 3.7.0, the version `gems/arboard/Cargo.lock` pins.
Its dependency line in `ext/ferro_arboard/Cargo.toml` is `=3.7.0`, because
the Ruby API mirrors exactly that release: moving to another is a
deliberate change of the binding, never a `cargo update`.

Every citation in this document is `file:line` at the version the lockfile
pins: arboard 3.7.0, cited from the crate root (`src/lib.rs`,
`src/common.rs`, `src/platform/...`); image 0.25.10 and clipboard-win
5.4.3, which arboard uses on Linux and Windows; wl-clipboard-rs 0.9.4,
arboard's Wayland client; and magnus 0.9.4 and rb-sys 0.9.130. Ruby's
source is cited at a tag, `v4.0.1` or `v4.0.9`, as each citation says.
`cargo metadata --format-version 1` in `gems/arboard` gives each crate's
`manifest_path`.

## Ruby above, Rust below

Ruby holds the public API. The extension defines one class,
`Ferro::Arboard::Clipboard`, which wraps arboard's `Clipboard` behind a
lock (see "The clipboard's lock"), its constructor, and one private method
per terminal operation of arboard's builders: `native_get_text`,
`native_set_image`, `native_clear`, and the rest. Each takes the settings
a Ruby builder collected, builds arboard's builder from them, and finishes
it. `Get`, `Set`, and `Clear` are plain Ruby objects that hold their
clipboard and their settings, and their terminal methods call the native
method.

This split gives every public method RDoc that RDoc can read, and RBS that
Steep checks against real code, and it keeps the Rust to what a reviewer
can audit line by line. The alternative, native builder objects holding a
reference to their clipboard, would keep more Rust and leave RDoc nothing
to read.

The private module `Ferro::Arboard::Native` holds the functions that
format arboard's `Debug` texts (see "Debug") and, in the repository's
build, the test-hook marker (see "Test hooks"). `PLATFORM` and `Native`
are private constants of `Ferro::Arboard`.

The native methods take every builder setting on every platform. A setting
the platform's arboard lacks, such as a Linux selection on Windows, raises
`ArgumentError` naming it, instead of being ignored. The Ruby builders
never send one; the check catches a direct call to a private method that
does.

## Platforms

arboard compiles its platform items behind `cfg` (`src/lib.rs:18-34`):
`LinuxClipboardKind`, `GetExtLinux`, `SetExtLinux`, and `ClearExtLinux`
for every Unix but macOS, Android, and Emscripten, so the BSDs as well as
Linux; `SetExtWindows` for Windows; and `SetExtApple` for macOS. Windows
and macOS have no `Get` or `Clear` extension. The extension reports the
platform it was built for as `PLATFORM`, `:linux`, `:macos`, or
`:windows`, by the same `cfg` (so `:linux` stands for every Unix that
arboard serves through X11 or Wayland). `linux.rb`, `apple.rb`, and
`windows.rb` each return before defining anything unless `PLATFORM`
matches, so `defined?` and `respond_to?` answer as the crate compiles.
Each platform's RBS is a separate file, listed in the gem's
`platform_sigs` in `tasks/ferro_gems.rb`.

On Linux, arboard built with `wayland-data-control` picks Wayland when
`WAYLAND_DISPLAY` is set and its data-control clipboard opens, and falls
back to X11 otherwise; built without it, arboard always uses X11
(`src/platform/linux/mod.rs:132-149`). The gem builds without it unless an
installer asks ("Dependencies and Cargo features"). Much of what follows
differs between the two.

## Builders

arboard's builders take `self` in their terminal methods
(`src/lib.rs:189-212`, `:227-263`, `:275`; `ClearExtLinux::clipboard`,
`src/platform/linux/mod.rs:452-456`), and their extension methods take
`self` and return `Self` (`src/platform/linux/mod.rs:383-408`). Ruby has
no moves, so an option such as `set.wait` records the setting and returns
the same `Set`.

A terminal method uses its builder up, as `translation.md`'s row for a
method that consumes `self` has it. Any later call on that builder, an
option or another terminal, raises `IOError`, as a closed `IO` does, with
a message made of the builder's class and the method that used it:
`Ferro::Arboard::Get consumed by Get#text`. Rust consumes the builder
whatever the call returns, so the mark is set as the call starts, and a
terminal method that raises uses its builder up too. The private module
`Builder` holds the mark, since the platform modules check it as well.

An argument of the wrong type is the one failure that uses nothing up:
Rust's compiler refuses the call, so no `Set` is consumed. Each terminal
method of `Set` first checks that the builder is unused, so a used one
raises `IOError` whatever the argument, then converts its arguments
(`Builder#implicit_string` and `#implicit_array`, which raise Ruby's own
`TypeError` text), and marks the builder used only after that. The failures that reach the crate (an
encoding error, a negative size's `RangeError`) happen after the mark, as
the crate's own errors do.

arboard derives no `Clone` for `Get`, `Set`, or `Clear` (`src/lib.rs:183`,
`:222`, `:268`), so `dup` and `clone` raise `TypeError`, as
`translation.md`'s row for a type with neither `Copy` nor `Clone` has it.
Ruby's copy would be a second builder over the same clipboard that no Rust
caller can make, with a copy of the record of what used the original up.

For the same reason another Ractor is refused a builder, as the translation
table's row for a value without `Clone` has it, even one over a frozen
clipboard, which another Ractor may share. Ruby 4.0 copies a plain object
with `clone`, which raises the `TypeError` of `initialize_copy`. Ruby
4.1 copies a plain object field by field, runs neither `initialize_copy`
nor a Marshal hook, and refuses only a typed data object with no hook, so
each builder holds a `Native::NoClone`, a typed data object that holds
nothing, and Ruby 4.1 refuses the builder with `Ractor::Error`
(`translation.md`, "Sending to another Ractor"; [ferro-url's
design](../../../url/docs/contributors/design.md), "Builders that borrow a Url", has the same marker).

There is no block form. A Rust builder ties nothing to a scope that a Ruby
block would need to end, because the gem opens nothing until the terminal
call (the next section), and `Clipboard` has no method that consumes it.
`Get.new`, `Set.new`, and `Clear.new` are private, as arboard's fields are
`pub(crate)`; `Clipboard#get`, `#set`, and `#clear_with` build them, and
each of `Clipboard`'s one-call methods (`get_text`, `set_image`, `clear`,
and the rest) builds a fresh one.

### The Windows clipboard opens at the terminal call

arboard opens the Windows clipboard when it builds its platform `Get`,
`Set`, or `Clear` (`src/platform/windows.rs:571-582`, `:665-672`,
`:888-890`) and holds it open until the builder is consumed. The borrow
checker ends that within the caller's scope. A Ruby builder that is never
finished lives until the garbage collector frees it, and an open clipboard
blocks every other program's copy and paste for that long. So the gem
builds arboard's builder only inside the native terminal method, and
arboard opens the clipboard there. That changes nothing observable on
Linux or macOS, where building a builder opens nothing. On Windows it is a
translation Ruby forces: opening at the terminal call keeps the clipboard
open no longer than Rust would.

The crate's failure to open surfaces at the same place in both. arboard
stores the opening's `Result` in the builder and returns it from the
terminal call (`windows.rs:567-573`, `:582`, `:588`, `:667`, `:675`), so
`ClipboardOccupied`, after the crate's retries, comes from the terminal
call whether the clipboard opened there or when the builder was made.

## Errors

`Ferro::Arboard::Error < StandardError` has one subclass per variant of
arboard's `Error` (`src/common.rs:14-53`). The native layer raises each
with the crate's `Display` text (`src/common.rs:55-65`), and each Ruby
class also defaults to that text when Ruby code raises it, so a class
copies arboard's message. `display_text_matches_the_ruby_defaults`, a Rust
test, pins each copy to the crate, so an arboard release that rewords one
fails it. `ConversionFailure`'s message keeps arboard's typo ("about the
be transferred"). `Unknown` takes the description, keeps it as
`description`, builds its message in the crate's format
(`src/common.rs:62`), and answers `deconstruct_keys` with that field by the
crate's name, as the translation table's named-field row has it.

arboard implements std's `Error` for `Error` with an empty body
(`src/common.rs:67`), so the trait's defaults answer. The gem binds it by
the translation table's row for std's `Error` on a type the crate
defines: `source` answers `nil`, since no variant holds an error;
`description` answers std's text, `description() is deprecated; use
Display`, and warns as a deprecated method does (`warn` with `uplevel: 1`
and `category: :deprecated`, std's note after the name); and `cause` is
Ruby's `Exception#cause`, which the gem leaves alone. The native layer
calls the methods on the crate's value for the variant (`error_std`), and
the base `Error`, which is no variant, answers as any variant does, since
the impl is the same for every one.

`Unknown { description }` has a field that shares its name with the
trait's `description`, which the table's row for a method and a field of
one name settles: the field keeps the name on the instance, and std's
method is the class method `Error.description(error)`, as Rust's
`Error::description(&error)` spells the call. The class method answers
for an instance of every variant, and no instance answers std's method
under that name, so `error.description` never means two things. The
alternative, an instance method on every variant but `Unknown`, lost
because the same call would answer the field on one variant and std's
text on the others.

arboard's `Error` is `#[non_exhaustive]` (`src/common.rs:19`). A variant a
later arboard adds raises the base `Error`, with its `Display` text, until
the gem gives it a class. arboard 3.7.0 has no such variant, so the
fallback arm in `class_and_message` cannot be reached or tested.

The gem raises built-in classes for breaches of Ruby's rules, as
`translation.md`'s error rule says: `TypeError` for an argument Rust's
type checker would refuse (a `Set#image` given anything but an
`ImageData`, an `ImageData` whose `width` or `height`, which arboard
holds as `usize`, is no Integer, a selection that is no
`LinuxClipboardKind`, a deadline that is no `Numeric`), `IOError` for a used builder, `EncodingError` for text
that is not UTF-8, and `RangeError` for a number arboard's `usize` or
Rust's `Instant` cannot hold.

## Panics

magnus turns a panic in a bound method into Ruby's `fatal`, which `rescue`
cannot catch (magnus `src/error.rs:295-299`, `src/method.rs:340-345`).
Every call into arboard runs under `catch_unwind` (`capture` in `lib.rs`),
inside the clipboard's lock, so a panic never poisons the lock, and a
panic raises the base `Ferro::Arboard::Error` with the message `arboard
panicked: <message>`. It raises no variant's class, because arboard never
returned one. A lock poisoned anyway is used as it is
(`PoisonError::into_inner`), since arboard's clipboard holds no invariant
a panic could break.

The gem leaves Rust's panic hook as it is, so Rust still prints its
`thread ... panicked at ...` line to standard error before Ruby raises.

## The image guard

arboard panics on some images, so the gem refuses those with arboard's
`ConversionFailure` before they reach it, as `translation.md`'s error rule
allows for an input the crate would panic on. What panics differs by
platform, so the guard does too, and the gem refuses nothing that arboard
accepts on the platform at hand: refusing such an input would not be
fidelity.

- **Linux.** arboard encodes a PNG (`src/platform/linux/mod.rs:38-46`)
  with each dimension cast `as u32`, and image's PNG encoder asserts the
  byte count against four bytes per pixel of those truncated sizes (image
  `src/codecs/png.rs:740-746`, `src/color.rs:284-288`).
  `png_encoder_takes` counts the same way, so a width or height of 2**32
  or more passes when its low 32 bits give the byte count, and is refused
  when they do not (a width of 2**32 itself counts as zero, so any bytes
  panic). An image with a zero width or height and no bytes passes the
  assertion, so it reaches arboard, which returns `ConversionFailure` for
  it before it writes anything (`linux/mod.rs:33-35`). The guard used to
  refuse it too, and on Wayland raised `ConversionFailure` where arboard
  raises `ClipboardNotSupported` for the Secondary selection before it
  encodes (`wayland.rs:210-220`).
- **Windows.** `set_image` runs the same PNG step
  (`src/platform/windows.rs:132-144`, `:724`), then `add_cf_dibv5` with the
  untruncated `usize` sizes (`:53-121`). Its `flip_v` allocates a row of
  `width * 4` bytes (`:273-274`), which a width of 2**32 or more makes a
  16 GiB request that aborts the process where it fails, and slices rows by
  `height` (`:276-287`), which panics for a buffer too short. So the guard
  also requires `dibv5_takes`: a width and a height below 2**32, and
  exactly `width * height * 4` bytes. The line is 2**32 because below it
  arboard writes the image it is given, and at or above it arboard writes a
  different image, panics, or may abort the process, which a Ruby process
  cannot rescue. The source alone does not settle it (wrapping,
  allocation), so each verdict is a run of arboard 3.7.0 alone on Windows,
  in a child process with a time limit, in release and debug builds. One
  row of a width of 2**32 + 2 with 8 bytes returns `Ok(())` and writes the
  2 by 1 image the PNG step sees, so the caller's image is lost without an
  error. Two rows of that width, and a height past 2**32, panic
  (`windows.rs:284`, and `flip_v`'s slices). A row of 2**34 + 2 or more
  makes `flip_v` allocate `width * 4` bytes before it loops, and whether
  that succeeds or aborts the process depends on the machine's memory. A guard that
  admitted the one row that is written would let that silent truncation
  through and leave the abort to the machine, so it refuses the whole
  range, and a width or height of 2**32 or more raises `ConversionFailure`.
  An image with a zero dimension and no bytes reaches arboard, which
  returns `ConversionFailure` once it has emptied the clipboard
  (`windows.rs:712-721`), when the encoder refuses the dimension.
- **macOS.** arboard unwraps `CGDataProviderCreateWithData`, which fails
  for an empty buffer (`src/platform/osx.rs:58-69`), and computes `4 *
  width` unchecked (`osx.rs:86`). `is_drawable_by_core_graphics` refuses
  an empty buffer and a size whose `width * 4 * height` overflows `usize`.
  arboard itself returns `ConversionFailure` for a buffer too short for
  its size, or a zero dimension, when `CGImageCreate` fails
  (`osx.rs:80-95`), and draws a longer buffer from its first `width *
  height * 4` bytes.

The two predicates are compiled for their platforms and, in tests,
everywhere, so their unit tests run on every system. Off macOS,
`refused_images_are_ones_arboards_png_encoder_panics_on` gives image's
encoder each refused shape and checks the assertion's text, and each shape
the guard lets through and checks that it does not panic, so an arboard or
image release that stops panicking fails it, and the guard can shrink with
it. That test is why image `=0.25.10`, with `png`, is a
dev-dependency off macOS: the version and feature arboard already pulls
there, which adds no crate to the lockfile.

On macOS only the predicates' unit tests pin the guard. Driving arboard
into a real panic through a real clipboard in the test process is not safe
there: such a test crashed CI's macOS runner with `SIGSEGV`, for a reason
not established. Both panics come from `image_from_pixels`
(`osx.rs:58-69`, `:86`), outside any autorelease pool. The guard and the
panic capture are both needed: without the guard, an empty buffer reaches
arboard's unwrap, and `capture` raises `arboard panicked: called
Option::unwrap() on a None value`.

`ImageData`'s fields reach the native layer as `usize`, so a negative or
too large dimension raises `RangeError` from magnus's conversion before
the guard runs.

## Values

### ImageData

arboard's `ImageData` is a struct with public fields
(`src/common.rs:126-131`), so it is `ImageData = Data.define(:width,
:height, :bytes)`, with the bytes as a binary String, as the translation
table's bytes row has it: `initialize` keeps a frozen binary String and
holds a frozen binary copy of any other String, whatever its encoding.
`initialize` also raises `TypeError` for a width or height that is no
Integer, and for bytes that are neither a String nor an object with `to_str`,
which it converts, as a Ruby method does for an argument of the wrong class
where it is given. Rust's compiler refuses the same at the struct's
construction, and Ruby has no earlier place to do it than `new`. So no image
holds a member of the wrong class, `with` and Marshal included, since both
go through `initialize`. A Float is refused as well, since Rust could not
give a `usize` a fraction, where a Ruby method that takes an Integer
accepts one with `to_int`: the translation table's public-field row says
only that the struct is a `Data` class, so this is the gem's decision.

`Data` freezes the image but not its members, so a String it held as
given would stay open to change, and `dup`, `clone`, `with`, and
`to_owned_img` would share it: a change through one image would reach
another. arboard's derived `Clone` and its `to_owned_img` give each image
bytes of its own (`src/common.rs:126`, `:141-149`), so no Rust copy can
change its original. The image therefore holds its bytes frozen, and
`Get#image` freezes the String the extension made, which is binary, so it
is not copied twice. A copy that shares a frozen String cannot be told from one that
owns a copy, and the image is deeply frozen and shareable. Copying in
`dup`, `clone`, and `with` instead would still leave each image's bytes
open to change in place, through the String `bytes` answers, where every
other member of a `Data` value is fixed. Marshal builds a `Data`
value without `initialize`, so private `marshal_dump` and `marshal_load`
send its copy through `initialize` too. They serve Marshal alone. An image
with Integer sizes is shareable, so another Ractor gets the object itself.
Ruby's master copies a `Data` value for another Ractor field by field and
never asks for the hooks (`ractor.c`, `courier_capture`), and a copy keeps
a frozen String frozen.

Its two methods that make bytes owned, `into_owned_bytes` and
`to_owned_img` (`src/common.rs:135-139`, `:141-149`), are bound by the
translation table's row for a method that only turns a borrowing type into
an owning one: `to_owned_img` answers the image itself. `into_owned_bytes`
answers a copy of the bytes that is not frozen, since Rust's returns bytes
the caller owns and may change, and Ruby raises `FrozenError` for a change
to the frozen ones.
The Rust method takes `self`, but a frozen, shareable value is not
consumed, so the image stays usable.

arboard derives only `Debug` and `Clone` for `ImageData`
(`src/common.rs:126`), so the class includes `ByIdentity`
(`internal/identity.rb`), which gives `==`, `eql?`, and `hash` back to Ruby's
identity: `Data`'s value equality would add what the crate lacks, and a
`dup` or `with` differs from its original. `ImageData` is the gem's one
`Data.define` class and its one custom `==`, `eql?`, and `hash`;
`LinuxClipboardKind` (`:105`, `Copy`, `Clone`, and `Debug`) is three
constants with no equality of its own.

### LinuxClipboardKind

A class with three frozen instances, `LinuxClipboardKind::Clipboard`,
`::Primary`, and `::Secondary`, named for the variants, so
`LinuxClipboardKind::Primary` reads as it does in Rust. `new` is private,
and `allocate` undefined, so no fourth can be made; Marshal would make one
through `allocate`, so private `_dump` and `_load` load a dumped kind as
the constant it was.
The builders read the variant's name privately, through
`LinuxClipboardKind.variant`, because arboard's enum has no method that
converts it, and a public one would add what the crate lacks. A
`selection` that is not one of the three raises `TypeError`, as Rust's
type checker would refuse it. arboard derives `Copy` for it
(`src/platform/linux/mod.rs:104`), so `dup` and `clone` answer the
instance itself, as the `Copy` row of the translation table has it, and
`clone(freeze: false)` raises `ArgumentError`. The enum has no fields,
so Rust code casts a selection to an integer with `as u8`, and `to_i`
answers what the native layer's cast gives, by the translation table's
fieldless-enum row; `linux_clipboard_kind_as_u8_counts_the_variants_from_zero`
pins the crate's order.

### Debug

Each type arboard gives `Debug` answers `debug` with that text exactly,
and `inspect` stays Ruby's, as `translation.md` has it. Rust formats the
text, so it cannot drift: `Native` rebuilds the crate's value from the
Ruby object and formats it with `{:?}`.

- Each `Error` variant's class, from arboard's hand-written `Debug`
  (`src/common.rs:69-90`): the variant's name, then its `Display` text in
  quotes, and `Unknown { .. }` for the struct variant. The text is the
  variant's, whatever message the instance carries. The base `Error` is no
  arboard variant (it carries a panic, or a variant a later arboard adds),
  so it has no `debug`.
- `ImageData`, from the derived `Debug` (`src/common.rs:126`): `ImageData
  { width: 1, height: 1, bytes: [255, 0, 0, 255] }`.
- `LinuxClipboardKind`, from the derived `Debug`
  (`src/platform/linux/mod.rs:104`): `Primary`.

`Clipboard`, `Get`, `Set`, and `Clear` have no `Debug` (`src/lib.rs:70`,
`:182-185`, `:221-224`, `:267-270`), so they have no `debug`.

## Text and paths

arboard takes text as `str`. magnus converts a Ruby String to UTF-8, and
raises `EncodingError` when it cannot.

`Set#html` takes two arguments, the HTML and the alternative text, because
arboard's `alt_text` is an `Option` parameter (`src/lib.rs:110-116`): pass
`nil` for none. A default argument would let Ruby culture override
fidelity.

`Set#file_list` takes Strings, or objects that answer `to_path`, which
`File.path` converts, as Ruby's file methods do. On Unix the path's bytes
pass to arboard unchanged; on Windows a path must be UTF-8.

`Get#file_list` returns Strings. On macOS and Linux arboard's paths come
from UTF-8 (`src/platform/osx.rs:251-278`,
`src/platform/linux/mod.rs:51-59`), so they convert exactly. On Windows
they come from UTF-16 (clipboard-win `src/raw.rs:603-638`), and Rust's
`PathBuf` keeps an unpaired surrogate, which no UTF-8 String can hold. The
gem converts with `to_string_lossy`, which writes U+FFFD in its place.
That is the String Ruby's `Dir` gives for such a name:
`rb_w32_conv_from_wchar` and `win32_direct_conv` call
`WideCharToMultiByte(CP_UTF8, 0, ...)` (Ruby v4.0.9
`win32/win32.c:2113-2125`, `:2193-2235`), which Microsoft documents as
replacing such a unit with U+FFFD when given no flags. Raising instead
would make a whole list unreadable for one name, and a binary String of
the raw units would be a path no Ruby method opens. The RDoc of
`Get#file_list` says so. Windows paths also come back with backslashes,
since arboard resolves each path it sets with `GetFinalPathNameByHandleW`
(`src/platform/windows.rs:923-952`).

## Deadlines

`SetExtLinux::wait_until` takes an `Instant`
(`src/platform/linux/mod.rs:336-344`). Following `translation.md`'s
`Instant` row, `wait_until(deadline)` takes any `Numeric` number of
seconds on the monotonic clock, the number
`Process.clock_gettime(Process::CLOCK_MONOTONIC)` answers, and anything
else raises `TypeError` naming `Numeric`. At the terminal call, `Set`
passes the seconds remaining, and the native layer adds them to
`Instant::now()`, or subtracts them for a deadline in the past
(`deadline` in `lib.rs`), as a Rust caller builds an `Instant` with
`Instant::now() + Duration` or `- Duration`. `wait_until` makes the same
subtraction at the call to check the deadline, so it raises where Rust
panics, when the `Instant` is built, and the builder stays as it was; the
terminal call checks again, as the clock has moved. With a deadline in the past,
the write waits for nothing, as with a past `Instant`. A NaN or infinite
deadline, either way, and one further ahead or behind than an `Instant`
reaches, raises `RangeError` with the text Rust panics with for it, since
Rust code could not build such an `Instant` without panicking:
`deadline_refusals_carry_the_panics_text` drives those panics
(`Duration::from_secs_f64`, `Instant + Duration`, `Instant - Duration`)
and checks that the texts match. A past deadline is the `Instant` that
far back, not `now`: treating every past deadline as `now` would accept
`-Infinity` and any deadline before the clock's range, which no Rust
caller can pass.

## The GVL and the clipboard's lock

### Which calls release the GVL

Every call into arboard releases Ruby's global VM lock, since each can
block, and the error rule (`translation.md`) runs no blocking work with
the GVL held:

- On every system, every read, since each waits for the program that owns
  the clipboard. X11 asks the owner for the data and polls for up to four
  seconds (`src/platform/linux/x11.rs:101`, `:371-378`), and
  wl-clipboard-rs reads a pipe the owner writes. On macOS a program can
  promise its data with an `NSPasteboardItem` data provider and supply it
  only when a reader asks, and arboard's read (`src/platform/osx.rs:135-153`,
  `:224-249`) waits for it. On Windows a program can set a format with
  delayed rendering, `SetClipboardData` with no data, and render it on
  `WM_RENDERFORMAT`, and `GetClipboardData` waits for it (arboard
  `src/platform/windows.rs:585-608`, clipboard-win 5.4.3
  `src/raw.rs:523-551`).
- On Linux, every write with `wait`, `wait_until`, or `wait_once`, which
  serves the clipboard until another program takes it (`x11.rs:281-296`;
  `src/platform/linux/wayland.rs:63-68`). arboard gives no way to end that
  wait, so the write runs on a thread of the gem's, and the calling thread
  waits for that thread with the GVL released, in a wait that an interrupt
  ends ("A write that waits"). On Wayland `wait_until` and `wait_once`
  return at once, so only `wait` blocks there.
- On every system, every other write and every clear. On X11 each sends
  the X server a request and flushes the connection (`x11.rs:233-241`,
  `:258-268`), and a write first takes the lock on the selection's data,
  which the thread that serves other programs holds while it answers one
  (`:615`).
  On Windows each opens the clipboard, which another program may hold, and
  arboard tries six times, five milliseconds apart (`windows.rs:536-561`).
  On macOS each goes through the pasteboard server, a separate process
  (`/usr/libexec/pboard`).
- On Linux, `Clipboard.new`, which connects to the X server and waits for
  its answers (`src/platform/linux/x11.rs:139-172`), over TCP for a remote
  display, which x11rb connects with no timeout (x11rb 0.13.2
  `src/rust_connection/stream.rs:165`). arboard's constructor cannot be
  cut short, so the unblocking function the gem gives Ruby for it does
  nothing, and an interrupt takes effect once it returns.
- On any platform, a call that finds another thread holding this
  `Clipboard`'s lock, which waits for it with the GVL released. On macOS
  and Windows, a call that finds a thread holding any `Clipboard`'s turn
  waits the same way ("The system's lock").

Only `Clipboard.new` on macOS and Windows keeps the GVL: on Windows it
opens nothing (`windows.rs:535-537`), and on macOS it takes the general
pasteboard object (`osx.rs:111-129`). `BLOCKS_ON_NEW`, in each platform
module of `lib.rs`, holds that choice.

A thread that retakes the GVL waits out a time slice for each other thread
that wants it, a cost Ruby's maintainers note for short calls (Ruby v4.0.9
`thread.c:1721-1723`). The gem once kept the GVL for writes and clears to
spare a busy program that cost, but a write or clear that waits on the X
server, on another program that holds the Windows clipboard, or on the
pasteboard server then stalled every Ruby thread for as long, which the
error rule does not allow.

How long a macOS or Windows read waits was measured, since the choice
rests on it. A probe owner, in a child process, offered plain text it
supplied only when asked, after sleeping 3, 20, or 70 seconds, and a Ruby
thread counted while `Clipboard#get_text` read it, with the GVL held as
the gem then held it. On macOS, an Apple silicon Mac in a GUI session, with
an `NSPasteboardItem` data provider, the read lasted 3.15, 20.15, and
70.13 seconds and returned the text: the pasteboard has no timeout. On
Windows 11, x64, with delayed rendering, it lasted 3.00, 20.00, and 30.01
seconds; after 30 seconds Windows gave up, and the read raised
`ContentNotAvailable`. The counting thread made no progress during any of
the reads. Both ran arboard 3.7.0, on Ruby 4.1.0-preview1 (macOS) and
RubyInstaller's head build of 4.1.0dev (Windows). So reads release the
GVL on every system. `test_a_read_that_waits_for_the_owner_lets_other_threads_run`
plays such an owner on macOS, through JavaScript for Automation, and on
Windows, through Fiddle, and checks that another thread runs while the read
waits.

### Running without the GVL

magnus 0.9.4 does not wrap `rb_thread_call_without_gvl`, so `gvl.rs` calls
rb-sys's binding directly, inside magnus's public `protect` (magnus
`src/rb_sys.rs:186-191`, `src/error.rs:452-513`, behind its `rb-sys`
feature). With no flags, Ruby runs pending interrupts before releasing the
GVL, proceeds even when the thread is marked as raising, and runs them
again after taking it back (Ruby v4.0.9 `thread.c:319-343`, `:1636-1638`).
An interrupt that raises jumps out with `longjmp`; `protect` catches the
jump and returns it as an `Err`, which magnus raises again once the
method's Rust values are dropped. The jump skips only the closure
`protect` runs, which holds raw pointers, as magnus's `thread_check_ints`
does (`src/thread.rs:404-410`).

Arguments become Rust values before the GVL is released and results become
Ruby values after it is taken back, so the work never touches a Ruby
object. The work catches every panic in it, since a panic cannot unwind
out of the `extern "C"` function Ruby calls. An interrupt that arrives
after arboard returned discards arboard's value, as Ruby's IO does with
what it read (`rb_thread_io_blocking_call`, `thread.c:1986-1999`).

The work always runs with the GVL released, never held. Ruby's maintainers
recommend `rb_thread_call_without_gvl2` for work whose result an interrupt
should not discard (`thread.c:1685-1699`), and the gem does not use it, on
purpose: it skips the work whenever any interrupt is pending
(`thread.c:320-327`), and an interrupt Ruby holds back stays pending. Ruby
calls a user-defined `Exception#backtrace` with the thread marked as
raising (`eval.c:542-543`, `error.c:1929`), and a thread so marked runs no
interrupts (`thread.c:2625`), so a call made there would be skipped every
time. A caller left with skipped work can only run it with the GVL held,
stalling every Ruby thread for as long as arboard takes, or refuse it with
an error arboard never returned.

`gvl::RELEASES` counts each run without the GVL, and the private
`Clipboard#native_gvl_releases` reads it, both only in a build with test
hooks (see "Test hooks"). The tests count releases rather than time a
thread that spins meanwhile, because a released lock does not promise that
another thread runs: from Ruby 4.0.6 on, a thread back from a short
blocking region takes the GVL straight back when the thread it woke has
not started yet (Ruby v4.0.9 `thread_pthread.c:846-867`, `:1055-1066`).
Ruby 4.0.1 lacks that hint, so a spinner test that passes there can fail
on later Rubies. A call that waits a second or more is the exception: a
test that makes a read or `Clipboard.new` wait that long, on an owner that
supplies its data late or an X server that does not answer, has another
thread note the time every hundredth of a second and looks for a note
from the middle of the wait, which no thread can make while the GVL is
held. That shows what a release count cannot, that another thread ran. It
asks for one note rather than comparing how far a thread counted with an
idle stretch, since a loaded machine gives a thread less of the processor
during the wait than it did idle.

### The clipboard's lock

arboard's methods take `&mut self`, and any Ruby thread, or any Ractor
given a frozen clipboard, may call them, so `Clipboard` wraps arboard's
clipboard in `lock::Lock`, which gives one caller at a time a turn. On
Linux a turn can last long, since a write that waits holds it until
another program takes the clipboard, so a thread waiting its turn must be
interruptible. `std::sync::Mutex::lock` cannot be cut short, so the turn
is a busy flag under a `Mutex` with a `Condvar`. Every call waits for its
turn with the GVL released, so it never stalls the VM; `try_lock` is only
the tests' way to hold the lock or look at it.

The lock's `Waiter` is the unblocking function the gem passes to
`rb_thread_call_without_gvl`: it sets a flag under the lock's mutex and
wakes every waiter, and the waiter gives up its wait. So `Thread#raise`,
`Thread#kill`, Ctrl-C, and process exit (`rb_thread_terminate_all`,
`thread.c:400-417`) end a wait for the lock, and an interrupt that raises
nothing, such as `Thread#wakeup` or a trap that returns, lets it wait
again. Ruby calls the function from another thread, perhaps another
Ractor's, under the waiting thread's interrupt lock (`thread.c:353-383`),
and never from a signal handler, since the call does not pass
`RB_NOGVL_UBF_ASYNC_SAFE` (`thread_pthread.c:2684-2686`). It touches only
std's `Mutex` and `Condvar`, so the extension stays Ractor-safe. Waiters
woken together are not served in FIFO order, as with std's `Mutex`.

The lock is never a source of errors: a busy clipboard makes a caller
wait, as Ruby's `Mutex` makes a second thread wait, and never raises
`ClipboardOccupied`, which arboard returns only for the native clipboard.

On Linux each `Clipboard` has a lock, and two `Clipboard`s share none, so
their calls run at once, with the GVL released. Each has an X11 connection
there, and a probe of two to eight threads, each with a `Clipboard`,
calling `set_text` and `get_text` in a loop, ran clean under X11 and
Wayland. On macOS and Windows every `Clipboard`'s lock shares its turns
with the others'.

### The system's lock

arboard asserts that its `Clipboard` is `Send` and `Sync`
(`src/lib.rs:510-516`), and on macOS and Windows two threads that each call
arboard through a `Clipboard` crash the process. This Rust program, with no
Ruby in it, starts threads that each open an arboard 3.7.0 `Clipboard` and
call `set_text` and `get_text` 200 times. `repro 2` runs two threads, and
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

On macOS, with 2, 4, and 8 threads, three runs each, all nine died, eight
with a segmentation fault and one with an abort, after `NSPasteboard`
errors (`CFPasteboardGetItemCount returns error: -6`, and
`-[NSPasteboard _setData:forType:index:usesPboardTypes:] returns false`)
and Rust's `Rust cannot catch foreign exceptions, aborting`. On Windows,
every one of the nine runs died too, and a second pair of runs with 2
and 8 threads each ended with status `0xC0000374`, Windows' report of a
corrupted heap. With one `std::sync::Mutex` around each pair of calls,
eight threads finished clean three times on each system. So the fault is
arboard's or the platform's, and the gem's GVL release, its lock, and Ruby's
threads are not its cause. The gem cannot make arboard safe, and cannot
tell which of the two is at fault, so it keeps the calls apart, as `translation.md`'s
"Sending to another Ractor" has a gem do where a crate's `Sync` is a
promise its platform does not keep.

A lock for each `Clipboard` would not help, since the crashes come from
calls on separate ones. So on macOS and Windows every `Clipboard`'s
lock takes its turns from one `Gate` in the process (`lock.rs`,
`SYSTEM_GATE` in `lib.rs`), and one call at a time reaches the system's
clipboard, from any thread or Ractor, whichever `Clipboard` it comes
through. A call that finds the turn taken waits for it with the GVL
released, and an interrupt ends the wait, as for one `Clipboard`'s lock.
The gate is part of that lock, not a second lock beside it, so a call has
one flag to wait on, one `Waiter`, and one unblocking function, and each
`Clipboard` still guards its own value.

A call that holds the turn blocks every other call in the process while
it runs. On Windows a read can wait up to 30 seconds for a program that
renders its data only when asked, and on macOS as long as a program that
promised its data takes to supply it, so another thread's call on a
different `Clipboard` waits as long ("Which calls release the GVL"). That
is the price of keeping calls apart where arboard cannot stand them
together, and `Clipboard`'s RDoc says calls take turns.

`Clipboard.new` and dropping a `Clipboard` take no turn. The eight-thread
runs that stayed clean made and dropped their clipboards outside the
`Mutex`, while other threads called, and on Windows arboard's `Clipboard`
holds nothing (`windows.rs:535-537`). `Clipboard.new` keeps the GVL on
both systems, which a wait for the turn would stall for every thread
("Which calls release the GVL"), so a lock for it would cost more than
the runs showed a need for. Linux has no gate: its runs were clean, and a
`wait` that serves a selection for as long as it takes would stall every
other `Clipboard` in the process.

Ractors that each open a `Clipboard` reach arboard together too, since
each Ractor has a GVL of its own, and take the same turns. The desktop
tests in `test_system_lock.rb` run four threads, and four Ractors, each
with a `Clipboard`, through 100 writes and reads in a child process, so a
crash fails the test and leaves the suite running. Without the gate, on
Windows each child ended with `SIGSEGV`; on macOS the Ractors' child
aborted, and the threads' child printed `NSPasteboard` errors and raised
`Error::Unknown` (`NSPasteboard#writeObjects: returned false`) from a
write. With it, both pass on both systems. The gate's Rust test
(`lock.rs`) shows that two locks sharing one take turns among them, and
that a lock with a gate of its own does not.

### A write that waits

A write with `wait`, `wait_until`, or `wait_once` serves the clipboard
until another program takes it, and arboard has no call that ends the
wait. Run on the calling thread, it held that thread until then:
`Thread#raise`, `Thread#kill`, `Timeout`, and Ctrl-C took effect only
when the call returned. A Ruby process could not exit either, since
Ruby's exit kills every other thread and then waits for each to finish
(`rb_thread_terminate_all`, `thread.c:484-493`). Run on X11 and on
Wayland (a build with `wayland-data-control`), a script whose main
thread ended while another thread waited in `set.wait.text` ran until a
30-second timeout killed it, and so did one that sent that thread
`Thread#kill` first; each exited once another program replaced the
clipboard, and at once with `exit!`. A Rust program whose `main` returns
ends its waiting threads with it.

So the gem runs such a write on a thread of its own (`wait_thread.rs`).
The calling thread waits for its turn with the clipboard, as every call
does, and an interrupt there ends the call before the write starts. With
the turn, it starts the thread, hands it the turn and the write, and
waits for the thread's outcome with the GVL released. Ruby's unblocking
function for the call wakes either wait: it sets the waiter's flag, which
both waits read, each under its own mutex, and takes each mutex before it
notifies that wait's condition variable, so a wait that read the flag
just before it was set is asleep by then and wakes. An interrupt that
raises ends the Ruby call; one that raises nothing, such as
`Thread#wakeup`, waits again for the same thread, which runs on. When the
process exits, Ruby kills the waiting thread through the same function,
and the thread of the gem's ends with the process, as a Rust program's
does.

The thread keeps the turn until arboard returns, then gives it back, and
only then leaves the outcome for the caller, so a caller that waited to
the end finds the clipboard free. arboard's wait holds `&mut Clipboard`,
which a Rust program cannot lend to a second call before the wait
returns, so the gem gives no other call the clipboard either: a call on
the same `Clipboard` after an interrupt waits for its turn, and an
interrupt ends that wait too. Ending the thread from outside instead
would stop native code at an arbitrary point, which is unsound, and
returning early while arboard went on would lend the clipboard twice.
Ending the Ruby call early tells the caller nothing untrue about the
write: arboard already serves a selection from its own thread after a
write without `wait`, and here the contents stay served until another
program takes the clipboard or the process exits.

The lock is in an `Arc`, and the turn the thread holds (`lock::Held`)
owns a reference to it, so the thread can keep the clipboard after the
Ruby call has ended and Ruby has freed the `Clipboard`. The write takes
only Rust values (the text, the bytes, the paths, and the options), and
the outcome becomes a Ruby value on the calling thread once it has the
GVL back. A panic in the write is caught on the thread, as any call's is,
and raises `Ferro::Arboard::Error` in the caller; the turn ends as the
panic unwinds past it. The thread gets the write over a channel only once
it has started, so if no thread can start, the write runs on the calling
thread, as it did before the gem had such a thread, and an interrupt then
takes effect when it returns.

The exit's wait for clipboards dropping on threads of their own ("A
clipboard's lifetime") counts only drops that have begun. A clipboard
whose write still waits has not dropped, since the thread holds it, so
the exit does not wait for it, and its contents go with the process, as
they go with a Rust program's. A thread whose wait ends while the process
exits may begin a drop, which the exit then waits for, up to arboard's
100 ms. A child that `fork` makes while such a thread holds a turn has
no thread, and the turn stays taken there, as any turn a thread held at
the fork stays taken; a forked child cannot use the clipboard on Linux or
macOS anyway ("A clipboard's lifetime").

Other calls stay on the calling thread. Each ends on its own, within the
limits "Which calls release the GVL" gives, and a thread for each would
cost a thread start per call for no gain.

### What no interrupt can stop

arboard cannot cancel a call in progress. Once arboard runs a call other
than a write that waits, `Thread#raise`, `Thread#kill`, and Ctrl-C take
effect when the call returns, and process exit waits for it, since Ruby
kills the other threads and then waits for each to finish
(`thread.c:484-493`). Each such call ends on its own: a read within the
owner's time, which on macOS has no limit, and `Clipboard.new` once the
X server answers.

Dropping the last clipboard on X11 blocks for up to 100 ms, while arboard
offers the contents to a clipboard manager, and then for a thread join
(`x11.rs:788-801`, `:1105-1135`). Ruby frees a clipboard during a GC
sweep, and a free function cannot release the GVL, so on Linux the
clipboard drops on a thread of its own ("A clipboard's lifetime").

## Ractors

arboard's `Clipboard` is `Send` and `Sync` (`src/lib.rs:510-516`, a test
asserting it; `src/platform/osx.rs:105-106`), and the gem's wrapper adds a
lock, so the class is magnus's `frozen_shareable`, and
`Ractor.make_shareable(clipboard)` works. The extension calls
`rb_ext_ractor_safe(true)` in `Init_`, which magnus does not wrap; its
`SAFETY` comment covers Ruby's checklist (Ruby v4.0.1
`doc/extension.rdoc:2207-2286`). Without it, every call from a non-main
Ractor raises `Ractor::UnsafeError`.

Ruby's extension guide says not to mutate a frozen-shareable object's
wrapped data (`extension.rdoc:2278-2280`). The gem reads that rule as a
guard against unsynchronized mutation, and mutates a frozen clipboard
under its lock, which `Send + Sync` makes sound. That is a reading of the
rule, not what it literally says.

An unfrozen `Clipboard` is refused to another Ractor, as
`translation.md`'s row for a `Send` value without `Clone` has it: a Rust
caller can move a clipboard to another thread but cannot copy one, so no
copy exists for a Marshal hook to give, and a hook that opened a second
clipboard would invent behavior. Ruby 4.0 refuses it with `TypeError`,
since the class has no allocator; Ruby 4.1 copies a typed data object only
through `_dump_data` and `_load_data` and moves none (Ruby v4.1.0-preview1
`ractor.c`, `courier_hook_of` and `courier_capture`), so it refuses with
`Ractor::Error`. A frozen clipboard crosses as itself.

`Init_` resolves magnus's lazy class lookup for each wrapped type, `Clipboard`
and `NoClone`, on the main Ractor. It is a `OnceLock`: two Ractors wrapping
their first object at once would race to fill it, and the loser would
block, holding its Ractor's GVL, while the winner looks the class up with
`Module#const_get`, which allocates and may wait at a GC barrier for that
same Ractor. A Ruby 4.0.10 process with four Ractors that each made a
`Clipboard` and called `get_text` hung that way about once in several hundred runs,
each Ractor's first `Get` being the first `NoClone`; the threads at the
hang were two waiting in the `OnceLock`, one waiting at the barrier inside
the winner's `const_get`, and one that had started the barrier. A wrapped
type added later needs the same line, which `test_class_lookups.rb`
checks for each type that needs no clipboard to make, and which the test
helper's `ClassLookups.watch` checks for the rest wherever a test wraps one.

## A clipboard's lifetime

arboard's documentation says every clipboard must be dropped before the
program exits (`src/lib.rs:38-43`). Ruby frees each wrapped object at a
normal exit, calling the free function of every typed data object (Ruby
v4.0.1 `gc.c:338-350`), so a clipboard is dropped then, or earlier, when
the garbage collector frees it. `exit!` and a crash skip it. `Clipboard`'s
RDoc says so, since this is arboard's contract in Ruby's terms.

On Linux the program that last set the clipboard owns its contents, so
they live only as long as a clipboard in that process stays open. On X11,
when the last clipboard drops, arboard offers the contents to a clipboard
manager and waits at most 100 ms (`x11.rs:788-801`, `:1106-1135`), so the
handover can fail.

That wait, and the join of arboard's server thread after it, would hold
the GVL in the free function, so on Linux `BackgroundDrop`
(`background_drop.rs`) moves arboard's whole clipboard to a thread of its
own and drops it there. The thread owns the contents until arboard's drop
ends, so they stay served until the manager has them, as they do when
arboard drops in place. If no thread can start, the clipboard drops in the
free function, as it did before. At a normal exit Ruby frees every
clipboard and then destroys its VM, and a process that ended there would
end a drop still running, so the contents would never reach the manager.
So `Init_` registers a function with `ruby_vm_at_exit`, which Ruby calls
from `ruby_vm_destruct` after it has freed every object (Ruby v4.0.9
`eval.c:268-276`, `vm.c:3417`), and that function waits for every drop
still running. A count under a `Mutex` with a `Condvar` tracks them, not
join handles, so a long-running program keeps nothing for each drop. A
child that `fork` made inherits the count but not the threads, so the
function waits only in the process that loaded the extension. Only Linux
drops this way: on Windows arboard's clipboard holds nothing
(`windows.rs:535-537`), and on macOS dropping it releases the pasteboard
object. `test_dropping_the_last_clipboard_waits_for_the_manager_off_the_collector`
and `test_contents_reach_a_clipboard_manager_when_the_program_exits` play
a clipboard manager through Xlib to show both halves. `SetExtLinux#wait` serves the contents until another
program takes them, and arboard's `examples/daemonize.rs` runs it in a
separate process so the contents outlive the program; `SetExtLinux#wait`'s
RDoc shows the Ruby form.

A child that `fork` makes must not use the clipboard, on Linux or macOS.
Windows has no `fork`. On Linux, arboard keeps one X11 connection and the
thread that serves it per process, and a forked child shares the
connection without the thread. On macOS, the child hangs or crashes in
arboard itself. A Rust program on arboard 3.7.0 alone, with no Ruby, had
one thread loop `get_text` while the main thread forked 60 children that
each called `Clipboard::new().get_text()`: 2 children hung and 58
finished. With no thread calling, every child crashed, with signal 6, or
with signal 11 when `OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES` was set.
CoreFoundation prints "The process has forked and you cannot use this
CoreFoundation functionality safely. You MUST exec()". Apple's `fork(2)`
says the same, under CAVEATS: "All APIs, including global data symbols, in
any framework or library should be assumed to be unsafe after a fork()
unless explicitly documented to be safe or async-signal safe. If you need
to use these frameworks in the child process, you must exec." So on macOS
a child must call `exec` before it uses the clipboard.

The gem adds no code for it. Through the gem, with another thread inside
a call, 14 to 27 of 100 forked children hung in `Clipboard.new.get_text`,
and with no thread calling, none of 100 did. The Rust program
hangs without the gem's lock, so the lock is not needed to explain a
hang. The gem's hung children wait in `pthread_cond_wait`, which the
gem's turn and a wait inside CoreFoundation both show, and the frames above
it could not be read. A fix that freed the
system's turn in the child and made the value lock aware of the fork
would make one step of something macOS does not support less likely to
hang, while arboard, AppKit, and CoreFoundation stay unsafe in the child.
`Clipboard`'s RDoc tells a caller to `exec`, as it tells one not to fork
on Linux.

## Dependencies and Cargo features

arboard 3.7.0 declares six features (`Cargo.toml:32-45`, with
`wl-clipboard-rs` an optional dependency): `image-data` (the default),
`core-graphics`, `image`, `windows-sys`, `wayland-data-control`, and
`wl-clipboard-rs`. [`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md) sorts them.
`wl-clipboard-rs` is dropped: it only turns on the dependency of that
name, and no arboard code is gated on it, only on `wayland-data-control`,
which implies it (`src/platform/linux/mod.rs:8`, `:22`, `:127-133`). A
build with it alone compiles a crate nothing calls, so an installer's
`--features=wl-clipboard-rs` meets Cargo's refusal, and a build with
`wayland-data-control` has it.
`image-data`, arboard's one default, adds `ImageData` and the image
methods and implies `core-graphics`, `image`, and `windows-sys`. Ruby
reaches each and none excludes another, so it is built in, on arboard's
dependency line, which takes `default-features = false` so that
`--no-default-features` cannot remove it.

`wayland-data-control` adds the Wayland clipboard and implies
`wl-clipboard-rs`. It is offered, because it changes which clipboard a
Ruby caller reaches on a Wayland session: arboard leaves it off, so
`gem install` gives what a Rust program depending on arboard gets, a
clipboard that is always X11's, which a Wayland desktop serves through
XWayland. The gem's `[features]` table forwards it
(`wayland-data-control = ["arboard/wayland-data-control"]`), and an
installer builds it with `--features=wayland-data-control`, which
`extconf.rb` hands to Cargo as rfd's does. `Ferro::Arboard::FEATURES`
names it when built. The feature needs no system library, since
wl-clipboard-rs's client is pure Rust (wayland-backend's default leaves
`wayland-sys` without its `client` feature, so its build script links
nothing, wayland-sys 0.31.11 `build.rs:4-12`), so the option set costs
CI a job but no package. The feature changes nothing on macOS and
Windows, whose arboard code never reaches it, and the gem accepts it
there as Cargo does. `FEATURES` leaves out `test-hooks`, which sits in the
same table but is no option an app chooses ("Test hooks"); a Rust test
checks that `FEATURES` names every other feature in the table.

Beside arboard, the extension depends on magnus 0.9.4, with `bytes` (its
safe way to copy a String's bytes) and `rb-sys` (its public `protect`,
which "Running without the GVL" uses; the feature adds no crate, since
magnus depends on rb-sys already), and on rb-sys 0.9.130. The gem
carries magnus patched in `vendor/magnus_arboard` for Ruby 4.1 on
Windows, as every gem does ([`repository.md`](../../../../docs/contributors/design/repository.md),
"Builds"), and its `extconf.rb` keeps rb_sys from handing rb-sys's build
script an empty `CPPFLAGS` there, as its comment explains.

### Test hooks

The tests read one value inside the native layer, the release count. A gem
adds nothing its crate lacks, so the count and
`Clipboard#native_gvl_releases` exist only in a build with the empty
`test-hooks` feature, which `extconf.rb` turns on for
`--enable-test-hooks` and only the repository's compile task passes (the
`bind-crate` skill, "Test hooks"). It is no option an app chooses. A build
with the hook defines `Native::TEST_HOOKS`; `tasks/ferro_gems.rb` gives
arboard `test_hooks: true`, so the packaging check compiles the extension
again from the package, and its smoke script aborts if the marker is
there. The hook is a private method of `Clipboard`, which the tests reach
with `__send__`, so it needs no signature in `sig/`.

## Tests

Tests run against the real crate and the real clipboard. The core tests in
`test/` open no clipboard; the desktop tests in `test/desktop/` do, and
`test_helper.rb` saves the clipboard's text before a desktop run and puts
it back after (anything other than text is lost). `test_clipboard.rb`
ports arboard's tests (`src/lib.rs:282-516`), `test_linux.rb` its Linux
selection and `wait` tests and its `daemonize` example, `test_text.rb` its
`test_decoding_uri_list` (`src/platform/linux/mod.rs:465-483`), through
a real clipboard on every system, and the Rust tests
in `lib.rs`, `gvl.rs`, `lock.rs`, and `wait_thread.rs` cover what Ruby
cannot reach: the predicates, panic capture, the deadline, the `Debug`
texts, the messages, the GVL loop, and the hand-off of a turn to a write's
thread. `test_waiting_write.rb` runs each case of "A write that waits" in
a child Ruby, which it kills after a bounded wait, so a child that cannot
exit fails its test instead of hanging the suite.

Each history exclusion leaves a mark that only another program reads,
so its tests read it as one would. On X11 a child process asks the
selection for `TARGETS` and for `x-kde-passwordManagerHint` through Xlib,
with Fiddle; the display tools CI installs already bring libX11. On
Windows the test opens the clipboard with Fiddle and reads each
registered format. Through Wayland's protocol it runs `wl-paste`, from
wl-clipboard, which CI's display-server step installs, and `bin/linux-env`
with it, for this alone: reading the types a data-control source offers
needs a data-control client, and writing `zwlr_data_control` by hand
through Fiddle and libwayland would be far more code than the test. No gem
needs wl-clipboard to build or run.

The packaging check's smoke script proves the extension loads and runs
arboard's code by formatting `Debug` texts through `Native`, because a
`Clipboard` would open the desktop of whoever runs the check, which only
the desktop tests may do.

Several things arboard and Ruby do shape the tests, and a change that
ignores one makes a test flaky.

### A write right after a clear, on X11

`Clipboard#clear` gives up the selection (`x11.rs:233-242`). The X server
answers with a SelectionClear event, and arboard's server thread handles
it whenever it reaches it, by dropping the process's data for that
selection, without checking whether a later write replaced the data
(`x11.rs:835-857`). A write right after the clear, from any clipboard in
the process, sets the data and takes the selection back
(`x11.rs:258-268`); when the late event arrives, the process owns the
selection with nothing to serve, and a read raises `ContentNotAvailable`
(`x11.rs:305-318`). A child process that takes a selection this process
owns sends the same event. The race is arboard's, present in 3.7.0, and
fixing it belongs in that handler. `Clipboard#clear`'s RDoc describes it.

So no test clears and then writes, and `ClipboardSuite#teardown` settles
X11's events after each desktop test (`X11Events` in `test_helper.rb`).
X11 delivers one connection's events in order. The suite writes the
Clipboard selection and reads it back, which asks the X server who owns it
(`x11.rs:452-463`), and then has a helper process read it. The server
passes that read to this process as a SelectionRequest, after every
earlier event, and the helper has its answer only once the server thread
has handled the request (`x11.rs:600-719`), and with it every event
before. The helper is one Ruby process for the whole suite, so the wait is
a few round trips per test.

### Contents after the last clipboard, on X11

arboard's round-trip test drops its only clipboard and waits for a
clipboard manager. On X11 that tests the manager, not arboard: a manager
that has not fetched the contents within arboard's 100 ms has nothing.
What arboard guarantees on X11 is that the contents outlive a dropped
clipboard while another clipboard in the process stays open, since they
share one X11 server thread, so
`test_text_round_trips_and_outlives_its_clipboard` keeps one open there.
CI starts no clipboard manager: one that misses the handover, or refills a
cleared clipboard, fails tests for reasons that are not arboard's.

### Wayland

What follows holds for a build with `wayland-data-control`, on a Wayland
session. Without the feature arboard speaks X11 whatever the session, so
the default build's tests on a Wayland session assert the X11 behavior:
the Secondary selection works, and the HTML written without alt text reads
back as no text. The tests take the build from `Ferro::Arboard::FEATURES`
and the session from `WAYLAND_DISPLAY` (`ClipboardSuite.wayland?`).

On Wayland the Secondary selection raises `ClipboardNotSupported`
(`src/platform/linux/wayland.rs:30-54`), and so does Primary on a
compositor without version 2 of the data-control protocol. A text read
after `set_html(html, nil)` returns the HTML, because wl-clipboard-rs
reads any `text/*` type as text (wl-clipboard-rs `src/paste.rs:441-443`,
`src/utils.rs:33-39`); arboard's test expects no text, and the ported test
and `Set#html`'s RDoc say what Wayland does. `wait_once` returns at once
on Wayland: arboard copies in the background unless it waits forever
(`wayland.rs:63-68`), and wl-clipboard-rs serves the one request from a
separate thread (`src/copy.rs:1043-1050`), so the `wait_once` test runs on
X11 only. A read from the same process is served without a request
(`x11.rs:307-308`), so that test reads from a subprocess.

Through Wayland a write can return before the compositor has the new
selection. wl-clipboard-rs reports the write done once a thread of its
own has queued `set_selection` (wl-clipboard-rs `src/copy.rs:953-957`,
`:1050-1061`), and the request leaves the connection's buffer only when
that thread first dispatches (`src/copy.rs:567-570`). A read opens a
connection of its own (`src/paste.rs:381-392`), so a read the compositor
handles first sees the selection from before the write: it raises
`ContentNotAvailable` or returns the earlier contents. Under sway, with
the desktop tests looping on a loaded machine, about one iteration in a
hundred failed so (#296). So `WaylandWrites` in `test_helper.rb` waits,
after each native write under Wayland, until the threads the write
started have dispatched. The gem cannot do that wait for its callers
without adding what the crate lacks, so `Clipboard`'s RDoc ("Platform
behavior") and the README tell a caller to keep what it wrote instead of
reading it back.

Each build's tests run against the real clipboard under both display
protocols. CI's first Linux pass runs the default build under Xvfb. Its
second pass runs the gem's tests under sway's headless compositor twice.
The default build runs with `WAYLAND_DISPLAY` set and with `DISPLAY` set
to an Xwayland server of its own, so that a build that wrongly took
Wayland would fail, since it would raise `ClipboardNotSupported` for the
Secondary selection the default build serves. The `wayland-data-control`
build runs with `DISPLAY` unset, so arboard cannot fall back to X11. The
`options` job runs that build under Xvfb, where `WAYLAND_DISPLAY` is
unset and arboard takes X11. weston lacks the data-control protocols.

### Ruby 4.0's Ractor barrier on Windows

`test_ractor.rb` runs each script in a child process on Windows, and in
the test process elsewhere, because of a bug in Ruby 4.0's Windows VM
barrier, which a GC inside a Ractor starts.
`rb_ractor_sched_barrier_start` (Ruby v4.0.9 `thread_win32.c:932-963`)
waits until every Ractor counts as blocking, and a Ractor counts as
blocking only when all its threads are in blocking regions
(`ractor.c:781-790`, called from `thread.c:1535`). `Ractor#value` waits in
`rb_nogvl` (`ractor_sync.c:950-960`), so the main thread counts, but
`sleep` and `Queue#pop` wait through `native_sleep`'s
`THREAD_BLOCKING_BEGIN` (`thread_win32.c:341-370`, `thread.c:170-178`),
which does not. The barrier interrupts the main Ractor's running thread
once (`ractor.c:813-828`), and that thread sleeps in `rb_nogvl`, which a
barrier interrupt does not wake, so the main Ractor joins only when one of
its threads next takes the VM lock. POSIX counts running threads instead
(`thread_pthread.c:1439-1444`). A sleeping thread, then `Ractor.new {
GC.start }.value`, hangs on Windows with no gem loaded. Minitest's
executor threads and the test watchdog keep threads asleep in the test
process; a child process has only its main thread. Ruby replaced the
Windows scheduler with the POSIX one in commit 90e729c9bc, first released
in 4.1.0-preview1. The gem's README warns Windows users on Ruby 4.0. The
other gems' `test_ractor.rb` files run their scripts the same way, for the
same reason.

## What the gem does not bind

Every public item of arboard 3.7.0 is bound or translated, and none is
deferred. arboard 3.7.0 has no `#[doc(hidden)]` or `#[deprecated]` item,
no public macro, and no method that returns an iterator (`file_list`
returns a `Vec<PathBuf>`, an Array of Strings); the gem drops one feature,
`wl-clipboard-rs` ("Dependencies and Cargo features"). These items have
no Ruby counterpart, each for the reason given:

- **`private::Sealed`** (`src/common.rs:174-181`), the sealed trait the
  extension traits require, is crate-internal; no Ruby code can implement
  the traits.
- **`impl TryInto<wl_clipboard_rs::{copy, paste}::ClipboardType> for
  LinuxClipboardKind`** (`src/platform/linux/wayland.rs:30-54`), compiled
  only with `wayland-data-control`: each converts a selection into a type
  of wl-clipboard-rs, which arboard does not re-export
  (`src/lib.rs:18-34`). The row of `translation.md` for an impl converting
  into or from a type of another crate that the crate does not re-export
  ([`translation.md`](../../../../docs/contributors/design/translation.md),
  "Deprecated, hidden, and private items") has this impl as its
  example: unbound, since its counterpart belongs to a gem binding
  wl-clipboard-rs, and no Ferro gem binds that crate. The conversion's one effect arboard's
  own API shows, Secondary raising `ClipboardNotSupported` on Wayland, is
  reached through the builders, and `LinuxClipboardKind`'s RDoc says what a
  Rust caller has there.
- **`#[must_use]`** on `Get`, `Set`, and `Clear` (`src/lib.rs:182`,
  `:221`, `:267`): Ruby has no lint for an unused value.
- **macOS's `UnwindSafe` and `RefUnwindSafe` for `Clipboard`**
  (`src/platform/osx.rs:107-108`): unwind safety has no Ruby meaning.
- **The platform modules' other `pub` items** (`platform::Clipboard`,
  `Get`, `Set`, `Clear`, `WaitConfig`): arboard re-exports from its
  private `platform` module only what `src/lib.rs:18-34` lists, so the
  rest is crate-internal.
