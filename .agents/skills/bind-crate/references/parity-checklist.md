<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Parity checklist

Check each row against the cited crate source and write the citation into
the item's RDoc.

## Names and shape

- Type, method, field, and variant names match the crate's
  (`get_text`, not `text`; `Error::ContentNotAvailable`, not `EmptyError`).
- Every public item at the bound version, listed from the crate's source and
  not from the gem, is bound, translated, or deferred only because it is
  impossible to bind in Ruby, with that said in the RDoc and in the gem's
  design document (CONTRIBUTING.md, "What the project is"). Any other
  deferral is unfinished work, with an issue.
- These are not impossible, so none is a reason to defer: the item is
  `#[deprecated]` (bind it and mark it); no Ruby class exists for its Rust
  type (`Instant` is a `Numeric` reading of the monotonic clock; a change
  to a core class is a refinement); the crate needs something from its host
  application that Ruby's executable cannot supply (the gem supplies the
  equivalent, as a difference Ruby forces); a test resource is hard to get,
  such as a signed application bundle (find a way to test against the real
  resource, and if after a bounded effort none exists on any machine, bind
  it with the tests that can run and report what was tried); the crate's
  API is unsettled (bind what the latest release offers; a later crate
  release is a later gem release). A `#[doc(hidden)]` item is outside the
  crate's public API, so it is recorded as such, not as a deferral.
- Arity follows the crate: an `Option<T>` parameter is still a parameter,
  passed `nil`, not a default the crate lacks.
- Builders hold their receiver (`clipboard.get.text`); options return the
  builder; the terminal method does the work.
- Rust machinery is translated, not ported: lifetimes, moves, `Send`, and
  `Sync` have no Ruby API. Each Cargo feature is built in, dropped, or
  offered at install, as `docs/contributors/design/cargo-features.md`
  sorts it; an offered one is in the gem's `[features]` table, its
  `extconf.rb`, `FEATURES`, and an option set in `tasks/ferro_gems.rb`. A feature is
  offered unless that is impossible; "until someone asks" is unfinished
  work.
- A platform item (`#[cfg(target_os)]`, a platform trait) is defined only on
  that platform, chosen by the extension's own `cfg`, so `defined?` and
  `respond_to?` answer.

## Messages

- Each error variant raises its own class under the crate's `Error`, with
  the crate's `Display` text, verbatim, typos included.
- A `#[non_exhaustive]` enum gets a fallback to the base class.
- A Rust unit test pins each `Display` text the Ruby side copies, so a
  crate upgrade that rewords one fails.

## Values and encodings

- Bytes cross as binary Strings, both ways; text as UTF-8.
- Integers convert through magnus, which raises `RangeError` outside the
  Rust type's range.
- Paths: byte for byte where the platform allows; `to_path` objects are
  accepted through `File.path`.
- A type Rust has and Ruby lacks (`Instant`, `Duration`) maps to the value
  Ruby code already uses for it, written down as a decision.

## Failure

- No input reachable from Ruby panics the crate. Calls run under
  `catch_unwind`; known panics are refused first with the crate's error.
- A lock poisoned by a panic is recovered, or the reason it cannot be is
  written down.
- A `LoadError` from the extension surfaces with its real message.
- Settings the platform's crate lacks are refused by the native layer, not
  silently ignored.

## Concurrency

- Ractor safety follows the crate's types (`Send`, `Sync`): mark the
  extension Ractor-safe when they allow it, and test a call from a non-main
  Ractor.
- A call that can block runs with the GVL released, touching no Ruby object
  while unlocked, with a test that another thread makes progress.
- Each `unsafe` block has a `SAFETY` comment citing its source.

## Documentation

- Every behavioral caveat in the crate's rustdoc is ported (dropping the
  clipboard before exit, Windows' single-thread clipboard, Linux ownership).
- Every deviation is in the RDoc or README a user reads and in the gem's
  design document, with the item of ADR 006's order that justifies it.
- Every doc comment is Markdown on its declaration in `sig/`, and a
  citation links the crate's published source at the bound version.
