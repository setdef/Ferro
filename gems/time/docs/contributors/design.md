<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-time

ferro-time binds time, Rust's date and time crate, as `Ferro::Time`.
This document explains the choices in the gem that no one file shows,
and the ones a reader of the code would otherwise take for mistakes. The
rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md);
the module comments in `ext/ferro_time/src/` and the comments in
`sig/ferro/time/internal.rbs` explain each part's mechanism. A citation
`file:line` in the gem is to time's `src/`, at the version `Cargo.lock`
pins, unless another crate's name comes first.

## Why time is a gem

`repository.md` skips a crate that duplicates Ruby's standard library,
and time does not. Ruby's `::Time` and `::Date` have no value for a UTC
offset alone and no format-description language, and they parse ISO
8601, RFC 3339, and RFC 2822 by other rules, with other errors. A Ruby
program that must accept and refuse exactly the strings a Rust program
does, such as the dates Tauri's notification plugin reads with time's
ISO 8601 parser, needs time's parsers and their messages.

## The crates

`ext/ferro_time_dylib` is a Rust `dylib` that depends on time from
crates.io, re-exports it, and defines the Ruby objects that stand for
time's values ("Wrapped types"). rustc links time into it with the crates
that only time uses, time-core, deranged, num-conv, powerfmt,
num_threads, and the patched time-macros ("Macros"), so a process holds
one copy of time for every Ferro gem whose Rust uses it, as
ferro-notify_rust's will (#562). `ext/ferro_time` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives
for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

The part of the native layer that calls nothing in Ruby is a third crate,
`ext/ferro_time_core`, an rlib: it catches time's panics, holds the
failures the gem raises for them and the refusals of the inputs time would
panic on, and runs the vendored time-macros. Its unit tests drive time's
real panics and compare each refusal with them, and `cargo test` builds
them into a test binary that links time and nothing of Ruby's. Neither of
the other two crates can have such a test: both link magnus's shared
library, which leaves Ruby's C API for the process to supply (#554), and
Cargo gives the library's link arguments, such as its install name, to a
test binary too. The library's wrapped iterators hold the core's
iterator state, so the library depends on the core, and rustc links it
once, into the library. Each of the extension's modules that reaches the
core re-exports it, so `crate::date::add` and the like name the core's
items there.

Test hooks inside the shipped extension, as ferro-percent_encoding pins
its one refusal with, lost: each of the core's unit tests would be a
native function behind a feature, with a Ruby test to call it.

time uses libc, as num_threads does, and the patched time-macros uses
proc-macro2, which uses unicode-ident, and each of the three has a gem of
its own. rustc refuses to build a crate that uses two shared libraries
which both contain a third (#470, "Facts"), so `ferro_time_dylib` takes
libc and proc-macro2 from their gems' libraries, by depending on each
library's crate and referring to it, and unicode-ident comes through
proc-macro2's. `extconf.rb` copies the library crates of every gem
`needs.yml` lists into `ext/`, and the patched magnus into
`vendor/magnus_magnus`, and the gem carries none of their libraries.
`lib/ferro/time.rb` requires those gems before the extension, on every
system.

## Wrapped types

Every type whose values Ruby holds as time's, the eight value types,
`Parsed`, `FormatDescriptionV3`, and the objects behind the iterators, is
defined in `ferro_time_dylib`, not in the extension, so that a process
holds one type record for each and every Ferro gem's extension that uses
the library takes the values this gem makes as time's
([ADR 010](../../../../docs/contributors/adr/010.md)). Their methods stay
in the extension. `test/test_sharing.rb` builds another extension against
the library and passes a `Date` both ways.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is `@rpath/libferro_time_dylib.dylib`,
  and the extension carries an rpath of `@loader_path`.
- Windows: `lib/ferro/time.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the
  extension.

## A gem that uses ferro-time

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such a gem, and `test/test_sharing.rb`
builds it and loads it with ferro-time and without it. Such a gem uses
every gem `needs.yml` lists, and does for each what its design document
lists. For time it:

- holds `ferro_time_dylib` at `ext/ferro_time_dylib`, `ferro_time_core` at
  `ext/ferro_time_core`, and the patched time-macros at
  `vendor/time_macros_time`, the paths they have here, since Cargo hashes
  each path into the names of symbols
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-time it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_time_dylib` and refers to it in its code;
- asks time for no feature the library lacks;
- locks time and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain;
- builds with the features the installed ferro-time was built with, and
  records them ("Large dates");
- requires ferro-time at its exact version, and requires `ferro/time`
  before its extension; and
- checks its record against `Ferro::Time::FEATURES` before it requires its
  extension.

## Names

Inside ferro-time, a bare `Time` and `Date` are the crate's types, and
Ruby's are always `::Time` and `::Date`. The rule for the other gems,
whose `module Ferro` blocks see `Ferro::Time` too, is in
`translation.md`, "Ruby's `Time` and `Date`".

## How the halves divide the work

Ruby holds the public API and makes every argument check Rust's type
checker would make, then hands the native layer plain values: a month as
its number, seconds as a std `Duration`'s parts, a format description as
nested Arrays (`internal/arguments.rb`). The native layer rebuilds
time's values from them, calls time, and wraps each value it makes in
the public class itself. The one exception is an integer argument, whose
check `integer.rs` makes as magnus converts it.

## std's Duration

A std `Duration` is a Numeric number of seconds, by the translation
table, and Numeric also stands for a count. Rust tells the two apart by
the operand's type, which Ruby cannot, so in Ruby the operator decides:
`duration * 2` and `duration / 2` are counts, and `duration + 2` and
`date + 86_400` are seconds.

## Units

time-core's unit structs, `Nanosecond` to `Week`, are types with one
value each, which time-core orders (`Nanosecond < Second`). A Ruby class
already answers `<` and `<=>` as "is a subclass of", so each unit is a
frozen value, as `Month::January` is, and
`Unit::Second.per(Unit::Minute)` reads as Rust's `Second::per(Minute)`.
The const `N` follows from that: a unit is a value, with no `new` to
take `N`, so `Unit::Second[60]` takes it, as the translation table's
const-parameter row has it.

## Formatting and parsing

`format_into` gives its sink the `write` calls time makes, but only
after time has finished: the extension formats into a writer that
records them (`Pieces`, in `memory.rs`), and Ruby then replays each
call. Calling the sink from inside time's formatter would run Ruby code
beneath Rust frames that hold values on the heap, where Ruby's collector
does not look. Formatting has no effect but its output, so the sink sees
the same calls, later.

## Iterators

Each iterator is an `Enumerator` subclass whose Rust iterator lives in a
private native object (`iter.rs`), since Enumerator's methods read only
Enumerator's data.

`peek` steps a clone of the Rust iterator and keeps nothing. ferro-url's
`Parse` keeps the item it peeked, but here `next_back`, `len`, `==`, and
`debug` read the Rust value, which a kept item would have moved past.

Rust's `for` loop and adapters take the iterator by value, which Ruby
cannot do, so `each`, and every Enumerable method over it, walks a copy
from the iterator's place and leaves the receiver where it was. Only the
methods time gives `&mut self`, `next`, `next_back`, `nth`, and
`nth_back`, advance it. For the same reason `rewind` takes an iterator
back to where it was made or copied, since a Rust iterator cannot go
back further.

## Macros

time's macros are time-macros' procedural macros, which read Rust tokens
as rustc compiles, and the gem answers and refuses exactly as they do.
Two shortcuts would not: reimplementing the macros' checks in Ruby would
be a second parser with its own messages, and answering with time's
run-time parsers would accept and build other things, since time-macros
parses with its own code and optimizes the tree it builds. So the gem
runs time-macros itself.

A procedural-macro crate runs only inside rustc, and its `proc_macro`
types panic anywhere else, so the gem builds time-macros' source in
`vendor/time_macros_time`, patched only to name a stand-in module for
`proc_macro`. The stand-in, `proc_macro.rs`, sits on proc-macro2's
fallback lexer, which tokenizes a String as rustc tokenizes a macro's
input and prints tokens as rustc does in time-macros' messages, so the
gem doesn't carry a lexer. `ferro.rs` runs each macro's entry point and
reads the expansion back; the Ruby side builds the value through the
constructors the gem binds. The repository holds the patch as
`vendor/time.patch` against time's tag
([`repository.md`](../../../../docs/contributors/design/repository.md),
"A crate patched in `vendor/`").

Version 3 of `format_description!` expands to calls into time's hidden
`__private` module, and the extension makes the same calls, the one
place the gem calls a hidden item. `parse_owned::<3>` is no substitute,
for the reasons above.

## Errors

time's `Error` is an enum whose variants each hold one error type of the
same name, so each Ruby class stands for both: `Error::ComponentRange`
is `time::error::ComponentRange` and the variant that holds it, and
`rescue Ferro::Time::Error` catches everything time raises. The class
takes the type's side wherever the two differ. So `source` on a direct
variant of `Error` answers `nil`, the type's own source, where Rust's
`Error::ComponentRange(e).source()` answers `e`, and the conversions
between `Error` and its variants' types answer their argument,
`Error.from(e)` answering `e`. They are bound all the same, since the
crate has them.

A Rust type whose variants are uninhabited, the deprecated
`UnexpectedTrailingCharacters` with its `Infallible` field, is a class
with no instances, as Ruby's `Integer` has no `new`, so `rescue` and
`in` can still name it.

## Panics

The error rule in `translation.md` says what a gem raises where its
crate would not. ferro-time's cases:

- Every panic time documents is refused before time runs, with
  `RangeError` and time's text, or `ArgumentError` for a failed
  `assert!`. Where time has a checked twin the native layer calls it;
  otherwise it checks the condition time's `expect` checks. Integer
  division by zero is one of them, so it raises `RangeError` with Rust's
  text, not Ruby's `ZeroDivisionError`. So are `count` and `last` on a
  month or weekday cycle, which never ends; each still uses the iterator
  up first, as Rust moves it into the call before the panic.
- What Rust's compiler refuses raises `TypeError` with the compiler's or
  time's text: a well-known format given a type that lacks a component
  it writes, a format-description version other than 1, 2, or 3, and a
  unit that is no multiple of another.
- One panic has no check before it: a leap second in a parse to
  `UtcDateTime` or `Timestamp` whose instant is not a month's last,
  which time's public API gives the gem no way to check first. The gem
  catches that panic quietly, through a hook `lib.rs` installs, and
  raises the refusal `parsed.rs` describes.
- Within a macro's expansion, every panic is time-macros refusing its
  input, as rustc reports a procedural macro's panic as a compile error,
  so it raises `ArgumentError`. Catching it is sound because the
  expansion is pure computation on data it owns; a panic in time itself
  still raises `Ferro::Time::Error`.
- A format-item tree, or a macro's description, nested deeper than 255
  levels raises `ArgumentError`, at the depth time's parser stops,
  because deeper recursion would overflow the native stack, which Ruby
  cannot survive.

## Running out of memory

`memory.rs` holds ferro-rfd's functions, less the ones this gem doesn't
call, and this gem's own after them. [ferro-arboard's design
document](../../../arboard/docs/contributors/design.md), "Running out of
memory", has the designs that lost and why: patching the vendored magnus,
copying into Rust and catching the failure, and formatting text with
`format!`. This gem takes the same mechanism, so this section holds only
what differs in ferro-time.

- **A parse copies its input once.** `Parsed`'s parse methods and each
  type's `parse_with_defaults` take the caller's String and copy it with
  `owned_bytes`, which reserves the Rust buffer time reads. They hand time
  the copy and build what they return from it: time answers the rest of
  the input as a slice of its argument, so the gem keeps the rest's length
  and makes the Ruby String from the tail of the copy, with no second Rust
  buffer. Borrowing the caller's String instead would save the copy and
  put an `unsafe` block, with its own argument and test, at each of the
  parse methods.
- **Formatting grows Ruby's String as time writes.** The output is the
  gem's buffer, not time's, so no Rust buffer holds it. `format` hands
  each piece time writes to one Ruby String through the stack buffer that
  rfd's `Appender` uses, and `format_into` makes a binary String of each
  `write` call time makes and pushes it onto a Ruby Array that the writer
  holds on the stack. When Ruby raises, the writer keeps the first
  exception, fails every later write without calling Ruby, and the
  function raises it once time has returned, in place of the `StdIo` that
  time's error from the failed write would become. Ruby then replays
  the Array into the sink, which `write_into` does by writing each
  piece in turn;
  calling the sink from under time's formatter stays ruled out
  ("Formatting and parsing"). Two options lost:
  - **A Rust buffer reserved with `try_reserve_exact`** still holds the
    whole output in Rust and then copies it into a Ruby String, so it
    needs twice the memory of the output.
  - **Leaving the buffers as they were** would leave the gem's own
    allocations ending the process, though they are not time's.
- **`format`'s replacement of invalid bytes is Ruby's.** The only bytes
  that are not UTF-8 are a deprecated `Literal`'s, and the native layer
  hands them over as they were written. `String#scrub!` replaces them in
  place, so a valid text is not copied. `scrub!` and
  `String::from_utf8_lossy` replace the same bytes with the same number of
  U+FFFD. One run of Rust's std, over every sequence of one or two bytes,
  every three-byte sequence whose last byte is a boundary of the encoding,
  and every four-byte sequence of boundary bytes (1,852,962 inputs), found
  no input they treat differently, and `test_format_lossy.rb` pins the
  kinds of input where they could: sequences cut short, overlong forms,
  surrogates, and code points past U+10FFFF.
- **A text time reads is copied once, into a buffer Rust reserves.** The
  `input` of a parse, the text of a format description's parser or of a
  macro, a month's or weekday's name, the texts and bytes of a format item, and the
  fields of an error go through `owned_text` or `owned_bytes`, which
  refuse as Ruby does when the buffer cannot be had, in place of the abort
  of a magnus conversion.
- **A text time writes is made as time formats it.** Each `debug` and
  `Display` function builds the Rust value the Ruby object stands for and
  hands it to `debug_str` or `display_str`, which grow one Ruby String
  through the stack buffer of `Appender`. A function that answers values of
  several types, such as a unit's `debug`, boxes the value as a
  `dyn Debug`, and the Iso8601 and duration-with-precision texts are
  values that implement `Debug` and `Display` (`Described`, `Precise`), so no function formats a Rust `String` first. A format item
  can hold a text as large as the caller gave, so these paths cover every
  `debug`, not the ones that look large.
- **An Array the gem answers is grown one item at a time.** A format item
  tree becomes Ruby Arrays through `array_of`, which keeps the Array on
  the stack and pushes each item as it is made, since a Rust container
  would hold Ruby objects where Ruby's collector does not look
  ("Ruby objects on the heap" in `gate.md`).
- **The Ruby side copies once.** A `Literal` or `StringLiteral` keeps a
  frozen copy of its String, made by `Native.binary_copy`, so that a later
  change to the caller's String reaches nothing.

time's own allocations stay time's.

`test/test_out_of_memory.rb` runs each copy in a child that `MemoryLimit`
(`tasks/memory_limit.rb`) holds to what it uses plus half the copy, or,
for the String a parse returns, plus one and a half. The cases for a text
time reads are `text`, `description_text`, `item`, `macro_date`, and
`macro_description`, whose copy is the first the call makes. A formatting case
holds a format item of the size of the copy, which the call copies into
Rust before it formats, and leaves room for one and a half of them, so the
output Ruby grows does not fit.

## Deprecated items

The gem binds time's deprecated items and marks them one way throughout:

- A deprecated constant is marked with `Module#deprecate_constant`, so
  naming it warns when `Warning[:deprecated]` is on.
- A deprecated method calls `warn` with `category: :deprecated` and
  `uplevel: 1`, with the crate's note copied verbatim.
- Each item's RDoc opens with "Deprecated since time" and the version
  and note time gives.
- The signatures carry no `%a{deprecated}`, since Steep would then flag
  the gem's references to each item, which binding it needs.

The gem's code refers to a deprecated constant only while its file
loads, before `deprecate_constant` runs, so using an item that is not
deprecated never warns.

## Refinements

RBS has no syntax for a refinement, so `rbs:parity` checks a module's
declared methods against every refinement the module holds
(`tasks/rbs_parity.rb`). So a module that refines two classes, Array's
singleton and Array, would need each method in both: that is why
`SliceConversions` and `SliceEquality` are two modules.

## Large dates

time's `large-dates` feature is offered at install, off by default as in
time (`cargo-features.md`); `FEATURES` says which build loaded. With it,
time 0.3.55 refuses version 3's `[year repr:last_two]`, which
time-macros accepts, so `Ferro::Time.format_description` and
`parse_owned` disagree there. The gem keeps both answers, since the
crate is the answer key.

The library is built with the installer's choice, and a gem that uses the
library has to build time the same way: Cargo hashes a crate's features
into the names of its symbols, so an extension built with the other choice
would import names the library may not export. So `Ferro::Time::Features`
(`lib/ferro/time/internal/features.rb`) records what `extconf.rb` built, and `make`
installs the record beside the extension, where it stays with the build it
describes, in the folder RubyGems installs extensions to or in a checkout's
`lib/`. A gem that uses the library reads it in its `extconf.rb`, hands each
feature to Cargo as `ferro_time_dylib/<feature>`, records them beside its
extension, and, as it is required, compares that record with
`Ferro::Time::FEATURES`. Where ferro-time has since been installed with the
other choice, the gem raises `LoadError`, naming ferro-time's choice and
saying to install the gem again, before the loader is asked for its
extension. `Features` is a private constant of `Ferro::Time`, outside
ferro-time's public API, so such a gem reaches it with
`Ferro::Time.const_get(:Features)`.

Two other places for the record lost. The library crate's folder, which a
dependent copies, would carry the record with no code to read it, but it is
in the installed gem's folder, which a compiled extension that Bundler's
global gem cache restores doesn't rewrite. Loading ferro-time from the
dependent's `extconf.rb` to read `FEATURES` would load every gem it needs
into the build.

On Windows, a `SystemTime` is an `i64` count of 100 ns intervals from
1601, so it ends in the year 30828, 477,580,700 ns into second
910,692,730,085 after the epoch (std `sys/time/windows.rs`,
`SystemTime::MAX`). large-dates holds years up to 999,999. A Rust
program can make no `SystemTime` for a `::Time` or a date past the
year 30828, so the gem treats it as it treats one before 1601: it
raises `RangeError` with the text std panics with, "overflow when adding
duration to `SystemTime`" or "overflow when subtracting duration from
`SystemTime`", which `UNIX_EPOCH + duration` gives a Rust caller. That
covers every conversion, comparison, and span between a `::Time` and a
date type, and `::Time` arithmetic with a `SignedDuration`. std refuses
before time can, so a `::Time` past the year 30828 raises std's text
on Windows, where Unix converts it or meets time's "overflow adding
duration to date". Under large-dates time's `From<SystemTime>` cannot
panic on a Windows `SystemTime`, so the gem refuses nothing there on
time's behalf.

## Builds and dependencies

The extension depends on `ferro_time_dylib`, `ferro_time_core`, the
library crates of ferro-magnus and ferro-rb_sys, and these crates, each of
which rustc takes from a shared library or links through the core:

- time, pinned at `=0.3.55` as every gem pins its crate. Here the pin
  also holds the hidden `__private` module the gem calls ("Macros"),
  which has no semver promise.
- magnus and rb-sys, at the versions every Ferro gem locks, and magnus's
  `rb-sys` feature, which gives `memory.rs` magnus's `protect`.
- The vendored time-macros ("Macros"), which brings proc-macro2, for its
  lexer and token types, and num-conv, which time-macros calls.

time's `std`, `formatting`, `parsing`, and `local-offset` are built in,
and `macros` stays on, though the extension's macros run the vendored
copy. `large-dates` is offered. The rest reach only Rust and are
dropped: the serde features serve a serde caller, and the formats they
serialize with are bound directly; `rand`, `rand08`, `rand09`,
`rand010`, and `quickcheck` implement traits for Rust's random
generators and property tests; `wasm-bindgen` compiles only for
WebAssembly.

## When time moves

Several places copy text or rules from time and time-macros, and a
release that changes them must be followed. A test fails for each:

- The panic texts the native layer raises: the Rust tests drive each
  real panic and compare messages.
- The `Display` templates the Ruby error classes build and the `Debug`
  shapes `error_debug.rs` copies: `failure.rs` and `error_debug.rs` test
  them against values time made.
- The two rules that join ISO 8601's parts: `iso8601.rs` tests the
  result against time's formatter.
- The vendored time-macros, and the nesting count `ferro.rs` copies from
  its lexer: the copy test in `macros.rs` fails when time-macros
  changes.
- The `__private` API: `macros.rs` tests that it builds what time's
  parser builds.

`timestamp!` has two faults before 1970 that the gem keeps, and that
`Ferro::Time.timestamp`'s RDoc describes; a time-macros release that
fixes them changes that RDoc too.

## Tests

time's integration tests are the answer key, ported file by file into
`test_port_*.rb`. Each Ruby test has its Rust test's name and cites its
line, so listing every `#[test]` and `#[rstest]` per file and looking
for `test_<name>` in the matching port finds every gap.

time runs its integration tests only with every feature on, so their
expectations are a `large-dates` build's. The ports branch on
`TimeSuite::LARGE_DATES`, and the default build expects what time
answers without the feature.

The ports leave out the tests of what has no Ruby counterpart, and a gap
search finds these: the `f32` operators, `std_sub_assign_overflow` (a
`SubAssign` that keeps std's type), `display_time_padding` and
`display_offset_padding` (Ruby pads `to_s`), the `failed_write_*` tests
(a full `io::Write`, which a Ruby String never is), `sum_iter_ref` (Ruby
has no borrowed iterator), the hidden items' tests, and `meta.rs` and
`main.rs`, which check Rust's sizes, auto traits, and compile failures.

## What the gem does not bind

The gem binds every public item of time 0.3.55, its deprecated items
included. time has no `#[cfg(target_os)]` public item, so the gem has no
platform signature file.

### Hidden items

These are `#[doc(hidden)]`, outside time's public API, and unbound.

| time 0.3.55 | Citation | What it is |
|---|---|---|
| `Instant` (also deprecated) | `lib.rs:145-148`, `instant.rs:31-36` | time's old wrapper of std's `Instant`, which `InstantExt` and Numeric seconds stand for |
| `SignedDuration::time_fn` (also deprecated) | `signed_duration.rs:1315-1330` | times a closure |
| `Date::__from_ordinal_date_unchecked`, `Time::__from_hms_nanos_unchecked`, `UtcOffset::__from_hms_unchecked`, `Timestamp::__new_unchecked` | `date.rs:121-124`, `time.rs:159-162`, `utc_offset.rs:169-172`, `timestamp.rs:146-149` | `unsafe` constructors for time's macros |
| `format_description::__private` (`FormatDescriptionV3Inner`, its `into_opaque`, version 3's `Component`) | `format_description/mod.rs:36-39` | the macros' view of a version 3 description, which the extension calls and binds nothing from ("Macros") |
| `FormatItem` (also deprecated) | `format_description/mod.rs:42-44` | an alias of `BorrowedFormatItem` |
| `DoNotRelyOnWhatThisIs` | `format_description/well_known/iso8601/adt_hack.rs:11-12` | the integer an encoded `Config` is |
| `Parsed::offset_minute`, `offset_second`, and their `set_` and `with_` forms (also deprecated) | `parsing/parsed.rs:771-794`, `:896-921`, `:1088-1121` | unsigned forms the `_signed` accessors replace |
| `Format::into_invalid_serde_value` | `error/format.rs:115-124` | serde's error, for the `serde` feature's macro |
| `util::local_offset` (`Soundness`, `set_soundness`, `get_soundness`; also deprecated) | `util.rs:135-160` | a no-op since 0.3.37, always `Sound` |
| `Sealed::parse` on the sealed `Parsable` | `parsing/parsable.rs:75-78` | a sealed trait's method, in a private module |
| the `never: Infallible` field of the two `UnexpectedTrailingCharacters` variants | `error/mod.rs:69-70`, `error/parse.rs:24-25` | the field that keeps the variants empty ("Errors") |

### Impossible to bind

| time 0.3.55 | Citation | Why |
|---|---|---|
| `util::refresh_tz_unchecked` | `util.rs:86-125` | time says "it is not possible for a library to soundly call this method" (`util.rs:111`): the caller must vouch that no other thread, Rust or not, changes the environment, and a Ruby process holds threads the gem cannot see, from Ruby and from other extensions, and Ruby's `ENV[]=` runs `setenv` on any of them. The `unsafe` block a binding needs would have nothing for its `SAFETY` comment to cite. `Util.refresh_tz` is the sound binding |

### No Ruby counterpart

Some items mean nothing in Ruby, and the gem binds what each stands for
instead:

- **`Result<T>`** (`lib.rs:159-160`): Ruby raises.
- **`Sum` and `Sum<&Self>` for `SignedDuration`**
  (`signed_duration.rs:1919-1938`): `durations.sum(Duration::ZERO)`
  folds with `+`, as `Sum` does, and Ruby has no borrowed iterator to
  tell the two impls apart.
- **`StaticFormatDescription`** (`format_description/mod.rs:57`): a type
  alias is not a value; it is an Array of `BorrowedFormatItem`.
- **`EncodedConfig`**
  (`format_description/well_known/iso8601/adt_hack.rs`): the Integer
  `Config#encode` answers.
- **`FusedIterator`**, a marker trait: the tests pin the behavior its
  contract states.
- **`Formattable`, `Parsable`, `MultipleOf`, and `DefaultOutput`**,
  sealed traits: the descriptions `format` and `parse` take, and `per`
  and `per_t`, stand for them, and a value they lack raises `TypeError`.
- **The `Mul` and `Div` impls for `f32`, `i8`, `i16`, `u8`, `u16`, and
  `u32`**: Ruby has one Integer and one Float, which take the `i32` and
  `f64` impls (`duration.rs`).
- **`SmartDisplay`** (powerfmt), which time implements for its padding
  metadata: `to_s`, which Ruby's `ljust`, `rjust`, and `format` pad as
  Rust's formatter pads a `Display` that ends in `f.pad`.

