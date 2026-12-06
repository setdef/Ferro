<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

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

`Uts46::process` writes to a `W: fmt::Write`. The native layer hands
idna a writer that records each `write_str` (`Pieces` in `uts46.rs`),
and Ruby gives the recorded pieces to the caller's sinks once idna has
returned (`Arguments.write_into`), `sink` first and then `ascii_sink`,
the order idna writes them in (`src/uts46.rs:935`). So the gem calls no
Ruby sink beneath idna's frames, as ferro-time's `format_into` calls
none beneath time's, while idna calls the `output_as_unicode` callback
in the middle of its work.

Recording costs what the RDoc of `process` states: a sink hears nothing
until idna has finished, so the callback runs for every label even when
the sink would have failed at an early one, and an exception from the
callback comes out before any sink is written to.

## The GVL

Every call keeps the GVL. A call with a domain DNS can look up takes
about a microsecond, too short for releasing and retaking the lock to
pay off, and `to_user_interface` and `process` run Ruby code in the
middle of idna's work, which needs the lock anyway. Only input far past
DNS's limits keeps other threads waiting long, as the RDoc's Cost
section measures.

## Dependencies

The extension depends on idna, magnus, and rb-sys alone. It turns on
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
| `From<fmt::Error> for ProcessingError` | `src/uts46.rs:435-439` | a conversion idna applies inside `process`; Ruby code holds no `fmt::Error` |
| `From<PunycodeEncodeError> for ProcessingError` | `src/uts46.rs:441-447` | its source type is `pub(crate)`, so no code outside idna can name it |

idna's `pub(crate)` items, such as `Uts46::to_ascii_from_cow`,
`Decoder`, `PunycodeCaller`, and `PunycodeEncodeError`, are outside its
public API (`translation.md`, the hidden-item row).
