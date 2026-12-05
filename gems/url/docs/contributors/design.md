<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-url

ferro-url binds url, the Rust crate that parses, resolves, and
serializes URLs by the WHATWG URL Standard, and form_urlencoded, which
url re-exports. This document explains the gem to the people who change
it: how its Ruby and Rust halves divide the work, why each translation
from Rust is the one it is, where the traps are, and what the gem leaves
unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md); this document records how
ferro-url applies them and the cases they leave to the gem.

Ruby's `URI` parses by RFC 3986, so it accepts and refuses other strings
than a browser does, and has no WHATWG setters, no IDNA, no origin, and
no `application/x-www-form-urlencoded` serializer with url's encodings.
So url does not duplicate Ruby's standard library, and a Ruby program
that must agree with a browser, or with a Rust program that uses url,
needs it ([`repository.md`](../../../../docs/contributors/design/repository.md), "Which crates, in which
gem").

## Sources

The gem binds url 2.5.9 and form_urlencoded 1.2.3, the latest releases.
To read them, run `cargo metadata --format-version 1` in `gems/url` and
open the directory of each package's `manifest_path`; `Cargo.lock` pins
them, with idna 1.1.0, which url parses hosts with, and percent-encoding
2.3.2, which holds url's encode sets. magnus 0.9.4, from the gem's
`vendor/magnus_url`, and rb-sys 0.9.130 are the versions every Ferro gem
locks.

Citations are `file:line` in url 2.5.9, or in form_urlencoded 1.2.3
where they say `fu:`, unless they name another crate. url and
form_urlencoded are `MIT OR Apache-2.0`, "Copyright (c) 2013-2025 The
rust-url developers" and "Copyright (c) 2013-2016 The rust-url
developers" (their `LICENSE-MIT`), so the gem's code is too, and prose
or code taken from them sits between SPDX snippet comments with those
lines.

## One gem for url and form_urlencoded

url re-exports the whole form_urlencoded crate (`src/lib.rs:151`), and
url's API answers form_urlencoded's types: `query_pairs` a `Parse`,
`query_pairs_mut` a `Serializer`. So `url::form_urlencoded` is part of
url's public API, and the gem binds it as `Ferro::Url::FormUrlencoded`.
url does not re-export idna or percent-encoding, so neither has API
here. idna has a separate gem, ferro-idna, and the extension links a
second copy of idna, which is harmless ([ferro-idna's design](../../../idna/docs/contributors/design.md), "Why idna
is a separate gem").

## How the halves divide the work

Ruby holds the public API: every class, constant, RDoc, and RBS
signature. The extension defines one private module,
`Ferro::Url::Native`, holding a function per url call and the wrapped
types: `Native::Url`, which owns a `url::Url` behind a `Mutex`;
`Native::OpaqueOrigin`; `Native::Parse` and `Native::ByteSerialize`,
form_urlencoded's iterators; and `Native::Snapshot`, which carries a
copy to another Ractor ("Ractors"). A second private module,
`Arguments`, converts between the Ruby values and what the native layer
takes.

Values that url derives as plain data cross as Arrays and become Ruby
values on the Ruby side: a host is `[variant, value]`, with an IP
address as its number, and an origin is `["Opaque", native]` or
`["Tuple", scheme, host, port]` (`values.rs`). Enum values cross as
their variant names, which the native layer matches back to the Rust
variant. Operations of the two borrowing builders cross as
`[name, args...]` (`PathOperation` in `native_url.rs`, `Operation` in
`form.rs`).

The native layer raises an exception of a nested class, such as
`ParseError::RelativeUrlWithoutBase`, by walking the path under
`Ferro::Url` with `const_get` on plain values, since magnus's `RModule`
refuses a class at the first nested step ([ferro-idna's design](../../../idna/docs/contributors/design.md), "How the
halves divide the work", has the citation).

## Url is an entity

Rust's setters change a `Url` in place, so `Ferro::Url::Url` is a class
whose object holds a native `Url`, not a value. Ruby code never makes
one with `new`: a native function makes the native value, running url
under `catch_unwind`, and `Arguments.url` allocates the Ruby object
around it. `Native::Url` has an allocator only for the copy Ruby 4.1
makes for another Ractor ("Ractors"). `dup` and `clone` copy the native
value, as url's `Clone` does.

A frozen `Url` refuses every setter with `FrozenError`, as a frozen Ruby
object does. Freezing it, or cloning a frozen one, freezes its native
value too, and every native setter refuses a frozen native value through
magnus's `check_frozen` (magnus 0.9.4 `value.rs:1064-1072`), which works
like Ruby's `rb_check_frozen` but sets no `FrozenError#receiver`. So
even the private methods cannot reach a frozen `Url` through another
Ruby object that holds the same native value. The Ruby class's check
raises first, with the receiver set.

Every mutation runs under `catch_unwind`, on the native value. A panic
in the middle of a change leaves the `Url` as it was before, and so does
a change that leaves it longer than `u32::MAX`, so a `Url` never holds
broken offsets. The `Mutex` recovers from poisoning for the same reason:
the value it guards is always whole.

A setter runs on the value with a copy taken before
(`change_or_restore`), which goes back if url panics. The setters run
url's parser over the caller's text, through code paths that the gem does
not prove free of panics.

A change can also break offsets with no panic. url keeps each offset as
a `u32`, and some changes move offsets with plain `u32` arithmetic after
checking one length: `restore_after_path` (`src/lib.rs:1803-1817`),
which `set_path` and the drop of a `PathSegmentsMut` run, checks the
path's new end, then adds to the query's and the fragment's offsets. A
release build does not check that arithmetic, so a path that ends within
`u32::MAX`, before a query and a fragment that carry the URL past it,
wraps those offsets, and the `Url` answers wrong bytes or panics on
later reads (setdef/Ferro#286). The setters of the port, host,
password, username, and scheme adjust offsets the same way, and wrap
only for a `Url` already within a few bytes of 4 GiB. Every offset is at
most the serialization's length, so a serialization of at most
`u32::MAX` bytes holds none that wrapped, and no check beyond its
length is needed. After a change that ran on a copy,
`change_or_restore` reads the length, and past `u32::MAX` it puts the
copy back and raises `ParseError::Overflow`, as `Url.parse` does for a
URL of that length, and as it does for url's panic at the same length. A
change that took no copy cannot reach the check, since its length plus
the most it adds stays within the bound, as the next paragraphs show.
Tests drive it with a `Url` of 4 GiB each: through `set_path` and
`path_segments_mut` in Ruby, where the gem is a release build and the
offsets wrap, and through `set_fragment` in Rust, which makes the `Url`
too long with no offset to wrap, since a debug build panics at the
addition instead. Rust's tests of 4 GiB hold a lock, so that one runs at
a time. Each of Ruby's runs in a child that ends before the next begins,
under the gate's memory lock (`docs/contributors/design/gate.md`, "Tests
that hold gigabytes"). It holds the `Url` and the gem's copy of it, about
8 GB, and passes zero bytes, which url encodes to `%00`, so that the
Strings the test builds cost almost nothing beside those.

A `PathSegmentsMut` or `Serializer` operation copies nothing unless its
result could pass 4 GiB (`change_within`). A caller runs these in a
loop, to build a path or a query, and a copy costs the URL's length, so a
loop of n operations that each copied would cost n times the URL's
length, where url's loop costs what it writes. By url's and
form_urlencoded's source, such an operation can panic in two ways only:
where url converts a length with `to_u32(..).unwrap()`
(`src/parser.rs:1751-1757`, called at `src/lib.rs:1610`, `:1709`,
`:1804`, and `src/path_segments.rs:52`), and where a `String` grows past
what its capacity can hold. form_urlencoded's `Serializer` writes through
`byte_serialize`, `push`, and `truncate` at its start, which follows the
query's `?` (`fu:src/lib.rs:135-163`, `:236-385`). url's
`PathSegmentsMut` slices and cuts only after checking an offset against
the serialization's length (`src/path_segments.rs:77-234`), and writes
each segment through `parse_path` in its segment-setter context
(`src/parser.rs:1172-1364`), which percent-encodes `/`, `\`, `?`, and
`#` there as any other text. So each slice starts either after the `/`
that begins every nonempty path of a URL `path_segments_mut` accepts,
or at a length read before url wrote percent-encoded ASCII, and the
`unwrap` in `pop_path` finds that `/` (`src/parser.rs:1403-1415`).

So before the call the gem counts the most the operation can add: three
bytes for each byte of each text, the most percent-encoding writes, with
an encoding override's answers counted the same way, and a few bytes for
each separator and slash (`Operation::growth`, `PathOperation::growth`).
When the URL's length plus that count stays within `u32::MAX`, and on a
32-bit system within `isize::MAX / 2`, where a `String` that doubles its
capacity panics first, neither panic can happen, and the operation runs
with no copy; otherwise it runs on a copy, as a setter does. Rust tests
check each count against what url writes, for texts whose every byte it
percent-encodes and for the segments url rewrites (dots, drive letters,
tabs). The proof holds for url 2.5.9 and form_urlencoded 1.2.3. Before
the gem binds a release that changes `PathSegmentsMut`, `parse_path`,
`query_pairs_mut`, or form_urlencoded's `Serializer`, read the proof
again: a panic there with no copy would leave the change half made.

## Nothing of Ruby's under a Url's lock

The lock around a native `Url` is held only around url's work, and that
work touches nothing of Ruby's: no method call, no allocation, no class
lookup. A Ruby method call checks interrupts and can switch threads
(Ruby v4.0.9 `vm_eval.c:319`), and an allocation can start a garbage
collection that waits for every Ractor. If either happens while one
thread holds the lock, another thread or Ractor blocked in that lock
keeps the VM from giving the holder the GVL back or from finishing the
collection, and the process hangs past SIGTERM.

So `NativeUrl::read` and `mutate` take closures that return Rust values
and a Rust `Failure`: url's `ParseError`, an `Err(())` named by its
function, a message, or a panic. The Ruby value or exception is built
after the lock is released, a class lookup included. A host crosses as
its owned `Host<String>`, copied under the lock. The parse callbacks and
`socket_addrs` run Ruby code in the middle of url's work, so they run on
a copy of the `Url`, with no lock held, and a `Serializer`'s encoding
override runs before the lock is taken ("ParseOptions and callbacks").
`test_contention.rb` runs two threads raising and reading on one `Url`,
and four Ractors reading one shared `Url`, in a child killed after 40
seconds; each pattern hangs the process if an exception is built, or a
host allocated, under the lock.

## Errors

### ParseError

`ParseError < StandardError` has a subclass per variant, `EmptyHost` to
`Overflow`, whose message is url's `Display` text
(`src/parser.rs:87-98`), typographic apostrophe in "doesn’t" included.
Rust tests in `values.rs` pin each text. `ParseError` is
`#[non_exhaustive]`, so a variant a later url adds raises the base class
with url's text until the gem gives it a class. The native layer builds
that exception through the class's private `reported`, which keeps url's
`Debug` text for `ParseError#debug`, as `SyntaxViolation.reported` keeps
a violation's; a `ParseError` made with `new` stands for no variant, and
its `debug` is `nil`. The Ruby class also
holds the texts, so that `ParseError::EmptyHost.new` has url's message
as a raised one does; the tests compare the two.

`ParseError` derives `PartialEq` and `Eq` (`src/parser.rs:55`) and no
`Hash`, and no variant has a field, so `ParseError#==` answers whether the
other object is an instance of the same variant class. A variant the gem
has no class for raises the base class, so two of them would compare
equal by class alone; `==` also compares their `debug`, url's name for
the variant, which every instance of one subclass shares. Ruby's
`Exception#==` would also compare messages and backtraces, and two
`EmptyHost`s raised on different lines would differ. `eql?` and `hash`
stay Ruby's, since url derives no `Hash` for them to follow.

`ParseError.from` is url's `From<idna::Errors> for ParseError`
(`src/parser.rs:100-104`), which drops the `Errors` and answers
`IdnaError`. idna is not url's own type, and url does not re-export it,
but ferro-idna binds the idna release that url links, so the impl is
bound, as the translation table's row for an impl converting into or from
another crate's type has it
([`translation.md`](../../../../docs/contributors/design/translation.md),
"Deprecated, hidden, and private items"), and `ParseError.from` is that
row's example. ferro-idna binds `Errors` as `Ferro::Idna::Errors`. This gem
does not depend on ferro-idna, and no gem's Rust can take another gem's
wrapped value (ADR 003), so `from` takes the value as a Ruby object and
recognizes it by its class name, as
[`repository.md`](../../../../docs/contributors/design/repository.md),
"Window handles between gems", has ferro-rfd take a handle: any object
whose class or an ancestor is named `Ferro::Idna::Errors` converts, and
anything else raises `TypeError`. `from` reads nothing from the value,
since the crate's conversion drops it, so it calls no method of
ferro-idna's. The test loads `Errors` from `gems/idna`, which a checkout
of the repository always has beside this gem, since the class needs no
native code to be made. `test_url_locks_what_ferro_idna_locks` keeps the
two gems on one idna release ("Builds and dependencies").

url implements std's `Error` for `ParseError` with an empty body, twice,
for `std` and for `core` (`src/parser.rs:82`, `:85`), so the trait's
defaults answer. The gem binds it by the translation table's row for
std's `Error` on a type the crate defines. `source` answers `nil`, since
no variant holds an error. `description` answers std's text,
`description() is deprecated; use Display`, and warns as the gem's
deprecated `into_string` does ("Conversions"): `warn` with
`uplevel: 1` and `category: :deprecated`, and the note in Ruby's terms,
"use #to_s", since Rust's `Display` is `to_s`. `cause` is Ruby's
`Exception#cause`, which the gem leaves alone.
The native layer calls the three methods on the crate's value for the
variant, as `debug` does (`parse_error_std`), and the base class, which
stands for a variant the gem has no class for, answers as any variant
does, since the impl is the same for every one. An impl that answered an
error from `source` or `cause` would raise the gem's base `Error`, naming
it, since the gem has no Ruby value for one. A Rust test pins the
defaults for each variant. Overriding `Exception#cause` to answer `source`
was weighed and lost: it would change what every `raise` inside a
`rescue` sets.

### Error, for Result<_, ()>

Nine of `Url`'s functions return `Result<_, ()>`: `set_port`,
`set_ip_host`, `set_password`, `set_username`, `set_scheme`,
`path_segments_mut`, `from_file_path`, `from_directory_path`, and
`to_file_path`. The `Result<T, ()>` row of the translation table
([`translation.md`](../../../../docs/contributors/design/translation.md), "Errors") has each raise the
gem's base `Error`, `Ferro::Url::Error < StandardError`, whose message
carries the function's name, `url::Url::set_port returned Err(())`,
since `()` has no text. Returning `false` or `nil` would let a failed
setter pass unnoticed where Rust's compiler warns, since these results
are `#[must_use]`. `Error` also carries a panic inside url that the gem does
not refuse first, as `url panicked: <message>`, except url's panic for a
URL of 4 GiB or more, which raises url's `ParseError::Overflow`
("Inputs url panics on"). It is not a `ParseError`, which stays url's
error.

### Inputs url panics on

magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so every call into url runs under
`catch_unwind`, and the panics a Ruby caller can reach are refused
first, with Ruby's classes and the panic's text, as the error rule in
[`translation.md`](../../../../docs/contributors/design/translation.md) has it. Each is driven against the
real panic by a Rust test. The trait impls the gem calls on url's values
outside a `Url`'s `read` or `mutate` (`Debug`, `Display`, `Clone`,
`PartialEq`, and `Hash`, for the error texts, the copies a call takes,
and `OpaqueOrigin`'s equality) run under it too, through wrappers in
`lib.rs` (`debug_text`, `cloned`, and the rest), as does
`SyntaxViolation::description`. None of them can panic, by url's source,
so a Rust test drives each wrapper with a value whose impls do.

| Input | Where Rust panics | Ruby raises |
|---|---|---|
| a slice whose start falls after its end | std's string slicing, through url's `Index<Range<Position>>` (`src/slicing.rs:34-39`) | `RangeError`, `byte range starts at 21 but ends at 19` |
| a slice that has `BeforePassword` or `AfterPassword` at either end, of a URL with an authority and nothing after its `//`, such as `x://` | url reads `byte_at(username_end)` where `username_end` is the serialization's length (`src/slicing.rs:145`, `:154`; `src/lib.rs:2770-2772`) | `RangeError`, `index out of bounds: the len is 4 but the index is 4` |
| `clear` on a `Serializer` whose start is inside a character | std's `String::truncate` (`fu:src/lib.rs:236-239`) | `ArgumentError`, `assertion failed: self.is_char_boundary(new_len)` |
| `debug` on a `PathSegmentsMut` over a URL with a query or a fragment, where url's `Debug` slices out of bounds | url's `Debug` ("PathSegmentsMut's Debug") | `ArgumentError`, std's slicing text |
| any call on a finished `Serializer` | `fu:src/lib.rs:339-344`, `:353-358` | `IOError`, `url::form_urlencoded::Serializer finished`, or `double finish` |

A refusal comes before url runs, so Rust's panic hook never prints it.
The other panics need broken internal offsets, which "Url is an entity"
rules out, or a change whose result is 4 GiB or more.

A setter, a `PathSegmentsMut` call, or a `Serializer` call on a
`UrlQuery` whose result is 4 GiB or more reaches url's
`to_u32(..).unwrap()` (`src/parser.rs:1751-1757`; `src/lib.rs:1610`,
`:1646`, `:1709`, `:1768`, `:1804`, `:1920`, `:2102`, `:2111`, `:2220`,
`:2315`, `:2481`; `src/path_segments.rs:52`). No check before the call
can know the result's length, since percent-encoding grows the input
by a factor that depends on its characters, and the check would have
to run url's encoding to find it. So the gem lets url panic, and,
by the error rule's third bullet, the caught panic, known by its whole
message (``called `Result::unwrap()` on an `Err` value: Overflow``,
std's text with the `Debug` of url's `ParseError::Overflow`), raises
`ParseError::Overflow` with url's text: the error url returns for a
parse whose result would be as long. `Panic::into_error` in `lib.rs`
is the one place a caught panic becomes a Ruby exception, so every call
gets this. The Url is put back as it was, as for any panic: a change
whose result could pass 4 GiB runs on a copy ("Url is an entity").
`a_change_to_4_gib_panics_with_the_overflow_the_gem_raises` drives the
real panic, on every system: it appends 256 pairs of 16 MiB to a
query, one at a time, so that only the serialization holds 4 GiB, and
passes `change_within` the gem's count for those pairs, so
`change_within` takes the copy. A
system with less memory free than that fails it, since a test that
skipped there would leave its branches uncovered on that system.

## Values

`Host` and `Origin` are Ruby modules, and each of their variants is a
class that includes one. Every variant is a tuple variant
(`src/host.rs:46-63`, `src/origin.rs:58-64`), so its fields are
positional, as the translation table's tuple-variant row has it: `new`
takes them by position, and `deconstruct` and `to_a` give them back, so
`in Host::Domain[domain]` reads as Rust's pattern does. The variants are
plain frozen classes, not `Data`, for the reason
[ferro-time's design](../../../time/docs/contributors/design.md), "Items and components", gives: `Data` puts a name
on every member, in its readers, keyword `new`, `to_h`,
`deconstruct_keys`, `with`, and `inspect`, and url's authors gave these
fields no names. The names
in url's method bodies (`Host::Domain(domain)` in `to_owned`,
`src/host.rs:66-75`) are local bindings, no part of url's API. A private
module, `TupleVariant`, holds and freezes the fields and gives each
variant its copies and Marshal hooks. The public `Host` and `Origin`
modules, which each variant includes after it, define the methods that
read and compare the fields (`deconstruct`, `to_a`, `==`, `eql?`, and
`hash`), the two modules each a copy of the same five lines. They are
the only way to read a variant's fields, so they need reference entries,
and RDoc documents no private module; RBS parity refuses a signature on
a class for a method only an included module defines, so the entries
sit on `Host` and `Origin`, beside the rest of what a host and an origin
answer.

`new` refuses a field Rust's type checker would refuse, with the class
Ruby raises for a wrong type, and holds what Rust holds, frozen: a
domain or scheme as UTF-8 text, through the conversion every text
argument goes through (`Native.text`), a port through magnus's `u16`
conversion (`Native.u16`), and an `IPAddr` as a copy of its address
alone. An `IPAddr` can hold a prefix length or a zone ID, which Rust's
`Ipv4Addr` and `Ipv6Addr` cannot, so the copy drops them, and `eql?` and
`hash` then agree with `==`. Since every field is frozen when it is
held, every host and origin is deeply frozen and shareable, whether the
gem made it or a caller did, and a caller's String or `IPAddr` stays the
caller's, as Rust's move leaves nothing aliased. `Host`'s
derived `Ord` (`src/host.rs:45`) orders `Domain` before `Ipv4` before
`Ipv6`, then by value, and the gem asks url for it: `Host#<=>` is a
native call, with `Comparable`. `Comparable` defines `==` through `<=>`,
so `Host` defines `==` itself, comparing the fields as url's
`PartialEq` does, and `Comparable` supplies only the order.

`OpaqueOrigin`'s one field is private (`src/origin.rs:115-117`), so the
Ruby value holds the native one, made only by `Origin.new_opaque` and
`Url#origin`, and `==`, `eql?`, and `hash` are url's `PartialEq` and
`Hash` through native calls. Two opaque origins are equal only when one
is a copy of the other. Ruby's `dup` answers an unfrozen object even for a
frozen one, so `OpaqueOrigin#initialize_copy` freezes the copy, as the
variants' does, and a copy is as shareable as its original.

`Position` and `SyntaxViolation` are classes whose instances are
frozen constants, one per variant, with `new` private.
`SyntaxViolation#description` and `#to_s` are url's text.
`SyntaxViolation` derives `PartialEq` and `Eq` (`src/parser.rs:112`), so
`==` compares the variant, by its `Debug` name, which for the constants
is identity. It is `#[non_exhaustive]` (`src/parser.rs:113`), so a later
url may report a variant the gem has no constant for. The native
callback hands Ruby each violation's `Debug` name and its description,
and `SyntaxViolation.reported` answers the constant of that name, or a
new frozen `SyntaxViolation` holding both, so the callback still gets
the value, where a lookup alone would raise `NameError` out of the
parse. Rust cannot list a non-exhaustive enum's variants, so
`test_the_gem_names_every_syntax_violation_url_declares` reads the
variants from url's `src/parser.rs`, at the version `Cargo.lock` pins, as
the conformance tests read url's data ("Conformance tests"), and fails
when url declares one the gem has no constant for. `Position` derives only `Copy`,
`Clone`, and `Debug` (`src/slicing.rs:104`); its `==` is Ruby's
identity, which every Ruby object has. Ruby builds a bounded `Range`
only from values whose `<=>` answers, so `Position#<=>` compares the
variants in declaration order, which is also URL order. That `<=>` is
a difference Ruby forces, by the second tier of AGENTS.md's design
precedence: url derives no `PartialOrd` for `Position`, and Rust's
`Range` needs none to slice, while `Range.new` raises `ArgumentError`
("bad value for range") for two values whose `<=>` answers `nil`. So
`Position` has nothing more: no `Comparable`, no `<`. Both derive `Copy`, so `dup` and `clone` answer the
constant itself, as the `Copy` row of the translation table has it, and
`clone(freeze: false)` raises `ArgumentError`. `Position` is a fieldless
enum that is not `#[non_exhaustive]`, so Rust code outside url can cast
it with `as`, and `Position#to_i` is that cast, as the translation
table's row for a fieldless enum's integer value has it, made by Rust
(`position_to_i`), so the numbers cannot drift from url's; `<=>` compares
them. `SyntaxViolation` and `ParseError` are `#[non_exhaustive]`
(`src/parser.rs:55-56`, `:112-113`), which keeps Rust code outside url
from matching every variant, but not from casting one, since every
variant is fieldless: a scratch crate that depends on url 2.5.9 compiles
`url::ParseError::EmptyHost as u8` and `url::SyntaxViolation::Backslash
as u8` with rustc 1.99.1, with no warning, and the gem's own crate makes
the same casts. So both have `to_i` too, made by Rust from the variant
(`parse_error_to_i`, `syntax_violation_to_i`); for a variant the gem has
no constant or class for, the native layer hands `reported` the number
with the name and text. `Parse` derives `Copy` too
but keeps Enumerator's `dup` ("Iterators"), since an iterator that
advances is not a frozen value.

`Url`'s `==`, `eql?`, `<=>` with `Comparable`, and `hash` compare its
serialization, as url's impls do (`src/lib.rs:2827-2863`).

### Equality

Each `==`, `eql?`, or `hash` in `lib/`
follows url 2.5.9's and form_urlencoded 1.2.3's derives, as the
translation table's equality rows have it. `Host` derives `Eq` and
`Hash` with a hand-written `PartialEq<Host<T>>` (`src/host.rs:45`,
`:200`), and `Origin` and `OpaqueOrigin` derive `PartialEq`, `Eq`, and
`Hash` (`src/origin.rs:57`, `:116`), so the variants of `Host` and
`Origin` compare and hash by class and fields, through the methods
`Host` and `Origin` define, as the derives do. `Host`'s `==` comes
before `Comparable`'s. `Url` implements all three by hand, which the gem calls.
`ParseError` and `SyntaxViolation` derive `PartialEq` and `Eq` and no
`Hash` (`src/parser.rs:55`, `:112`), so `ParseError#==` is the derive's
and its `eql?` and `hash` are Ruby's, and `SyntaxViolation`'s variants
are frozen constants. `Position` (`src/slicing.rs:104`), `ParseOptions`
(`src/lib.rs:252`), `UrlQuery`, `PathSegmentsMut`, and form_urlencoded's
`Parse`, `ByteSerialize`, and `Serializer` derive no `PartialEq`, and
the gem defines no equality for them.

## Builders that borrow a Url

`query_pairs_mut` and `path_segments_mut` answer values that borrow the
`Url` mutably and put back its fragment, or the rest of its
serialization, when dropped (`src/lib.rs:3223-3230`,
`src/path_segments.rs:70-75`). Ruby has no borrow and no drop at the end
of a scope, so the Ruby `PathSegmentsMut`, and the `UrlQuery` a
`Serializer` writes to, hold the Ruby `Url`. Each method runs one whole
cycle on it, under its lock: make the Rust value, run the operation,
drop it. That gives what one long-lived Rust value gives, because each
operation edits only the path or the query, and the drop puts back the
same suffix. Between calls the `Url` is whole, where Rust would not let
you look at it.

Making the Rust value is itself a change. url's `query_pairs_mut` adds
the `?` of an empty query to a URL that has none
(`src/lib.rs:1700-1718`), so `http://a/b#f` becomes `http://a/b?#f` at
once. So Ruby's `query_pairs_mut` runs an empty cycle when it is called,
and `path_segments_mut` runs one too, which raises `Error` for a
cannot-be-a-base URL.

Both methods take a block, as the translation table's consumed-value row
gives wherever Rust ties something to the end of a scope. The block is
the Rust value's scope: it gets the value, and the method answers what
the block answers, as `File.open` does. When it ends, however it ends
(`break` and `throw` included), the value is dropped, and a later call
on it raises `IOError`, as a closed IO does. Without a block, each
method answers the value, which is Rust's common shape too: a temporary
dropped at the end of its statement (url's doc example,
`url.path_segments_mut().map_err(..)?.pop().push("img")`,
`src/path_segments.rs:21-40`). The block does not hold changes back
until it ends: that would hold url's value, and the `Url`'s lock, across
Ruby code.

Each `PathSegmentsMut` method answers the receiver, so a chain reads as
Rust's.

`PathSegmentsMut` has a `debug`, and `UrlQuery` has none, though url
derives `Debug` for both (`src/path_segments.rs:41`,
`src/lib.rs:3194-3196`): no Ruby or Rust caller can hold a `UrlQuery`,
as "Debug and inspect" says, so the gem has nothing to answer.

Neither builder can be copied, nor can the `UrlQuery` a `Serializer`
holds. url's `PathSegmentsMut` and `UrlQuery` derive only `Debug`
(`src/path_segments.rs:41`, `src/lib.rs:3194`), and form_urlencoded's
`Serializer` derives nothing (`fu:src/lib.rs:174-180`) and, holding an
`EncodingOverride` (`fu:src/lib.rs:425`), is not `Send` either, so no
Rust caller can copy one, and a Ruby copy would share the original's
record of calls, or write to its target after a `finish`. So each
refuses `dup` and `clone` in `initialize_copy`, with `TypeError`, as
`ByteSerialize` does. Ruby 4.0 copies an object for another Ractor with
`clone`, so it refuses the send with that `TypeError`. Ruby 4.1 copies
a plain object field by field without `clone`, and refuses only a typed
data object that has no Marshal hook, with `Ractor::Error`; so each
of the three also holds a `Native::NoClone`, a typed data object that holds
nothing and has no hook, and Ruby 4.1 refuses the value for it, as the
translation table's Ractor row has it. Marshal refuses it too, with
`TypeError`. A Marshal hook that raised would have done for Ruby
4.1.0-preview1, which asks every object for one, but Ruby's master, as
RubyInstaller builds it for Windows, asks only typed data objects, and
copied the builders.

### Serializer

`FormUrlencoded::Serializer` keeps `finish`'s rule: `finish` takes the
target out (`fu:src/lib.rs:339-344`), so the serializer is spent, and a
later call raises `IOError` with form_urlencoded's panic text, as a
consumed value does under the error rule. A call after `finish` is an
input form_urlencoded panics on, which the error rule would otherwise
refuse with `ArgumentError`; but `finish` leaves the serializer unusable
as `close` leaves an IO, which is the consumed-value row's case, and
Ruby's class for using a closed IO is `IOError`. `encoding_override` does not
touch the target, so it works after `finish`, as in Rust. A String
target is changed in place, as a `&mut String` is; `Serializer.new` and
`for_suffix` take one, or an object that answers `to_str`, as every text
argument does, and the serializer changes the String `to_str` answered.
A `Serializer` over a `UrlQuery` comes only from `Url#query_pairs_mut`,
and its `finish` answers the `Url`.

A String-target `Serializer` keeps its String, its start, and its
encoding override in Ruby, and each operation runs a fresh
`Serializer::for_suffix`. Every operation but `clear` only pushes onto
the target, and pushes a `&` first only when the target is longer than
the start (`fu:src/lib.rs:366-370`). So the native side runs the
operation over a stand-in target of one byte or none, with the start at
0, which gets the same `&` as the real one, and answers only the text
pushed (`form_serialize_tail`); Ruby appends it with `<<`, in place, as
`push_str` does, so n calls cost what they write. A tail that would
make the String longer than this Ruby's Strings can be raises
`ArgumentError`, "string sizes too big", before the append, as `<<` does
for a String that shares nothing; Ruby 4.0 on Windows ends the process
on a shared String of 2**31 - 1 bytes before it makes that check.
`clear` cuts with `replace` of the kept prefix. A start inside a
character leaves a prefix that is not valid, where Rust's `truncate`
panics, and Ruby turns that into the panic's `ArgumentError`. This path serves a target that is valid UTF-8; any
other String goes once through the native `form_serialize`, which takes
and answers the whole text, converts it to UTF-8 as magnus does (and
raises `EncodingError` for bytes that are not text), and so leaves the
target in UTF-8 for the calls after it. The start counts the String's
bytes, and a character can be wider in UTF-8 (`é` is one byte in
ISO-8859-1 and two in UTF-8), so the same number would land elsewhere,
or inside a character, in the converted text. Before the native call,
the Ruby `Serializer` converts the prefix up to the start the way the
target is converted and keeps the prefix's length in UTF-8 as the start,
which is where form_urlencoded sees the same character. It keeps it for
the calls after, since they work on the UTF-8 text. A start inside a
character of the String's encoding, such as an odd start in UTF-16,
names no character of the converted text, and converting the prefix
raises `EncodingError` from the call, which leaves the String as it was.
form_urlencoded's `for_suffix`
clamps a start past the end of the target to the target's length
(`fu:src/lib.rs:222-224`), and its `Serializer` keeps that start for its
life. So the Ruby `Serializer` computes the clamped start once, in
`for_suffix`, through a native call that uses form_urlencoded's
expression, and stores it. Clamping at every operation would let a
caller who appends to the String after `for_suffix` move the start,
which no Rust caller can do, since the serializer borrows its target. A
start inside a character passes `for_suffix` and the appends, but
`clear` panics on it, so only `clear` refuses it.

### Target

`Serializer::new` and `for_suffix` take any `T: Target`, form_urlencoded's
trait of `as_mut_string`, `finish`, and the associated type `Finished`
(`fu:src/lib.rs:182-206`), and a Rust caller implements it for a buffer
type it defines. A trait bound is a duck type in Ruby, as
[ferro-rfd's design](../../../rfd/docs/contributors/design.md), "The protocol, and handles from any gem", has it, so
any object that answers `as_mut_string` and `finish` is a target. The
serializer calls `as_mut_string` where form_urlencoded does, once in
`for_suffix` to clamp the start and once for each operation, and changes
the String it answers in place, as a String target is changed; an answer
that is not a String raises `TypeError`, as a wrong type does under the
error rule. `Serializer#finish` marks the serializer finished, then
calls the target's `finish` once and answers what it answers, which is
`Finished`; form_urlencoded takes the target out before it calls
`finish`, so an exception from it still leaves the serializer finished.
The signatures make `Serializer` generic over that answer, so
`Serializer[String]` for a String target and `Serializer[Url]` from
`query_pairs_mut`, as Rust's `T::Finished` is.

form_urlencoded's impls for `String` and `&mut String` answer the
String from both methods, which is what a Ruby String target does, so a
String stays a String target and needs no added methods. An object
that answers `to_str` is read as a String first, even when it also
answers both methods: Ruby takes such an object for a String, and the
String's impl is the one Rust would use for it, and so a target that
worked before the protocol existed works the same. Anything else raises
`TypeError`, naming both forms. Within an operation the serializer reads
its names and values first, since Rust's types settle those before the
call, then `as_mut_string`, then the encoding override, the order
form_urlencoded calls them in.

## Iterators

form_urlencoded's `Parse` has an inherent method, `into_owned`
(`fu:src/lib.rs:95-100`), and `ByteSerialize` a `Debug` of its own
(`fu:src/lib.rs:126`), so the gem binds each as a subclass of
`Enumerator` named for the type, as the translation table's row for
such an iterator type has it: `next`, `peek`, `rewind`, and
`StopIteration` at the end are Enumerator's, and the subclass adds only
the crate's methods, `into_owned` to `Parse` and `size_hint` and `debug`
to `ByteSerialize`. `ParseIntoOwned` has neither, and is a subclass
anyway, for the reason given below. `FormUrlencoded.parse` and `Url#query_pairs` (which
url types as `Parse`, `src/lib.rs:1484-1510`) answer a `Parse`, and
`FormUrlencoded.byte_serialize` a `ByteSerialize`.

Each holds form_urlencoded's iterator, and `next` and `peek` read it
directly, as global-hotkey's `TryIter` does
([ferro-global_hotkey's design](../../../global_hotkey/docs/contributors/design.md), "The receiver"), so `next`
moves it as Rust's `next` moves the crate's iterator, and a later walk
starts where it stands, which an Enumerator's own `next`, run on a
separate walk of the generator, would not do. A walk with `each` or any
Enumerable method runs the generator, which goes over the iterator from
where it stands: a `Parse` walks a copy and stays where it was, as a
Rust `for` loop over a `Copy` iterator takes a copy, and a
`ByteSerialize`, which is neither `Copy` nor `Clone`, walks itself to
the end, as a `for` loop takes it. A pair or slice that `peek` has taken
is the first a walk yields. `rewind` goes back to the first item: a
`Parse` keeps the iterator as it was made, and a `ByteSerialize` keeps a
copy of its input's bytes and starts a new `byte_serialize` over them,
as a Rust caller would call the function again. `next_values` and
`peek_values` follow `next` and `peek`. `size_hint` and `debug` describe
the iterator where it stands, and a slice `peek` took is still to come,
as Ruby's `peek` leaves an Enumerator where it was. The native iterator
has moved past that slice, and `ByteSerialize` has no `Clone` to keep the
state before it, so `peek` reads first how many bytes are left, which is
the upper bound of form_urlencoded's `size_hint` (`fu:src/lib.rs:165-171`),
and `size_hint` and `debug` ask a new `byte_serialize` over those bytes,
which is the iterator as it stood. A walk or a `next` calls the native
`next` once per item, so nothing is decoded or encoded before it is asked
for. `query_pairs` builds its `Parse` over a copy of
the `Url` taken under its lock, so a later change to the `Url` does not
reach it, as the Rust borrow could not change either. A Ruby object
outlives the call that made it, and Rust's iterator borrows its input,
so `iter.rs` keeps the iterator together with an `Arc` of what it
borrows (`Owned`), which takes the one `unsafe` lifetime extension that
pairing needs. `Owned::new` is an `unsafe fn`, since its soundness rests
on the closure that builds the iterator keeping the borrow to itself;
its `# Safety` section says so, and each caller's `SAFETY` comment says
why its iterator does.

Each call into form_urlencoded or url here runs under `catch_unwind`, as
every call into url does ("Inputs url panics on"): the constructors,
`next`, `size_hint`, `Debug`, and the copy of a `Parse`. A panic raises
`Error`. None of them can panic, by their source, so the Rust tests
drive each with an iterator that panics. The placeholder `Parse` that
Ruby 4.1 allocates is built the way the placeholder `Url` is
("Ractors"): once, as the extension loads.

Where Rust's `next` answers `None` at the end, `next` and `peek` raise
`StopIteration`, the Enumerator protocol the row keeps. `Parse` is
`Copy`, so `dup` copies it where it stands: Enumerator's
`initialize_copy` copies the generator, which still belongs to the
original, so `Parse#initialize_copy` copies the native iterator and
gives the copy a generator of its own, through `Enumerator#initialize`,
which Ruby lets an Enumerator call again. `ByteSerialize` is neither
`Copy` nor `Clone`, so `dup` raises `TypeError` before Ruby would copy
it, Ruby's class for an object it cannot copy. A pair is a
two-element Array of UTF-8 Strings, decoded lossily, as form_urlencoded
decodes it.

`Parse::into_owned` turns `Parse`'s `Cow` pairs into `String` pairs
(`fu:src/lib.rs:94-115`). A Ruby String is always owned, but the method
is the crate's, so `Parse#into_owned` answers a `ParseIntoOwned` of the
pairs from where the `Parse` stands: an iterator of `(String, String)`
with nothing `Parse` lacks. It walks a copy taken when it is called, as
Rust's `into_owned` takes a `Copy` value, so the `Parse` keeps its place.

`ParseIntoOwned` derives nothing (`fu:src/lib.rs:102-104`), so no Rust
caller can copy one. It has no inherent method and no `Debug` of its own,
which would leave it a plain `Enumerator`, but a plain `Enumerator`'s
`dup` copies it, so it is an `Enumerator` subclass whose
`initialize_copy` raises `TypeError`, as `ByteSerialize`'s does. It holds a copy of the native iterator and the pair `peek` had taken,
so a walk, which copies the native iterator again, repeats the same pairs.

`path_segments` answers std's `Split`, not a crate type, so it is an
`Enumerator`, over segments collected when the method is called, so it
does not change if the `Url` changes later.

## ParseOptions and callbacks

`ParseOptions` is `Copy`, and each setter takes `self` by value
(`src/lib.rs:251-315`), so the Ruby value is frozen and each setter
answers a new one, leaving the receiver as it was. `dup` and `clone`
answer the value itself, as the `Copy` row of the translation table has
it. `base_url` takes a
`Url` or `nil`. It keeps a frozen copy of the `Url`, or the `Url` itself
when it is frozen, because Rust's options borrow the base
(`src/lib.rs:261-268`) and so nothing can change it while they exist
(the writer row of `translation.md`'s table). A change
to the `Url` after the call does not reach the options, and a callback
cannot change the base under a parse.

`encoding_override` takes any object that answers `call`, from a String
to a String whose bytes url uses, or `nil`; `syntax_violation_callback`
takes one that receives each `SyntaxViolation`, or `nil`. Each is a
builder setter that stores its closure, so it takes the callable alone,
with no block form (the translation table's closure row). url calls both
inside the parse, with the GVL held, and with no `Url`'s lock held.
magnus calls Ruby under `rb_protect`, so a Ruby exception comes back to
Rust as an `Err`. The gem keeps the first, makes no further Ruby calls
(the encoding falls back to UTF-8), and raises it once url returns.

A `Serializer`'s encoding override is the same kind of callable, but a
`Serializer` over a `UrlQuery` writes under the `Url`'s lock. So the
Ruby side calls the override for every name and value before the native
call, in the order form_urlencoded encodes them, and hands
form_urlencoded the results, which it takes from a queue (`Encodings` in
`form.rs`). If form_urlencoded asks for another text than the next one
queued, or never asks for one, the call raises `Error` naming the text:
that would be a form_urlencoded whose order the gem does not know, and
the Rust tests pin the order of this one. String targets take the same
path, to keep one.

form_urlencoded calls the override with the `&str` it encodes
(`fu:src/lib.rs:383-392`), so the override only ever sees UTF-8 text,
and a name or value that is not text fails to compile before it could
reach the override. So, with an override set, the Ruby side first reads
each name and value through the native `text`, the conversion every
text argument goes through, and calls the override with what that
answers and hands the same Strings to the native call. A wrong type or
bytes that are not text then raise before the override runs, and the
override and form_urlencoded see one text, even from an object whose
`to_str` answers differently each time. Without an override the native
call converts each argument itself, as before.

`parse_with_params` and `extend_pairs` take any object that answers
`each` and yields two-element pairs, a Hash included, as Rust takes any
iterator of pairs. `extend_keys_only` and `PathSegmentsMut#extend` take
one that yields Strings. An argument that does not answer `each`, `nil`
and a String included, raises `TypeError` naming the argument and its
class, before anything is written: the crate's `IntoIterator` is not
something `nil` is, and `nil.to_a` would have made it an empty one.

`parse_with_params` parses `input` first and reads `iter` only if that
succeeds, as url does (`src/lib.rs:377-384`), so a failed parse leaves
`iter` unread. It parses with `Url.parse`, then applies the pairs through
`query_pairs_mut` and `extend_pairs`, which is what the crate's body does.

## Debug and inspect

A type that implements `Debug` has a `debug` method that answers url's
text, which Rust formats from a real value, so the text cannot drift;
`inspect` stays Ruby's, as the translation table has it.

| Type | `Debug` | Ruby |
|---|---|---|
| `Url` | impl (`src/lib.rs:2808-2825`) | `Url#debug` |
| `Host`, `Origin`, `OpaqueOrigin` | derived (`src/host.rs:45`, `src/origin.rs:57`, `:116`) | `#debug`, `Domain("example.com")`, `Tuple("https", Domain("example.com"), 443)`, `OpaqueOrigin(3)` |
| `ParseError`, `SyntaxViolation`, `Position` | derived (`src/parser.rs:55`, `:112`; `src/slicing.rs:104`) | `#debug`, the variant's name |
| `PathSegmentsMut` | derived (`src/path_segments.rs:41`) | `#debug` |
| `ByteSerialize` | derived (`fu:src/lib.rs:126`) | `#debug`, `ByteSerialize { bytes: [97, 32, 98] }` |
| `UrlQuery` | derived (`src/lib.rs:3194`) | none |
| `ParseOptions`, `Parse`, `Serializer` | none | none |

No caller outside url can reach a `UrlQuery`: `Serializer` keeps its
target in a private field (`fu:src/lib.rs:174-180`), as url's comment
says it relies on (`src/lib.rs:3200-3209`), and the Ruby `Serializer`
keeps it private too, so the gem gives it no `debug`.

The Ruby classes that hold no Rust value (the enums, the error classes,
`Host`, `Origin`) send the variant, or the value's parts, to a native
function that builds the Rust value and formats it, as ferro-idna does
([ferro-idna's design](../../../idna/docs/contributors/design.md), "Debug and inspect").

### PathSegmentsMut's Debug

A Ruby `PathSegmentsMut` stands for one long-lived Rust value, but makes
a fresh one for each call ("Builders that borrow a Url"), and the fields
a long-lived one keeps differ: `old_after_path_position` stays where it
was when the value was made. So the Ruby value keeps a copy of the URL
as it was when made and a record of the calls made on it, and `debug`
makes a real `PathSegmentsMut` on that copy, runs the same calls, and
formats it. The record holds frozen copies of each segment, so a caller
who changes a String or Array after passing it cannot change `debug`.
An object that answers `to_str`, which `push` and `extend` read as every
text argument is read, is recorded as the String it answered, which the
crate took.

url's `Debug` for a `PathSegmentsMut` over a URL with a query or a
fragment is broken. `take_after_path` cuts the query and fragment from
the serialization but keeps their offsets (`src/lib.rs:1720-1729`), and
`Url`'s `Debug` then slices by them, so it panics
(`start byte index 22 is out of bounds for string of length 21` in a
release build), or, after a call that lengthens the path, shows bytes
from the wrong place. The gem formats what url formats, and refuses
first where url would panic: `guard_debug_panic` finds the first slice
std would refuse, in `Debug`'s field order (`path`, `query`,
`fragment`), from the offsets of the URL the guard was made on and the
serialization the guard holds, and `debug` raises `ArgumentError` with
std's text for it (`slice_panic`, which words every case as std's
`slice_error_fail_rt` does). Where every slice falls inside, `debug`
answers url's text, wrong bytes and all.

`cargo test` builds in the dev profile, where url's `debug_assert!`s in
`query` and `fragment` (`src/lib.rs:1474-1478`, `:1546`) panic before
their slice with other text, while `path` has none, and the gem is built
in release. So `guard_debug_panic_predicts_urls_own_debug` compares the
real panic wherever a debug build reaches the slice, checks only that a
debug build panics otherwise, and compares every case under
`cargo test --release`; the expected texts are also written into the
test.

## Conversions

`FromStr` and `TryFrom<&str>` follow the translation table's `FromStr`
row ([`translation.md`](../../../../docs/contributors/design/translation.md)). `Display` and `From<Url> for String` are `to_s`: both
give a Rust caller the serialization as a `String`, and `to_s`, which
`String(url)` and interpolation call, is Ruby's conversion of an object
to its text. That is the translation table's row for a `From` impl into
a type of Rust's standard library: a refinement adding `String.from`
would collide with every other gem's, so the conversion is the method
Ruby's protocol calls on the value converted. Rust's `from` moves the
`Url`, but `to_s` consumes nothing, since the String it returns is a copy
and the `Url` stays whole; `into_string`, which the crate deprecates for
`Into<String>`, is the one call that consumes it. `AsRef<str>` is
`as_str`, not `to_str`: Ruby calls `to_str` wherever it needs a String,
which would let a `Url` pass for one everywhere, a conversion Rust makes
only on request.

Where url or form_urlencoded takes any `AsRef<str>` (the segments of
`PathSegmentsMut::extend`, the names and values of
`Serializer::extend_pairs`, `extend_keys_only`, and
`Url::parse_with_params`), a Rust caller can pass `&url`, and the crate
reads its serialization. So the Ruby methods take a `Url` there too and
read its `as_str` (`Arguments.as_ref_str`), which is the request Rust's
bound makes; everywhere else a `Url` stays no String.

`Url::into_string` is
`#[deprecated(since = "2.3.0", note = "use Into<String>")]`
(`src/lib.rs:656-678`). The gem binds it, as the translation table binds
every deprecated item, and marks it deprecated the way Ruby marks a
method: it calls `warn` with `category: :deprecated` and `uplevel: 1`,
so it prints only when `Warning[:deprecated]` is on, naming the caller's
line, and puts the crate's note in Ruby's terms: `Into<String>` and "use
the Display impl or to_string()" are both "use #to_s". The gem marks
every deprecated item this way; ferro-idna's
deprecated items are types, so it uses `deprecate_constant`
([ferro-idna's design](../../../idna/docs/contributors/design.md), "The deprecated Config and Idna"). `into_string`
takes `self` by value, so a `Url` that is not frozen is consumed, as the
consumed-value row has it: any later call on it, or any call that takes
it as an argument, raises `IOError` ("Ferro::Url::Url consumed by
Url#into_string"). A frozen `Url` is not consumed, since a frozen object
cannot record that it was used up, and a Rust caller who wants a `Url`
after `into_string` clones it first.

`Host::to_owned` turns a `Host<&str>` into a `Host<String>`
(`src/host.rs:66-75`). A Ruby host always owns its domain, so
`Host#to_owned`, on all three variants, answers the host itself: a
frozen value, which is the copy Rust makes. The translation
table's row for a method that only turns a borrowing type into an owning
one has both this and `Parse#into_owned`.

## Slicing

`url[range]` takes a Range of `Position`s: endless
(`Position::BeforePath..`), beginless (`...Position::AfterQuery`),
bounded and exclusive
(`Position::BeforeUsername...Position::AfterPort`), or `nil..nil` for
the whole serialization, matching url's four `Index` impls
(`src/slicing.rs:13-39`). An inclusive range, bounded or beginless
(`..Position::AfterQuery`), raises `TypeError`, since url implements no
`Index<RangeInclusive>` or `Index<RangeToInclusive>`. A range whose
start falls after its end, or that names a password position of a URL
whose authority is empty and last, raises `RangeError` ("Inputs url
panics on"). Every slice with such a position reaches url's panic, so the
gem refuses the whole input, not only the ranges that start there, and
does not answer `""`, which url never gives. The native layer finds each
offset through url's `Index<RangeTo<Position>>`, which cannot panic once
that input is refused.

## Text, paths, and network types

Every `&str` argument is a String that magnus converts to UTF-8, raising
`EncodingError` when it cannot; the `&[u8]` arguments of
`FormUrlencoded.parse` and `byte_serialize` take any String's bytes.
Every result is UTF-8 but the path `to_file_path` answers on Unix, which
is in the file system's encoding, as the next paragraph says.

`from_file_path` and `from_directory_path` take a String as it is, or
another object through `File.path`, as Ruby's file methods take one. A
String does not go through `File.path`, which refuses a NUL byte that a
Rust path may hold and url percent-encodes (url's `new_file_paths`
test). On Unix a path's bytes pass through; on Windows a path is UTF-8.
`to_file_path` answers a String in the file system's encoding on Unix,
and UTF-8 on Windows, where url builds the path from UTF-8
(`src/lib.rs:3125-3191`). url's platform rules hold: on Windows a
`file:` URL with a host other than the local one is a UNC path.

Rust's `Ipv4Addr` and `Ipv6Addr` are Ruby's `IPAddr`, which Ruby code
already uses for them; `set_ip_host` takes one, and anything else raises
`TypeError`. A `SocketAddr` is an `Addrinfo` for the address and port;
an IPv6 scope id becomes the address's `%` suffix, and the flow label,
which `Addrinfo` cannot hold, is dropped. The gem's signatures name
`ipaddr` and `socket`, Ruby's default gems, so Steep and RBS load their
signatures (`rbs_libraries` in `tasks/ferro_gems.rb`).

## socket_addrs and the GVL

Every call keeps the GVL but `socket_addrs`. Each is CPU work too short
for releasing and retaking the lock to pay off: getting it back waits
for each thread that wants it to use up its time slice (Ruby v4.0.9
`thread.c:1721-1723`).

`socket_addrs` resolves a domain through the system's resolver
(`(domain, port).to_socket_addrs()`, `src/lib.rs:1360-1364`), which can
wait seconds for DNS, and std cannot cancel a lookup. So `gvl.rs` runs
the lookup on a separate thread, and the Ruby thread waits on a channel
with the GVL released and an unblocking function that sends the channel
a message. An interrupt (Ctrl-C, `Thread#raise`, `Thread#kill`,
`Timeout`) ends the wait at once, and the lookup thread is abandoned to
finish alone, as Ruby's `Addrinfo.getaddrinfo` abandons its resolver
thread (Ruby v4.0.9 `ext/socket/raddrinfo.c:489-498`, `:554-618`). An
interrupt that raises nothing, such as `Thread#wakeup` or a trap that
returns, lets the wait start again.

If the operating system will not start the thread, the lookup runs on
the calling thread, still with the GVL released, but with no unblocking
function, so no interrupt can end it until it returns. That is url's
behavior, and the error rule makes the gem's machinery fall back to it
rather than raise an error url never returns.

The wait and the fallback release the GVL with the plain
`rb_thread_call_without_gvl`, inside magnus's `protect`, and never run
with the GVL held. ferro-arboard's `gvl.rs` set that design, and
[ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Running without the GVL", gives its reasons
and the trap in `rb_thread_call_without_gvl2`; `gvl.rs`'s module comment
adds what the lookup thread changes. An interrupt that arrives after the
lookup answered, but before the GVL is back, raises then and drops the
addresses, which a lookup can lose, since it has no side effect. The
RDoc of `socket_addrs` says so.

url calls `default_port_number` only for a URL with a host and neither a
port nor a known default (`src/lib.rs:1355-1359`). The callable is Ruby
code, so the Ruby side asks the same question first, calls it with the
GVL held only when url would, and then runs url's `socket_addrs` on a
copy of the `Url` with the answer as a constant. `default_port_number`
is required in Rust, so `socket_addrs` takes a callable or a block, as
the translation table's closure row has it, and raises `ArgumentError`
for both or neither; an argument that does not answer `call` raises
`TypeError`. An `io::Error` raises the `Errno` class of its OS code on
Unix, and `IOError` with Rust's text otherwise, so url's "No host name
in the URL" and "No port number in the URL" are `IOError`s; Windows'
socket error codes are not `errno` values, so a DNS failure there is an
`IOError`.

### Test hooks

The tests decide when a lookup finishes, with no clock, through four
private singleton methods of `Native`: `gvl_releases` counts each run
without the GVL, `gvl_fallbacks` each lookup run on the calling thread,
`gvl_hold_lookups` holds every lookup that starts, on the lookup's
thread, until a test lets it go, and `gvl_refuse_threads` makes the
lookup thread fail to start, so the fallback runs. A gem adds nothing
its crate lacks, so they, and the machinery behind them, exist only in a
build with the empty `test-hooks` feature, which `extconf.rb` turns on
for `--enable-test-hooks` and only the repository's compile task passes
(the `bind-crate` skill, "Test hooks"). Without the feature, `start`
always tries a thread, and a lookup never waits on the hold. Such a
build defines `Native::TEST_HOOKS`; `tasks/ferro_gems.rb` gives url
`test_hooks: true`, so the packaging check rebuilds the extension from
the package and its smoke script fails on the marker. The release
counter also compiles under `cfg(test)`, for the Rust tests.

Four more hooks, `string_len`, `string_bytes`, `array_len`, and
`array_values` (`lengths.rs`), read a String's or an Array's length the
ways magnus does. They test the copy of magnus that every gem carries,
which reads those lengths itself on Ruby 4.1
([`repository.md`](../../../../docs/contributors/design/repository.md), "magnus and rb-sys on Ruby 4.1"),
and they live here because url's tests already build with hooks and
open no desktop.

The lookups resolve `localhost`, which the system answers without the
network. Each test that sets a switch runs in a child Ruby, which a
deadlock cannot outlive. A thread waiting on a held lookup sleeps, so
the tests wait for that status rather than for time. Two tests call
`socket_addrs` from inside an `Exception#backtrace` with `Thread#wakeup`
pending, once on a lookup thread and once on the fallback: the case in
which `rb_thread_call_without_gvl2` would skip the work forever. The
Rust tests drive the wait with a lookup gated on a channel rather than a
sleep.

`localhost` resolves to `::1` and `127.0.0.1` on macOS and GitHub's
runners, and to `127.0.0.1` alone on a Linux system whose `/etc/hosts`
lists `::1` only as `ip6-localhost`. So a test asserts that every
address is a loopback address in one assertion, and the suite's
assertion count does not depend on the resolver.

## Ractors

url's types are `Send` and `Sync`, and the extension keeps no Ruby value
in a static besides magnus's class lookups, so it marks itself
Ractor-safe with `rb_ext_ractor_safe(true)`; the `SAFETY` comment on
that block in `ext/ferro_url/src/lib.rs` gives the reasons from Ruby's
`extension.rdoc`, url's one static (the counter behind
`Origin::new_opaque`) and the gem's statics among them. `Host`,
`Origin`, `OpaqueOrigin`, `ParseOptions` without callbacks, `Position`,
`SyntaxViolation`, and a frozen `Url` are shareable, so another Ractor
gets the object itself. Ractors that share a `Url` contend for its lock,
which is safe only because nothing of Ruby's happens under it.

`Init_` resolves magnus's lazy class lookup for each wrapped type, `Url`,
`Parse`, `ByteSerialize`, `OpaqueOrigin`, `Snapshot`, and `NoClone`, on the
main Ractor, so that Ractors which each make their first object at once
never race for it ([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ractors", has the
hang). The test helper's `ClassLookups.watch` fails a test in which magnus
looks a class up, so a wrapped type added later without the line fails the
suite that wraps it.

A `Url` that is not frozen holds a native value that Rust clones and
sends to another thread, so another Ractor gets a copy of it, as the
translation table's Ractor rows have it. The Ruby object is plain, and
Ruby copies its instance variables itself; only the native value
inside needs anything. Ruby 4.0 copies them with `clone` (Ruby v4.0.9
`ractor.c`, `copy_enter`), which runs `initialize_copy`. Ruby 4.1 calls
no `clone`: it copies a typed data object only through `_dump_data` on
the sender's object and `_load_data` on one it allocates for the
receiver, and refuses an object that has neither (Ruby v4.1.0-preview1
`ractor.c`, `courier_hook_of`). So `Native::Url` and `Native::Parse`
define both hooks, privately (`copy.rs`). The dump answers a `Snapshot`,
a frozen, shareable clone of the Rust value, which Ruby hands to the
receiver as it is, and the load clones it into the new object, refusing
a frozen object or a snapshot of another class, as `initialize_copy`
does.

Ruby 4.1 allocates these two classes itself, so each has an allocator
and a placeholder value that the load replaces: `about:blank`, and a
`Parse` over its empty query. An allocator can raise nothing: magnus's
`define_alloc_func` takes a `Default` and calls it inside an `extern "C"`
function, which a panic cannot unwind out of. So `init` parses
`about:blank` and reads its query once, under `catch_unwind`, where a
failure raises at `require`, and keeps both in `OnceLock`s that the
allocators clone. A clone calls nothing in url, so every call into url
stays under `catch_unwind` with no `unsafe` for the allocator; the Rust
test `an_allocator_makes_no_crate_parse` pins it. A class with an allocator and no
`initialize_copy` defined on it clones to that placeholder, so each also
defines `initialize_copy`, privately, which loads a clone of the
original's value. Ruby 4.0 never calls the hooks for a Ractor, and Ruby
4.1 never calls `initialize_copy` for one, so the tests drive each
directly, on every Ruby. Marshal calls the same hooks, and url has no
serialized form for either value, so a `Snapshot` refuses Marshal in the
words Ruby used before the hooks existed, and `Marshal.load` cannot make
a `Snapshot`, which has no allocator.

A `FormUrlencoded::Parse` is `Copy` too, but it is an Enumerator
("Iterators"), and Ruby 4.0 copies no Enumerator to another Ractor: the
send raises `Ractor::Error` (`can not copy ... object.`), a difference
Ruby 4.0 forces. Ruby 4.1 copies an object through Marshal's hooks when
it has them, so `Parse` defines `marshal_dump` and `marshal_load`,
privately: the dump answers the native iterators, as made and where the
`Parse` stands, and a pair `peek` holds, which Ruby copies, the
iterators through `Native::Parse`'s hooks, and the load makes the copy
an Enumerator over them, where the original stands. Marshal calls the same hooks, and the native iterator
refuses it, as above. `ByteSerialize` and `ParseIntoOwned` are not `Clone`, so they stay
uncopyable, as the translation table's Ractor row has it: their
`initialize_copy` raises `TypeError` on Ruby 4.0, and they have no hooks,
so the send raises `Ractor::Error` on 4.1.

The `Host` and `Origin` variants answer `marshal_dump` and `marshal_load`
for Marshal alone: each is frozen down to its fields and shareable, so
another Ractor receives the object itself, and Ruby's master, which
copies a plain object field by field and asks it for no hook, never has
one to copy.

On Windows the Ractor tests run in a child Ruby, for Ruby 4.0.9's
scheduler bug that [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor
barrier on Windows", traces.

## Conformance tests

The tests port url's tests: `tests/unit.rs` as `test_unit.rb`, and
`tests/wpt.rs` as `test_wpt.rb`, which runs every case of
`urltestdata.json` through `ParseOptions`, reads each back through the
URL Standard's getters, and checks its origin where the case gives one.
The cases that fail must be exactly url's `expected_failures.txt`, less
its setter cases: no unexpected failure, no unexpected success. The
tests read these files from the url source Cargo unpacked under its
home's `registry/src` to build the gem, at the version `Cargo.lock`
pins, so the answer key moves with the lock. They do not ask
`cargo metadata`, which needs every platform's crates, and fails offline
on a Cargo home that holds only the host's.

url gates its path tests with `#[cfg(unix)]` and `#[cfg(windows)]`. The
ports run on every system instead, as CONTRIBUTING.md asks, and each
asserts the answer of the system it runs on: a drive letter or UNC prefix
starts a path on Windows only, and on Unix the same text is a relative
path, so `from_file_path` raises `Error`.

`wpt.rs` reads the getters, and runs `setters_tests.json`, through url's
`quirks` module, which the gem does not bind ("What the gem does not
bind"). The getters are one-liners over `Url`'s public API, so the port
computes them as `src/quirks.rs:82-336` does. The setters drive url's
private parser, so `setters_tests.json` is not ported. For the same
reason, the unit-test ports drop the `check_invariants` assertions and
the tests that call `quirks`: `test_set_empty_hostname`,
`test_set_href`, `test_domain_encoding_quirks`, `test_expose_internals`,
`no_panic`, and `issue_974`.

## Builds and dependencies

The extension depends on url `=2.5.9` with its default features;
form_urlencoded `=1.2.3`, the release url depends on, named because the
native layer runs a `Serializer` over String targets and over url's
`UrlQuery` itself; magnus 0.9.4 with its `bytes` feature, for a String's
bytes whatever its encoding, and its `rb-sys` feature, for `protect`;
and rb-sys 0.9.130. It depends on nothing else.

The README's minimum Rust, 1.91, comes from the extension's source. The
locked crates ask for less (icu 2.4.0 declares 1.88, the vendored magnus
1.85), but `native_url.rs` words a char-boundary panic as std does with
`str::floor_char_boundary` and `ceil_char_boundary`, which stable Rust
has from 1.91. Built as `gem install` builds it (`extconf.rb`, then
`make`, with `--locked`), the extension fails on 1.88.0 and 1.90.0 with
E0658, "use of unstable library feature `round_char_boundary`", and builds
on 1.91.0. A change that moves the floor changes the README's line too.

idna stays url's private dependency. Two copies of idna's tables are
harmless, but two releases of idna, or of the ICU4X data under it, would
let `Url.parse` and `Ferro::Idna` disagree about a domain, so
`test_url_locks_what_ferro_idna_locks` fails when any package both
lockfiles name differs between them, and a change to one gem's idna lock
is a change to the other's in the same commit.

The Rust tests build url, form_urlencoded, and percent-encoding with
`opt-level = 3` (`[profile.dev.package.<name>]` in the gem's `Cargo.toml`).
`a_change_to_4_gib_panics_with_the_overflow_the_gem_raises` runs url's
per-byte encoding over 4 GiB. Unoptimized, the Rust suite took 19.6
seconds, nearly all of it in that test; with the override it takes 4.3. An
override changes only the `opt-level` of those packages, so
`debug-assertions` and `overflow-checks` stay on in them (Cargo's
profile defaults for `dev`, which `cargo test` inherits). It touches
neither the release profile, which an installed gem builds with, nor any
other gem's workspace, so the shared target directory holds a second
build of those crates beside an unoptimized one.

The gem carries magnus 0.9.4 in `vendor/magnus_url`, patched, and its
`extconf.rb` keeps rb_sys's Makefile from passing, on Windows, RbConfig
keys that differ only in case, as every Ferro gem does
([`repository.md`](../../../../docs/contributors/design/repository.md), "Builds").

The ICU4X crates under idna are Unicode-3.0. The source gem ships none
of their code, so it carries no copy of that license. A precompiled gem
holds their compiled code and data, so it carries
`LICENSES/Unicode-3.0.txt`, which `PlatformGem` takes from ICU4X's
`LICENSE` ([`repository.md`](../../../../docs/contributors/design/repository.md), "Builds"), and the
README says so. CI builds ferro-url's precompiled gems in every run, and
a `ferro-url/v*` tag's run puts them in the release. ferro-url's smoke script
parses, joins, raises url's error, refuses a backward slice, and fails
if the extension has test hooks.

## What the gem does not bind

The gem binds every public item of url 2.5.9 and form_urlencoded 1.2.3,
the deprecated `into_string` included, and defers nothing. Its
platform-gated items (`socket_addrs`, `from_file_path`,
`from_directory_path`, `to_file_path`) compile under
`cfg(any(unix, windows, redox, wasi, hermit))` (`src/lib.rs:1331-1338`,
`:2541-2550`, `:2589-2598`, `:2714-2723`). A Ruby extension builds only
on a system that is one of those, since Ruby runs on Unix and on
Windows, so every system the gem builds on has the four, and it defines
them everywhere, with no platform check and no platform signature file.

These items are outside url's public API, so they are not part of what
the gem binds, and are not deferrals:

| url 2.5.9 | Citation | Why |
|---|---|---|
| `Url::check_invariants` | `src/lib.rs:680-808` | `#[doc(hidden)]`: "For internal testing, not part of the public API." |
| the `quirks` module, its 23 functions, `InternalComponents`, and `internal_components` | `src/lib.rs:222-223`; `src/quirks.rs:19-328` | `#[doc(hidden)]` |
| `Url::serialize_internal`, `Url::deserialize_internal`, and serde's `Serialize` and `Deserialize` for `Url` and `Host` | `src/lib.rs:2608-2691`, `:2898-2941`; `src/host.rs:44` | exist only with the `serde` feature, which the gem drops |

These have no Ruby counterpart, because Ruby has nothing for them to
mean:

| url 2.5.9 | Citation | Why |
|---|---|---|
| `Error` for `ParseError`, from `std` or from `core` | `src/parser.rs:81-85` | translated: `ParseError < StandardError` |
| `Send` and `Sync` on every type | auto traits | translated: the extension is Ractor-safe ("Ractors") |

`EncodingOverride`, form_urlencoded's type alias (`fu:src/lib.rs:425`),
which url re-exports (`src/lib.rs:214`), stands for a type, not a value,
and Ruby has no types to alias. RBS does, so it is the type alias
`FormUrlencoded::encoding_override`, and `Ferro::Url::encoding_override`
where url re-exports it: `nil`, or an object that answers `call` with a
String and returns a String, through an interface in `internal.rbs`
(`_EncodingOverride`) intersected with `Object`, since the setters ask the
argument `respond_to?` and its `class` before they keep it. The two
`encoding_override` setters take one ("ParseOptions and callbacks").

url's private `parser` module, whose `pub` items (`SchemeType`,
`default_port`, `Input`, `Pattern`, `Parser`, `Context`, `ParseResult`,
`to_u32`, and the rest) no caller outside url can reach, `url_origin`
and `path_segments::new` in private modules, and `Url`'s private helpers
are not part of its public API.

### Cargo features

url has four features (`Cargo.toml`, `[features]`).

- `std` is the default, and is built: it gives `socket_addrs` and the
  file-path functions.
- `serde` is dropped, as reaching only Rust
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)): it adds serde's traits
  for `Url` and `Host` and the two `*_internal` functions. Ruby has no
  serde, and the string serde writes is `Url#as_str`, which `Url.parse`
  reads.
- `expose_internals` is not offered: it adds only `InternalComponents`
  and `internal_components` to the hidden `quirks` module.
- `debugger_visualizer` cannot be built from the published crate: it
  embeds `../../debug_metadata/url.natvis` (`src/lib.rs:145-149`), a
  file in url's repository that the crates.io package leaves out, so
  rustc fails with "couldn't read ...url.natvis". It would add no Ruby
  API either: it only tells a Windows debugger how to show a `Url`.

form_urlencoded has two features, `std`, its default, and `alloc`, which
`std` turns on (`fu:Cargo.toml`, `[features]`). Both are built in: the
gem takes form_urlencoded with its defaults, and url's `std` asks for
form_urlencoded's.
