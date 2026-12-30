<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-percent_encoding

ferro-percent_encoding binds percent-encoding, the crate that percent
encodes and decodes text and bytes, which url and form_urlencoded use, so
that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #500). This document
holds what spans its files: what the shared library is, how the extension
reaches Ruby, why the type behind a Ruby `AsciiSet` is in the library, how
each system's loader finds the library, and what another gem's build has
to match to use it. Citations are to percent-encoding
2.3.2, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the
gem builds with.

## Two crates

`ext/ferro_percent_encoding_dylib` is a Rust `dylib` that depends on
percent-encoding from crates.io, re-exports it, and defines the Ruby
object that stands for its `AsciiSet` ("Wrapped types"), and
`ext/ferro_percent_encoding` is the extension Ruby loads, a `cdylib`, for
the reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either
way (#508). The crate's functions are marked `#[inline]`, so a call to one
compiles a copy into the extension. `PercentEncode`'s `Iterator::next` and
`Display` are neither generic nor marked `#[inline]` (`src/lib.rs:147-191`,
at 2.3.2), so they are compiled into the library alone, and the
extension's calls to them make it depend on the library.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and
takes magnus from ferro-magnus's shared library, which runs on the
libraries of rb-sys and bytes that ferro-rb_sys and ferro-bytes carry.
It is a gem that uses ferro-magnus, and builds as ferro-magnus's design
document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). Its `extconf.rb` copies four crates
into the gem, each from the release `needs.yml` lists, with
ferro-rb_sys's `FerroRbSysLibraryCrate`: the library crates of
ferro-rb_sys, ferro-bytes, and ferro-magnus into `ext/`, and the patched
magnus that ferro-magnus holds into `vendor/magnus_magnus`, its path
there, since Cargo hashes that path into the names of magnus's symbols.
In the
repository the Rakefile writes them too, before any Cargo command, and the
packaging check writes them into the unpacked gem.

ferro-std, ferro-rb_sys, and ferro-bytes reach Ruby without magnus,
because ferro-magnus's library is built on their crates and needs their
gems. magnus uses nothing of percent-encoding, so ferro-magnus doesn't
need this gem, and this gem can need ferro-magnus. Two other ways lost:

- **rb-sys alone, through ferro-rb_sys's library,** as ferro-bytes's
  extension reaches Ruby. It leaves the native layer off magnus, where
  ADR 009 puts every gem, and the items to bind would need by hand what
  magnus already does: wrapping a Rust value in a Ruby object, converting
  values, and raising Ruby's exceptions.
- **A copy of magnus linked into the extension,** as the gems built before
  ferro-magnus hold. It puts a second magnus in a process, where Ferro
  holds each crate once (#470).

## Wrapped types

magnus takes a Ruby object as a Rust type it wraps only where Ruby's type
record for the object, its `rb_data_type_t`, is the type's record or has
it among its parents, and Ruby raises `TypeError` for any other (magnus
0.9.4 `src/r_typed_data.rs:376-416`; Ruby 4.1.0-preview1
`include/ruby/internal/core/rtypeddata.h:705-745`). `#[magnus::wrap]`
makes the record a static of the crate that defines the type. So
`NativeAsciiSet`, the type behind `Ferro::PercentEncoding::AsciiSet`, is
defined in `ferro_percent_encoding_dylib`, not in the extension: a process
holds one copy of the library, and with it one record. Every Ferro gem's
extension that uses the library then takes the sets this gem makes as
percent-encoding's `AsciiSet`, and this gem takes the sets those
extensions make (#553). The class magnus looks up for the type is a
static of the library too, so the extension's `Init_` finds it once for
every gem
([`translation.md`](../../../../docs/contributors/design/translation.md),
"Ractors").

The library can reach Ruby through magnus because magnus uses nothing of
percent-encoding ("Reaching Ruby").

The record, the class lookup, and the functions the record points to are
symbols of the library crate, unlike percent-encoding's, and Cargo hashes
the crate's path within its workspace into their names, as it hashes
magnus's
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"magnus's path"). On macOS arm64, an extension built with the crate at
`vendor/ferro_percent_encoding_dylib` failed to load after this gem, with
"Symbol not found" for `NativeAsciiSet`'s `DATA_TYPE`, where the same
extension with the crate at `ext/ferro_percent_encoding_dylib` loaded and
took this gem's sets. So a gem that uses the library holds the crate at
`ext/ferro_percent_encoding_dylib`, the path it has here.

Other ways lost:

- **A crate and shared library of their own for the wrapped types,**
  beside the library of percent-encoding. It would spare no gem a
  dependency, since every gem that takes a set uses magnus's library
  already, and it would be one more library for this gem and each gem that
  uses it to build, carry, and load.
- **A type record of each gem's own, with this gem's as its parent.** Ruby
  takes an object whose record has the expected one among its parents, so
  this gem would take the other gem's sets, and the other gem would still
  refuse this gem's. magnus 0.9.4 also gives every record it builds a null
  parent (`src/typed_data.rs:381`).
- **The record exported from the extension, for another gem's Rust to
  look up.** The extension is a `cdylib`, which exports nothing to another
  Rust crate ("Two crates"), and the other gem would check each object
  against the record with `unsafe` code of its own, where magnus already
  checks it.
- **Another gem reading a set through this gem's Ruby API.** That is a
  conversion, where #470 asks for the crate's value itself, and the set's
  bits are private to the crate ("Sets a caller builds").

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of percent-encoding beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

The library calls Ruby's C API through magnus as it wraps a set. On macOS
it leaves that API for the process to supply, as an extension does, and on
Windows it links Ruby's DLL, which rb-sys's build script reports to a
crate that depends on rb-sys by name, as ferro-magnus's library does
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"magnus's crates").

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_percent_encoding_dylib.dylib`, and the extension
  carries an rpath of `@loader_path`.
- Windows: `lib/ferro/percent_encoding.rb` adds the extension's folder to
  the DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/percent_encoding.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, and `ferro/magnus` first, so each system's loader answers
the requests for their libraries with the copies those gems loaded.

## percent-encoding's features

The crate has `std`, its default, which turns on `alloc`. The library is
built with the default, so both are built in: `alloc` adds the items that
allocate, such as `PercentDecode::decode_utf8`, and `std` changes nothing
a caller sees. Cargo hashes a crate's features into the names of its
symbols, so no feature of percent-encoding can be one an installer
chooses, as with rb-sys's. A workspace that depends on
`ferro_percent_encoding_dylib` builds percent-encoding with these features
even where its other crates ask for fewer, as url asks for `alloc` without
the default.

## A gem that uses ferro-percent_encoding

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` copies it into a folder of its own, writes the
five library crates into it, builds it, and loads it with
ferro-percent_encoding and without it. Loaded with it, the extension takes
a set this gem made, and this gem takes one the extension made. Such a
gem uses ferro-magnus too, as the library does, and does for each of
ferro-rb_sys, ferro-bytes, and ferro-magnus what their design documents
list. For percent-encoding it:

- holds `ferro_percent_encoding_dylib` at
  `ext/ferro_percent_encoding_dylib`, the path it has here ("Wrapped
  types"), copied from the ferro-percent_encoding it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_percent_encoding_dylib` and refers to it in its code;
- takes and makes a set as `ferro_percent_encoding_dylib::NativeAsciiSet`,
  and freezes each set it makes, as this gem does ("How the halves divide
  the work");
- locks percent-encoding and every crate below it at the versions this
  gem's `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-percent_encoding at its exact version, and requires
  `ferro/percent_encoding` before its extension.

## How the halves divide the work

Ruby holds the public API, and the extension a private `Native` module of
functions, one for each call into the crate. `AsciiSet` is the wrapped
type itself, which the library defines ("Wrapped types"), made only by
the functions that build a set, and frozen as
each is made: no method of the crate's changes a set, so a set is a value
that Ractors share. `PercentEncode` and `PercentDecode` are Enumerators
that each hold a native iterator, as ferro-url's iterators hold theirs
([`gems/url/docs/contributors/design.md`](../../../url/docs/contributors/design.md)).
Each one's `peek` reads a copy of the crate's iterator, which is `Clone`, so the
Ruby object holds nothing but the native iterator and the copy of it that
`rewind` starts again from, taken when it was made.

## Sets a caller builds

`percent_encode` and `utf8_percent_encode` take the set as
`&'static AsciiSet`, and the `PercentEncode` they return keeps that
reference (`src/lib.rs:117`, `:136`, `:142-145`). A Rust caller builds a
set as a constant, which lives as long as the program. A set a Ruby caller
builds lives as long as Ruby's garbage collector keeps it, and so does the
input String, which the iterator borrows too. So the native iterator,
`Owned` in `owned.rs`, owns a copy of the input and of the set, in an
`Arc`, and lends both to the crate's iterator as `'static`, through one
`unsafe` block whose `SAFETY` comment says why the borrow can't outlive
them. ferro-url's iterators hold their bytes the same way, and so does
`PercentDecode`, with its input alone. A set is 16
bytes, and the crate's type has no `Clone`, so the copy is the union with
`AsciiSet::EMPTY`, a new set the crate makes with the same bytes.

Other ways lost:

- **`Box::leak` of each set,** which makes a `&'static AsciiSet` with no
  `unsafe`. Every set a caller builds would stay in memory until the
  process ends, so code that builds a set in a loop grows without end, and
  each gem's `clippy.toml` refuses `Box::leak` for that reason.
- **A table of leaked sets, one for each distinct set,** which bounds the
  leak by the sets a process uses. It still leaks, through `Box::leak`,
  and needs a lock that every Ractor takes.
- **A borrow from the Ruby set itself,** with the iterator marking the
  set's object for the garbage collector. It saves copying 16 bytes, and
  puts a Ruby object inside a native value, with a mark function to keep
  right (`docs/contributors/design/gate.md`, "Ruby objects on the heap").
- **Only the crate's own sets, `CONTROLS`, `NON_ALPHANUMERIC`, and
  `EMPTY`, which are `'static` already.** A set a caller builds could not
  encode anything, where the crate's documentation tells every caller to
  build their own ([ADR 006](../../../../docs/contributors/adr/006.md)).
- **Encoding in the gem, with `percent_encode_byte` and the set's bits.**
  The bits are private to the crate (`contains` and
  `should_percent_encode` are `pub(crate)`), and the encoding would be the
  gem's code, not the crate's.

## Inputs the crate panics on

`AsciiSet::add` and `remove` index the set's four `u32` chunks by
`byte / 32`, so a byte from 128 to 255 panics with Rust's bounds check
(`src/ascii_set.rs:56-66`). The gem refuses such a byte first, with
`IndexError` and the panic's text, as the error rule has it for an index
the receiver lacks
([`translation.md`](../../../../docs/contributors/design/translation.md),
"The error rule"). The text is Rust's, not the crate's, so a test compares
the refusal with what the crate's own call panics with. A Rust unit test
can't call the crate here: a test binary of the extension would link
magnus's library, which leaves Ruby's C API for the process to supply. So
a test hook, `Native.ascii_set_panic`, calls the crate with no check under
`catch_unwind` and answers the message, in the repository's build alone
(`.agents/skills/bind-crate/SKILL.md`, "Test hooks"). Every other call
runs under `catch_unwind` too, and a panic there raises `RuntimeError`, as
"percent-encoding panicked: <message>", since the crate has no error type.
No input is known to panic the crate past the refusals, so a second hook,
`Native.ascii_set_add_unrefused`, makes the same panic under that guard.

## Ractors

The extension is Ractor-safe: the crate's only state is its constant
tables. A set is frozen and wrapped with magnus's `frozen_shareable`, so
Ractors share it. A `PercentEncode` or `PercentDecode` is `Send` and
`Clone`, so another Ractor gets a copy of it. Ruby 4.1 copies it as
ferro-form_urlencoded's `Parse` is copied
([`gems/form_urlencoded/docs/contributors/design.md`](../../../form_urlencoded/docs/contributors/design.md),
"Ractors"): the Enumerator by `marshal_dump` and `marshal_load`, and each
native iterator in it by `_dump_data`, which answers a frozen, shareable
snapshot, and `_load_data`. Ruby allocates the native object before it
loads a copy, and an allocator can't raise, so `Init_` makes an iterator
over nothing, which borrows from no source (`owned.rs`), under
`catch_unwind`, and the allocator clones it. Ruby 4.0 can't copy an
Enumerator. It copies with `clone`, and there the native object's
`initialize_copy` raises `TypeError`; without one, its clone would be that
iterator over nothing.

## Methods that use a decoding up

`PercentDecode::decode_utf8` and `decode_utf8_lossy` take the iterator by
value (`src/lib.rs:308-332`), so the Ruby methods use it up, as the
translation table's consumed-value row has it, before the native call, so
that one that raises uses it up too, and later calls raise `IOError`, as ferro-url's `Url#into_string` and ferro-kdl's builders do.
The native layer runs each on a copy of the crate's iterator, so the
`From` that `to_s` binds can read the same bytes without using anything
up. `decode_utf8`'s `Utf8Error` is an error of Rust's standard library,
so it raises the class Ruby raises for bytes that aren't valid in their
encoding, `Encoding::InvalidByteSequenceError`, with Rust's text. Ruby
also raises `ArgumentError` for such bytes, from a regular expression's
match; transcoding is the failure decoding as UTF-8 stands for. The
error's `valid_up_to` and `error_len` are in its text, not in methods,
since the class is Ruby's.

## What it doesn't do

- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- Another gem's extension can't take the native iterator inside a
  `PercentEncode` or `PercentDecode`: the extension defines their types,
  so their type records are the extension's ("Wrapped types").
