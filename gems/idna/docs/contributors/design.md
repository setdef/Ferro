<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-idna

ferro-idna binds idna, the crate Rust's url crate converts hosts with.
This document holds the decisions that span the gem's files, and the
record of what it leaves unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md).

The gem's Rust files are named as idna's are, so a citation such as
`src/uts46.rs:465` in a comment or a test means idna 1.1.0's file unless
another crate's name comes with it.

## Why idna is a separate gem

url depends on idna (url 2.5.9 `Cargo.toml`, `[dependencies.idna]`) and
does not re-export it, so a Rust program calls idna's API as `idna::`,
never as `url::idna`. Binding idna's API in ferro-url would invent a path
the crate lacks, so idna has a gem of its own, and ferro-url links a
second copy of idna into its extension.

The second copy is harmless. Two copies of a crate conflict only when
the crate keeps state the operating system holds once per process
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Which crates, in which gem"), and idna keeps none: `Uts46::new` is a
`const fn` over ICU4X's compiled data (`src/uts46.rs:500-508`), which is
immutable and private to each extension. The two copies could still
disagree about a domain if they were different releases of idna or of
the Unicode data under it, so ferro-url's
`test_url_locks_what_ferro_idna_locks` fails unless the two lockfiles
name the same release of every package they share. A change to idna's
lock is a change to ferro-url's, in the same commit.

## The crates

`ext/ferro_idna` is the extension Ruby loads. The part of its native
layer that calls nothing in Ruby is a crate of its own,
`ext/ferro_idna_core`, which the extension links: it catches idna's
panics, and holds the refusals of the inputs idna would panic on and the
names of idna's outcomes. Its unit tests drive idna's real panics and
compare each refusal with them, and `cargo test` builds them into a test
binary that links idna and nothing of Ruby's.

## Strings and encodings

idna takes a domain as bytes (`&[u8]`) in `domain_to_ascii_cow`,
`domain_to_ascii_from_cow`, and every `Uts46` method, and as text
(`&str`) everywhere else. The gem keeps that difference, though one
String then fares differently in the two: magnus transcodes a Latin-1
`ü` to UTF-8 for `domain_to_ascii`, and `domain_to_ascii_cow` gets the
byte `0xFC`, which idna rejects. Each form is the translation table's
row for the type idna takes, so the gem makes neither form behave like
the other. `Arguments.bytes` in Ruby and `bytes` in `uts46.rs`
pass a String's bytes on untouched for that reason.

## Sinks

`Uts46::process` writes to a `W: fmt::Write` in the middle of its work:
it asks the `output_as_unicode` closure about a label after it has
written the labels before it, but for the leading labels that stay
as they are, which it holds back and writes with the first label it writes
(`src/uts46.rs:816`, `:873`, `:880-884`), and returns at the first write
that fails. The native layer hands idna a writer (`Sink` in
`callback.rs`) that calls Ruby for each `write_str`, so a Ruby sink sees
the calls a Rust writer would, in the same order. Ruby makes the callable
for each sink (`Arguments.writer`). Ruby, not Rust, turns a sink's
StandardError into `SinkError`, since only a `raise` inside a `rescue`
sets `cause`, and an exception that already has a `cause` keeps it when
magnus raises it again (`exc_setup_message`, Ruby v4.0.9 `eval.c`).

The callback and both sinks share one `Failure`. After the first
exception any of them raises, no Ruby code runs: the callback answers
`false` and every write fails, so idna stops at its next write, and
`uts46_process` raises the exception whatever idna answered. An exception
from the callback has no Rust counterpart, since idna's closure answers a
`bool`; ending the call at idna's next write keeps a sink from taking
output after the code that raised. A `throw` or a `break` is held the same
way, and nothing else touches Ruby's error state before magnus resumes it.

A failed write among a label's Punycode letters panics in idna 1.1.0
(`FAILED_PUNYCODE_WRITE` in `ferro_idna_core`), where any other failed write is
`SinkError`. No Ruby frame lies between idna and `catch_unwind`, since
each call into Ruby has returned through `rb_protect` before idna sees
the failure, so the panic unwinds only Rust frames. The gem raises the
sink's exception for it, the `SinkError` of any other failed write, as the
error rule has a caught panic known by its whole message raise the crate's
variant. A sink calls `hush` as
it fails a write, so the hook prints nothing for that panic, and no Ruby
code runs after it that could panic quietly in its place.

Ruby code may run beneath idna's frames because none of them holds a
Ruby object, on the heap or anywhere else: idna keeps the domain's bytes
and characters. Every Ruby object the extension holds while idna works is
on the stack, where Ruby's collector finds it: the callables are
arguments of the Ruby frame that calls the native function and locals of
`uts46_process`, each piece is in its call's argument list, and the kept
exception is in `Failure`, a local of the same frame
([`gate.md`](../../../../docs/contributors/design/gate.md), "Ruby objects
on the heap").

ferro-time's `format_into` records time's writes and replays them once
time returns, because time's frames hold values on the heap. Recording
here would call no Ruby beneath idna's frames, but the callback would run
for every label before a sink took anything, and no failed write could
stop idna, though Ruby forces neither
([ADR 006](../../../../docs/contributors/adr/006.md)). Calling Ruby for
each piece costs what the RDoc of `process` measures.

## The GVL

Every call keeps the GVL. A call with a domain DNS can look up takes
about a microsecond, too short for releasing and retaking the lock to
pay off, and `to_user_interface` and `process` run Ruby code in the
middle of idna's work, the callback and `process`'s sinks, which needs
the lock anyway. Only input far past
DNS's limits keeps other threads waiting long, as the RDoc's Cost
section measures.

## Dependencies

The extension depends on idna, magnus, rb-sys, and `ferro_idna_core`,
which depends on idna alone. The extension turns on
magnus's `bytes` feature for `RString::to_bytes`, which reads a String's
bytes whatever its encoding (magnus 0.9.4 `src/r_string.rs:1327-1332`),
for the functions that take bytes.

### Cargo features

idna has three features (`Cargo.toml`, `[features]`), and the gem
builds all three in and offers none
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`compiled_data` and `std` are defaults, and `std` turns on `alloc`. idna
does not compile without `compiled_data` or `alloc` (`src/lib.rs:42-43`,
`:48-49`), and `std` only chooses which `Error` trait `Errors`
implements (`src/lib.rs:74-78`), which Ruby code cannot see.

## What the gem leaves unbound

The gem binds every public item of idna 1.1.0, the deprecated `Config`
and `Idna` included, except these, which have no Ruby counterpart:

| idna 1.1.0 | Citation | Why |
|---|---|---|
| `From<Errors> for Result<(), Errors>` | `src/lib.rs:68-72` | a conversion into `Result`, which Ruby expresses by raising |
| `From<PunycodeEncodeError> for ProcessingError` | `src/uts46.rs:441-447` | its source type is `pub(crate)`, so no code outside idna can name it |
| `From<fmt::Error> for PunycodeEncodeError` | `src/punycode.rs:351-355` | its target type is `pub(crate)` |

idna's `pub(crate)` items, such as `Uts46::to_ascii_from_cow`,
`Decoder`, `PunycodeCaller`, and `PunycodeEncodeError`, are outside its
public API (`translation.md`, the hidden-item row).
