<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-core_foundation_sys

ferro-core_foundation_sys binds core-foundation-sys, the crate that declares
Core Foundation's C API, so that a process holds one copy of it ([ADR
008](../../../../docs/contributors/adr/008.md), #605). The programs of
ferro-notify_rust and ferro-tao use it, on macOS alone. No other system's
Ferro gems use it, so the gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes, and is built as ferro-objc2 is
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md)):
its two crates, how dyld finds the library, and how the extension reaches
Ruby are in that document. This one holds what is core-foundation-sys's:
what the library holds, which features it is built with, and what another
gem's build has to match to use it. Citations are to
core-foundation-sys 0.8.7, rustc 1.100.1, and Cargo 1.100.1, the versions
the gem builds with.

## What the library holds

Nearly all of core-foundation-sys is declarations of functions and constants
that Core Foundation defines, constants, and functions marked `#[inline]`,
which leave nothing to import from the library. The library holds the
crate's own static values, such as `kCFCharacterSetLetter`
(`src/characterset.rs:22`), which the fixture imports.

## core-foundation-sys's features

The library is built with `default`, which is `link` (`Cargo.toml`,
`[features]`). `cargo tree -e normal,no-proc-macro` for
`aarch64-apple-darwin` lists both for ferro-notify_rust's program in every
option set, and `link` alone for ferro-tao's.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds core-foundation-sys with these, and no feature is
one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds core-foundation-sys's items sorts the rest into those the gem
builds in and those it drops.

## A gem that uses ferro-core_foundation_sys

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-core_foundation_sys and without it. Such a gem uses ferro-rb_sys too,
does for it what its design document lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"), and does for core-foundation-sys what
ferro-objc2's lists for objc2
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md),
"A gem that uses ferro-objc2"): it holds `ferro_core_foundation_sys_dylib`
at `ext/ferro_core_foundation_sys_dylib` on every system, and depends on it
on macOS alone.

## What it doesn't do

- It doesn't bind any item of core-foundation-sys yet, so
  `Ferro::CoreFoundationSys::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
