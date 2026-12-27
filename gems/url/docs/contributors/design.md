<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-url

ferro-url binds url 2.5.9 and form_urlencoded 1.2.3. This document holds
what spans the gem's files: how the Ruby and Rust halves share the work,
the proof that lets a builder change a `Url` without a copy, and what the
gem leaves unbound. Each function's reasons are in its comments, and the
contract a caller relies on is in `sig/`. Citations are `file:line` in
url 2.5.9, or in form_urlencoded 1.2.3 where they start with `fu:`.

## One gem for url and form_urlencoded

url re-exports the whole of form_urlencoded (`src/lib.rs:151`), and
url's API answers form_urlencoded's types: `query_pairs` a `Parse`,
`query_pairs_mut` a `Serializer`. So form_urlencoded is part of url's
public API, and ferro-url binds it as `Ferro::Url::FormUrlencoded`, from
a copy of its own. ferro-form_urlencoded carries the crate as a shared
library for other gems' extensions and binds no item yet (#528 moves
ferro-url onto it). url re-exports neither idna
nor percent-encoding, so neither has API here; idna has ferro-idna.

## How the halves divide the work

Ruby holds the public API, and the extension a private `Native` module.
Three kinds of value wrap a native one, because each holds state that
Ruby cannot see or rebuild: a `Url` holds url's offsets, an
`OpaqueOrigin` the number url keeps private, and form_urlencoded's
iterators their place. The hosts, origins, positions, and violations are
plain frozen Ruby values instead, which Ractors share as they are. Each
crosses to Rust as plain values, its variant's name and its fields, and
is rebuilt there for each crate call that needs it, so its `Debug` and `Display` texts and its order come
from url, not from a copy in Ruby that could drift.

## The crates

`ext/ferro_url` is the extension Ruby loads, a `cdylib`, and
`ext/ferro_url_core` is the part of the native layer that calls nothing in
Ruby, an rlib the extension links: it catches url's panics, holds the lock
a `Url` sits behind and the changes it guards, the refusals of the inputs
url and form_urlencoded would panic on, the iterators, and the wait for a
lookup. Its unit tests drive url's real panics, and `cargo test` builds
them into a test binary that links url and nothing of Ruby's. The
extension can't keep such tests once it links magnus's shared library,
which leaves Ruby's C API for the process to supply (#554), as ferro-idna's
design document says of its crates
([`gems/idna/docs/contributors/design.md`](../../../idna/docs/contributors/design.md),
"The crates"). Test hooks, the other way to keep them, lost for the reason
that document gives.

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
`Encodings::growth` in `form.rs`, bound what an operation adds, so an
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
  value before the native call, in the order form_urlencoded encodes
  them, and form_urlencoded takes the answers from a queue (`Encodings`
  in `form.rs`). A `Serializer` over a String target takes the same path,
  though no lock is held there, so both kinds of target share one.
- Work under the lock returns Rust values, a `Failure` for an error and
  a `Host<String>` for a host, and the Ruby exception or value is built
  once the lock is released.

A new call from the native layer into Ruby takes one of these paths.

## Builders that borrow a Url

url's `PathSegmentsMut` and the `Serializer` of `query_pairs_mut` borrow
the `Url` mutably and put back the rest of its serialization when they
drop (`src/path_segments.rs:70-75`, `src/lib.rs:3223-3230`). Ruby has no
borrow and no drop at the end of a scope, so the Ruby builders hold the
Ruby `Url`, and each of their methods runs a whole cycle under the lock:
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
| `clear` on a String target from a start inside a character | std's `String::truncate` (`fu:src/lib.rs:236-239`) | `ArgumentError` | `truncate`, `serializer.rb`; `clear_refusal`, `form.rs` |
| `debug` on a `PathSegmentsMut` over a URL with a query or a fragment | url's `Debug`, which slices by offsets the builder cut away | `ArgumentError` | `guard_debug_panic`, `native_url.rs` |
| any call on a finished `Serializer` | `fu:src/lib.rs:339-344`, `:353-358` | `IOError` | `serializer.rb` |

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
- A `Url` that is not frozen, and a `Parse`, are copied, as a Rust
  caller hands a clone to another thread. Ruby 4.0 copies through
  `initialize_copy`, and Ruby 4.1 through the native value's
  `_dump_data` and `_load_data` (`copy.rs`), and, for the `Parse`
  Enumerator around its native value, `marshal_dump` and `marshal_load`
  (`parse.rb`). Ruby 4.1 allocates the native object before it loads a
  copy, and an allocator cannot raise, so `init` parses the placeholder
  each allocator clones once, as the extension loads (`prepare` in
  `native_url.rs` and `iter.rs`).
- A value whose crate type has no `Clone` is refused. A builder holds a
  `Native::NoClone`, which has no hook, so Ruby 4.1 refuses the object
  that holds it (`lib.rs`); `ByteSerialize` and `ParseIntoOwned` define
  no hook at all.

## Dependencies

The extension depends on url `=2.5.9` with its default features;
form_urlencoded `=1.2.3`, the release url depends on, named because the
native layer drives a `Serializer` over a String target and over url's
`UrlQuery` itself; magnus 0.9.4, with `bytes` for a String's bytes
whatever its encoding and `rb-sys` for `protect`, which `gvl.rs` needs;
and rb-sys 0.9.130, for `rb_ext_ractor_safe` and
`rb_thread_call_without_gvl`, which magnus does not wrap.

## What the gem does not bind

The gem binds every public item of url 2.5.9 and form_urlencoded 1.2.3,
and defers nothing. These items are outside url's public API, so they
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

url has four features (`Cargo.toml`, `[features]`):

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

form_urlencoded's two features, `std`, its default, and `alloc`, which
`std` turns on (`fu:Cargo.toml`, `[features]`), are both built in.
