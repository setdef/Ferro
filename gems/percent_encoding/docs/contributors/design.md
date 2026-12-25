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
reaches Ruby, how each system's loader finds the library, and what another
gem's build has to match to use it. Citations are to percent-encoding
2.3.2, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the
gem builds with.

## Two crates

`ext/ferro_percent_encoding_dylib` is a Rust `dylib` that depends on
percent-encoding from crates.io and does nothing but re-export it, and
`ext/ferro_percent_encoding` is the extension Ruby loads, a `cdylib`, for
the reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

The linker records the library only where the extension refers to one of
its symbols. The crate's functions are marked `#[inline]`, so a call to one
compiles a copy into the extension. `PercentEncode`'s `Iterator::next` and
`Display` are neither generic nor marked `#[inline]` (`src/lib.rs:147-191`,
at 2.3.2), so they are compiled into the library alone, and the
extension's calls to them make it depend on the library.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 003](../../../../docs/contributors/adr/003.md)), and
takes magnus from ferro-magnus's shared library, which runs on the
libraries of rb-sys and bytes that ferro-rb_sys and ferro-bytes carry.
It is a gem that uses ferro-magnus, and builds as ferro-magnus's design
document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). Its `extconf.rb` copies four crates
into `vendor/`, each from the release `needs.yml` lists, with
ferro-rb_sys's `FerroRbSysLibraryCrate`: the library crates of
ferro-rb_sys, ferro-bytes, and ferro-magnus, and the patched magnus that
ferro-magnus holds, at `vendor/magnus_magnus`, its path there, since
Cargo hashes that path into the names of magnus's symbols. In the
repository the Rakefile writes them too, before any Cargo command, and the
packaging check writes them into the unpacked gem.

ferro-std, ferro-rb_sys, and ferro-bytes reach Ruby without magnus,
because ferro-magnus's library is built on their crates and needs their
gems. magnus uses nothing of percent-encoding, so ferro-magnus doesn't
need this gem, and this gem can need ferro-magnus. Two other ways lost:

- **rb-sys alone, through ferro-rb_sys's library,** as ferro-bytes's
  extension reaches Ruby. It leaves the native layer off magnus, where
  ADR 003 puts every gem, and the items to bind would need by hand what
  magnus already does: wrapping a Rust value in a Ruby object, converting
  values, and raising Ruby's exceptions.
- **A copy of magnus linked into the extension,** as the gems built before
  ferro-magnus hold. It puts a second magnus in a process, where Ferro
  holds each crate once (#470).

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of percent-encoding beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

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
`test/test_sharing.rb` builds it and loads it with ferro-percent_encoding
and without it. Such a gem uses ferro-rb_sys too, and does for
percent-encoding what ferro-rb_sys's design document lists for rb-sys: it
depends on `ferro_percent_encoding_dylib` and refers to it in its code,
locks percent-encoding at this gem's version, builds with this gem's
release profile, requires ferro-percent_encoding at its exact version, and
requires `ferro/percent_encoding` before its extension. It copies
`ferro_percent_encoding_dylib` into its
`vendor/ferro_percent_encoding_dylib` with ferro-rb_sys's
`FerroRbSysLibraryCrate`, from the ferro-percent_encoding it requires.

## How the halves divide the work

Ruby holds the public API, and the extension a private `Native` module of
functions, one for each call into the crate. `AsciiSet` is the wrapped
type itself, made only by the functions that build a set, and frozen as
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

## Ractors

The extension is Ractor-safe: the crate's only state is its constant
tables. A set is frozen and wrapped with magnus's `frozen_shareable`, so
Ractors share it. A `PercentEncode` or `PercentDecode` is `Send` and
`Clone`, so another Ractor should get a copy of it; Ruby 4.0 can't copy
an Enumerator, and Ruby 4.1 refuses the native object it holds, since that
object has no `_dump_data` and `_load_data`, so both refuse it.

## Methods that use a decoding up

`PercentDecode::decode_utf8` and `decode_utf8_lossy` take the iterator by
value (`src/lib.rs:308-332`), so the Ruby methods use it up, as the
translation table's consumed-value row has it, and later calls raise
`IOError`, as ferro-url's `Url#into_string` and ferro-kdl's builders do.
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

- It doesn't copy a `PercentEncode` or `PercentDecode` to another Ractor
  on Ruby 4.1, as the translation table's `Send` row asks.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- Another gem's extension can't take its `AsciiSet` as the crate's value,
  since magnus checks a wrapped object against the type record of the
  extension that made it.
- ferro-url and ferro-urlpattern still link copies of percent-encoding of
  their own (#528, #529).
