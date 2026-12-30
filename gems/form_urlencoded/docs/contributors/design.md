<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-form_urlencoded

ferro-form_urlencoded binds form_urlencoded, the crate that parses and
writes the `application/x-www-form-urlencoded` syntax, which url and
urlpattern use, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #510). This document
holds what spans its files: what the shared library is, how the halves
divide the work, how the crate's traits reach Ruby, how the library takes
percent-encoding from another library, how each system's loader finds the
library, and what another gem's build has to match to use it. Citations are
to form_urlencoded 1.2.3, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1,
the versions the gem builds with.

## The crates

`ext/ferro_form_urlencoded_dylib` is a Rust `dylib` that depends on
form_urlencoded from crates.io, re-exports it, and defines the Ruby objects
that stand for its iterators ("Wrapped types"), and
`ext/ferro_form_urlencoded` is the extension Ruby loads, a `cdylib`, for
the reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_form_urlencoded_core` is the part of the native
layer that calls nothing in Ruby, an rlib the library links: it catches the
crate's panics, holds the `Serializer` operations and the refusal of the
input the crate would panic on, and holds the iterators with the bytes they
borrow. Its unit tests drive the crate's real panics. Neither the library
nor the extension can have such tests, since each uses magnus's library,
which leaves Ruby's C API for the process to supply (#554), as
ferro-url's design document says of its crates
([`gems/url/docs/contributors/design.md`](../../../url/docs/contributors/design.md),
"The crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

## percent-encoding

form_urlencoded depends on percent-encoding, which ferro-percent_encoding
holds as a shared library. So `ferro_form_urlencoded_dylib` depends on that
gem's library crate, `ferro_percent_encoding_dylib`, beside form_urlencoded,
and refers to it in its code. rustc then links form_urlencoded's calls into
percent-encoding against that library. Without the dependency, rustc would
link a copy of percent-encoding into form_urlencoded's library, and would
refuse to build an extension that used both libraries, since each would
contain percent-encoding (#470, "Facts"). `test/test_sharing.rb` builds such
an extension. The gem requires ferro-percent_encoding at its exact version,
and `lib/ferro/form_urlencoded.rb` requires `ferro/percent_encoding` before
the extension, so each system's loader answers the request for that library
with the copy ferro-percent_encoding loaded.

The extension doesn't depend on `ferro_percent_encoding_dylib` itself,
since it calls nothing of percent-encoding, and rustc finds that library
through form_urlencoded's.

## Reaching Ruby

The library and the extension reach Ruby through magnus, as every Ferro
gem's native layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and
take magnus from ferro-magnus's shared library, as
ferro-percent_encoding's do
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Reaching Ruby"). The gem is one that uses ferro-magnus, and builds as
ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus").

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of form_urlencoded beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, magnus,
and percent-encoding stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_form_urlencoded_dylib.dylib`, and the extension carries
  an rpath of `@loader_path`.
- Windows: `lib/ferro/form_urlencoded.rb` adds the extension's folder to
  the DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/form_urlencoded.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, `ferro/magnus`, and `ferro/percent_encoding` first, so each
system's loader answers the requests for their libraries with the copies
those gems loaded.

## Wrapped types

`NativeParse` and `NativeByteSerialize`, the types behind
`Ferro::FormUrlencoded::Native::Parse` and `Native::ByteSerialize`, are
defined in `ferro_form_urlencoded_dylib`, so that a process holds one type
record for each, and every Ferro gem's extension that uses the library takes
the values this gem makes as the crate's
([ADR 010](../../../../docs/contributors/adr/010.md)), and this gem takes
theirs. `test/test_sharing.rb` passes a `Parse` both ways. The classes, the
Ractor hooks, and the functions on them are defined by the extension. The
library calls Ruby's C API through magnus as it wraps a value: on macOS it
leaves that API for the process to supply, and on Windows it links Ruby's
DLL, which rb-sys's build script reports to a crate that depends on rb-sys
by name, as ferro-percent_encoding's library does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"How the libraries are linked").

`Serializer`, `Snapshot`, and `NoClone` are not crate types a second gem
takes as a value: the Ruby `Serializer` is a plain object, and each gem's
extension defines its own helpers.

## How the halves divide the work

Ruby holds the public API, and the extension a private `Native` module. Each
iterator is a native value that holds its place, and a `Serializer` is Ruby:
it holds the target, the start of its suffix, and the encoding override, and
each operation runs on a fresh serializer of the crate's, which crosses as
`[name, args...]`. A String target that is valid UTF-8 is changed in place,
since every operation but `clear` only pushes (`src/lib.rs:233-325`): the
native layer answers the text an operation pushes, and Ruby appends it, so
a call costs what it writes, not the target's length.

An encoding override runs in Ruby for every name and value before the native
call, in the order the crate encodes them, and the crate takes the answers
from a queue (`Encodings`). A target that writes the pairs itself may hold a
lock while it does, as ferro-url's does, where no Ruby code may run
([`gems/url/docs/contributors/design.md`](../../../url/docs/contributors/design.md),
"Nothing of Ruby's under a Url's lock"), so String targets take the same
path and both share one.

Threads that share an iterator take items with no lock in Ruby. Each call
of the native layer answers the item along with the position the iterator
stood at before it, and runs under the iterator's lock with the GVL held,
so no other thread gets the same item. The Ruby object keeps only what
`peek` last answered, with its position, so that `next` answers the same
Strings, and `peek` moves nothing. A `Thread::Mutex` in the Ruby object
lost: Ruby 4.1 copies each instance variable of a `Parse` for another
Ractor, and can't copy a Mutex.

## Target and AsRef<str>

The crate's `Target` trait has a method that lends a `&mut String`
(`src/lib.rs:182-206`), and url implements it for its `UrlQuery` by lending
a URL's serialization (url 2.5.9 `src/lib.rs:3193-3230`), which is no Ruby
String. A Ruby object is a target in either of two ways:

- It lends a String: it answers `as_mut_string` and `finish`, the trait's
  methods, under their names. This is a caller's own type.
- It writes the pairs itself: it answers a private
  `form_urlencoded_serialize(operation, encodings)`, which stands in for
  `as_mut_string`, and a `finish`, which may be private. ferro-url's
  `UrlQuery` does. Such a target keeps its own start, as url's
  `query_pairs_mut` chooses it, so the method is not handed one, and no
  public call makes a serializer over a `UrlQuery` with another start.

`extend_pairs` and `extend_keys_only` take anything that is `AsRef<str>`
(`src/lib.rs:281-325`), which url implements for `Url`
(url 2.5.9 `src/lib.rs:2866-2871`). A value answers a private
`form_urlencoded_as_ref_str` where its crate implements the trait, as
ferro-url's `Url` does. A String and an object with `to_str` need none.
`to_str` on `Url` lost: Ruby would take a Url for a String wherever it takes
one, unasked. Recognizing `Ferro::Url::Url` by its class name lost: this gem
would know a gem that requires it, where the crate knows nothing of url.

A method that lends a `Serializer` to a block, as ferro-url's
`Url#query_pairs_mut` does, ends the loan with the private
`drop(scope)`, so that a later call raises `IOError` naming the block's
method, as Rust drops the value at the end of its borrow.

## Panics

The one input the crate is known to panic on is `clear` from a start inside
a character, where `String::truncate` asserts a boundary
(`src/lib.rs:233-239`); the gem refuses it first. A finished serializer
panics too (`src/lib.rs:327-358`), and the Ruby `Serializer` refuses a call
on one first, with the panic's text. The crate has no error type, so any
other panic raises `RuntimeError`.

## Ractors

The extension is Ractor-safe: the crate holds no state. A `Parse` is `Copy`
and `Send`, so another Ractor gets a copy: Ruby 4.0 would copy through
`initialize_copy`, and Ruby 4.1 copies through the native value's
`_dump_data` and `_load_data` (`copy.rs`) and the `Parse` Enumerator's
`marshal_dump` and `marshal_load` (`parse.rb`). Ruby 4.1 allocates the
native object before it loads a copy, and an allocator cannot raise, so
`init` parses the empty query each allocator clones once. A value whose type
has no `Clone` is refused: a `Serializer` holds a `Native::NoClone`, which
has no hook, and `ByteSerialize` and `ParseIntoOwned` define none.

## form_urlencoded's features

The crate has `std`, its default, which turns on `alloc`. The library is
built with the default, so both are built in: the crate doesn't compile
without `alloc` (`src/lib.rs`, its `compile_error!`), and `std` turns on
percent-encoding's `std`, which ferro-percent_encoding's library builds
with already. Cargo hashes a crate's features into the names of its
symbols, so no feature of form_urlencoded can be one an installer chooses,
as with rb-sys's. A workspace that depends on `ferro_form_urlencoded_dylib`
builds form_urlencoded with these features even where its other crates ask
for fewer, as urlpattern asks for `alloc` without the default.

## A gem that uses ferro-form_urlencoded

Another gem's extension or library uses this library when its build matches
the library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` copies it into a folder of its own, writes the
library crates it uses into it, builds it, and loads it with ferro-form_urlencoded
and without it. Such a gem uses ferro-magnus and ferro-percent_encoding
too, and does for each of ferro-rb_sys, ferro-bytes, ferro-magnus, and
ferro-percent_encoding what their design documents list. For
form_urlencoded it:

- holds `ferro_form_urlencoded_dylib` at `ext/ferro_form_urlencoded_dylib`
  and `ferro_form_urlencoded_core` at `ext/ferro_form_urlencoded_core`, the
  paths they have here, both copied from the ferro-form_urlencoded it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_form_urlencoded_dylib` and refers to it in its code;
- locks form_urlencoded and percent-encoding at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-form_urlencoded at its exact version, and requires
  `ferro/form_urlencoded` before its extension.

The paths matter: Cargo hashes them into the names of the wrapped types'
symbols and of the `Owned` iterators they hold
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types").

## What it doesn't do

- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
