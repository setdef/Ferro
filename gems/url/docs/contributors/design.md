<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-url

ferro-url binds url 2.5.9. This document holds
what spans the gem's files: how the Ruby and Rust halves share the work,
the proof that lets a builder change a `Url` without a copy, and what the
gem leaves unbound. Each function's reasons are in its comments, and the
contract a caller relies on is in `sig/`. Citations are `file:line` in
url 2.5.9, or in form_urlencoded 1.2.3 where they start with `fu:`.

## url's form_urlencoded

url re-exports the whole of form_urlencoded (`src/lib.rs:151`), and url's
API answers form_urlencoded's types: `query_pairs` a `Parse`,
`query_pairs_mut` a `Serializer`. So `Ferro::Url::FormUrlencoded` is
ferro-form_urlencoded's `Ferro::FormUrlencoded`, its binding of the crate,
and ferro-url binds no item of form_urlencoded itself. Three things are
url's, which the other gem cannot know:

- `Url#query_pairs` answers that gem's `Parse`: `ferro_url_core` makes the
  iterator over a copy of the URL, with url's own `query_pairs`, and the
  library's `NativeParse` wraps it.
- url implements `Target` for `UrlQuery` and `AsRef<str>` for `Url`, which
  `UrlQuery` and `Url` answer by the private methods that gem's design
  document gives
  ([`gems/form_urlencoded/docs/contributors/design.md`](../../../form_urlencoded/docs/contributors/design.md),
  "Target and AsRef<str>").
- `query_pairs_mut`'s block ends the serializer's loan with `drop(scope)`.

url re-exports neither idna nor percent-encoding, so neither has API here;
idna has ferro-idna.

## How the halves divide the work

Ruby holds the public API, and the extension a private `Native` module.
Two kinds of value wrap a native one, because each holds state that
Ruby cannot see or rebuild: a `Url` holds url's offsets, and an
`OpaqueOrigin` the number url keeps private. The hosts, origins, positions, and violations are
plain frozen Ruby values instead, which Ractors share as they are. Each
crosses to Rust as plain values, its variant's name and its fields, and
is rebuilt there for each crate call that needs it, so its `Debug` and `Display` texts and its order come
from url, not from a copy in Ruby that could drift.

## The crates

`ext/ferro_url_dylib` is a Rust `dylib` that depends on url from
crates.io, re-exports it, and defines the Ruby objects that stand for its
`Url` and `OpaqueOrigin` ("Wrapped types"). `ext/ferro_url` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_url_core` is the part of the native layer that
calls nothing in Ruby, an rlib: it catches url's panics, holds the lock a
`Url` sits behind and the changes it guards, the refusals of the inputs url
would panic on, the iterator over a URL's query, and the wait for a
lookup. Its unit tests drive url's real panics, and `cargo test` builds
them into a test binary that links url and nothing of Ruby's. The
extension can't have such tests, since it links magnus's shared library,
which leaves Ruby's C API for the process to supply (#554), as
ferro-idna's design document says of its crates
([`gems/idna/docs/contributors/design.md`](../../../idna/docs/contributors/design.md),
"The crates"). Test hooks, the other way to keep them, lost for the reason
that document gives. In the extension's build, rustc takes the rlib from
`ferro_url_dylib`, which links it, so the extension and every gem that
uses the library run one copy of it.

url uses idna, form_urlencoded, and percent-encoding, whose gems hold them
as shared libraries, so `ferro_url_dylib` takes each from its gem's
library by depending on that library's crate and referring to it, and the
crates below those come from their gems' libraries through them.
`extconf.rb` copies the library crates of every gem `needs.yml` lists into
`ext/`, and the patched magnus into `vendor/magnus_magnus`, and the gem
carries none of their libraries. `lib/ferro/url.rb` requires those gems
before the extension, on every system.

## Wrapped types

`NativeUrl` and `NativeOpaqueOrigin`, the types behind
`Ferro::Url::Native::Url` and `Native::OpaqueOrigin`, are defined in
`ferro_url_dylib`, so that a process holds one type record for each, and
every Ferro gem's extension that uses the library takes the values this gem
makes as url's ([ADR 010](../../../../docs/contributors/adr/010.md)), as
ferro-urlpattern's does. `test/test_sharing.rb` builds another
extension against the library and passes a `Url` both ways. A `NativeUrl`
holds the `UrlCell` of `ferro_url_core`, so another gem reads it under the
lock this gem changes it under, and keeps the rule in "Nothing of Ruby's
under a Url's lock". The library calls Ruby's C API through magnus as it
wraps a value: on macOS it leaves that API for the process to supply, as an
extension does, and on Windows it links Ruby's DLL, which rb-sys's build
script reports to a crate that depends on rb-sys by name, as
ferro-percent_encoding's library does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"How the libraries are linked").

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is `@rpath/libferro_url_dylib.dylib`,
  and the extension carries an rpath of `@loader_path`.
- Windows: `lib/ferro/url.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

## A gem that uses ferro-url

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-url and without
it. Such a gem uses every gem `needs.yml` lists, and does for each what its
design document lists. For url it:

- holds `ferro_url_dylib` at `ext/ferro_url_dylib` and `ferro_url_core` at
  `ext/ferro_url_core`, the paths they have here, since Cargo hashes a
  path into the names of the wrapped types' symbols and of the `UrlCell`
  a `Url` holds, both copied from the ferro-url it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_url_dylib` and refers to it in its code;
- takes and makes a URL as `ferro_url_dylib::NativeUrl`;
- reaches the `NativeUrl` of a `Ferro::Url::Url`, and puts one into a new
  `Url`, by the private methods `native` and `initialize_native`, as
  ferro-urlpattern does;
- asks url for no feature the library lacks;
- locks url and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-url at its exact version, and requires `ferro/url` before
  its extension.

## Url is an entity

url's setters change a `Url` in place, so `Ferro::Url::Url` is an
object that holds a native `Url`, not a value, and every change must
leave the native `Url` whole.
A setter runs on a copy it can put back (`change_or_restore`), since
url's checks miss two ways a change can leave broken offsets: a
panic part way, and plain `u32` arithmetic that wraps past 4 GiB in a
release build.

A `PathSegmentsMut` or `Serializer` operation copies the `Url` only when
its result could pass `LONGEST` (`change_within`). A caller runs these in a
loop to build a path or a query, and a copy each time would make the
loop cost the square of the URL's length, where url's loop costs what it
writes (`test_scaling.rb`). Running without a copy is sound only because
of what url's and form_urlencoded's source allows these operations to
do:

- They panic in two places only: url's `to_u32(..).unwrap()` of a
  length (`src/parser.rs:1751-1757`, called at `src/lib.rs:1610`,
  `:1709`, `:1804`, and `src/path_segments.rs:52`), and a `String` that
  grows past what its capacity can hold.
- form_urlencoded's `Serializer` only pushes onto its target, and cuts
  it only at its start (`fu:src/lib.rs:135-163`, `:236-385`).
- url's `PathSegmentsMut` checks each offset against the serialization's
  length before it slices (`src/path_segments.rs:77-234`), and writes
  each segment through `parse_path`, which percent-encodes `/`, `\`, `?`,
  and `#` in that context (`src/parser.rs:1172-1364`). So the `unwrap` in
  `pop_path` always finds its `/` (`src/parser.rs:1403-1415`).

`PathOperation::growth` in `native_url.rs`, and `Operation::growth` and
`Encodings::growth` in ferro-form_urlencoded's `ferro_form_urlencoded_core`,
bound what an operation adds, so an
operation whose bound keeps the URL within `LONGEST` reaches neither
panic. Before binding a release that changes `PathSegmentsMut`,
`parse_path`, `query_pairs_mut`, or form_urlencoded's `Serializer`, read
these places again: a panic in an operation that ran without a copy would
leave its change half made, and no test can show that it cannot happen.

## Nothing of Ruby's under a Url's lock

The lock around a native `Url` is held only around url's work, and that
work never calls a Ruby method, allocates a Ruby object, or looks up a
class. A Ruby call can switch threads, and an allocation can start a
garbage collection that waits for every Ractor; either one, while
another thread or Ractor waits in the lock, hangs the process past
SIGTERM.

Three paths must still run Ruby code in the middle of url's work, and
each keeps the rule differently:

- The `ParseOptions` callbacks run while url parses a new `Url` against
  a copy of the base, and `socket_addrs`'s port callable runs in Ruby
  before url's lookup, which reads a copy; no lock is held for either.
- A `Serializer`'s encoding override runs in Ruby for every name and
  value before the native call, and `UrlQuery` gets the answers, which
  form_urlencoded takes from a queue under the lock
  ([`gems/form_urlencoded/docs/contributors/design.md`](../../../form_urlencoded/docs/contributors/design.md),
  "How the halves divide the work").
- Work under the lock returns Rust values, a `Failure` for an error and
  a `Host<String>` for a host, and the Ruby exception or value is built
  once the lock is released.

A new call from the native layer into Ruby takes one of these paths.

## Builders that borrow a Url

url's `PathSegmentsMut` and the `Serializer` of `query_pairs_mut` borrow
the `Url` mutably and put back the rest of its serialization when they
drop (`src/path_segments.rs:70-75`, `src/lib.rs:3223-3230`). Ruby has no
borrow and no drop at the end of a scope, so the Ruby `PathSegmentsMut` and
`UrlQuery` hold the Ruby `Url`, and each operation runs a whole cycle under
the lock:
make the Rust value, run the one operation, drop it. That gives what one
long-lived Rust value gives, because each operation changes only the
path or the query, and each drop puts back the same suffix. Between
calls the `Url` is whole, where Rust would not let a caller look at it.

The block that `path_segments_mut` and `query_pairs_mut` take ends the
builder's use, and does not hold the Rust value open until it ends:
holding it would hold the `Url`'s lock across the block's Ruby code.

## Inputs url panics on

magnus turns a panic into Ruby's uncatchable `fatal`, so every call into
url runs under `catch_unwind`, and the gem refuses first each panic a
Ruby caller can reach, as the error rule in
[`translation.md`](../../../../docs/contributors/design/translation.md)
asks. The refusals are spread across both halves:

| Input | Where Rust panics | Ruby raises | Refused in |
|---|---|---|---|
| a slice whose start falls after its end | std's string slicing, through `src/slicing.rs:34-39` | `RangeError` | `backward`, `native_url.rs` |
| a slice at a password position of a URL that ends at its `//`, such as `x://` | `src/slicing.rs:145`, `:154` | `RangeError` | `past_the_end`, `native_url.rs` |
| `debug` on a `PathSegmentsMut` over a URL with a query or a fragment | url's `Debug`, which slices by offsets the builder cut away | `ArgumentError` | `guard_debug_panic`, `native_url.rs` |

One panic cannot be refused first: a change whose result is 4 GiB or
more reaches url's `to_u32(..).unwrap()`, and no check before the call
can find the result's length without running url's encoding. So `Panic::into_error` in `lib.rs`, the one
place a caught panic becomes a Ruby exception, raises url's
`ParseError::Overflow` for that panic's message, and the `Url` is put
back as it was.

## Ractors

A value reaches another Ractor by one of three routes, which several
files take part in:

- A frozen value whose crate type is `Send` and `Sync` is shared as it
  is: the hosts, origins, positions, violations, a `ParseOptions` without
  callbacks, and a frozen `Url`.
- A `Url` that is not frozen is copied, as a Rust caller hands a clone to
  another thread. Ruby 4.0 copies through `initialize_copy`, and Ruby 4.1
  through the native value's `_dump_data` and `_load_data` (`copy.rs`).
  Ruby 4.1 allocates the native object before it loads a copy, and an
  allocator cannot raise, so `init` parses the placeholder the allocator
  clones once, as the extension loads (`prepare` in `native_url.rs`).
- A value whose crate type has no `Clone` is refused. A builder holds a
  `Native::NoClone`, which has no hook, so Ruby 4.1 refuses the object
  that holds it (`lib.rs`).

## Dependencies

The extension depends on `ferro_url_dylib`, `ferro_url_core`, and the
library crates of ferro-form_urlencoded, whose `Serializer` the native
layer drives over url's `UrlQuery` and whose iterator it wraps a URL's query
in, ferro-magnus, and ferro-rb_sys, for `rb_ext_ractor_safe`, which magnus
does not wrap, and `rb_thread_call_without_gvl`, which magnus wraps only
under its `gvl` feature. magnus's library is built with `bytes`, for a String's bytes whatever its encoding, and
`rb-sys`, for `protect`, which `gvl.rs` needs
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"magnus's features").

## What the gem does not bind

The gem binds every public item of url 2.5.9, with form_urlencoded as
ferro-form_urlencoded binds it, and defers nothing. These items are outside url's public API, so they
are not part of what the gem binds:

| url 2.5.9 | Citation | Why |
|---|---|---|
| `Url::check_invariants` | `src/lib.rs:680-808` | `#[doc(hidden)]`: "For internal testing, not part of the public API." |
| the `quirks` module, `InternalComponents`, and `internal_components` | `src/lib.rs:222-223`; `src/quirks.rs:19-328` | `#[doc(hidden)]` |
| `Url::serialize_internal`, `Url::deserialize_internal`, and serde's `Serialize` and `Deserialize` for `Url` and `Host` | `src/lib.rs:2608-2691`, `:2898-2941`; `src/host.rs:44` | exist only with the `serde` feature, which the gem drops |
| the `pub` items of url's private `parser` module, `url_origin`, and `path_segments::new` | `src/parser.rs`, `src/origin.rs`, `src/path_segments.rs` | no caller outside url can reach them |

url gates `socket_addrs`, `from_file_path`, `from_directory_path`, and
`to_file_path` on `cfg(any(unix, windows, redox, wasi, hermit))`
(`src/lib.rs:1331-1338`, `:2541-2550`, `:2589-2598`, `:2714-2723`).
Ruby runs only on Unix and Windows, so every system the extension builds
on has all four, and the gem defines them everywhere, with no platform
check and no platform signature file.

### Cargo features

url has four features (`Cargo.toml`, `[features]`). `ferro_url_dylib`
holds url as a shared library, and Cargo hashes a crate's features into
the names of its symbols, so the gem offers none
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)):

- `std`, the default, is built in: it gives `socket_addrs` and the
  file-path functions.
- `serde` is dropped, as reaching only Rust
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
  The text serde writes for a `Url` is its `as_str`, which `Url.parse`
  reads.
- `expose_internals` is not offered: it adds only `InternalComponents`
  and `internal_components` to the hidden `quirks` module.
- `debugger_visualizer` cannot be built from the published crate: it
  embeds `../../debug_metadata/url.natvis` (`src/lib.rs:145-149`), a file
  of url's repository that the crates.io package leaves out. It would add
  no Ruby API either: it only tells a Windows debugger how to show a
  `Url`.
