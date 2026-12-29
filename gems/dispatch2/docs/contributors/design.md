<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-dispatch2

ferro-dispatch2 binds dispatch2, the crate through which Rust uses Grand
Central Dispatch, so that a process holds one copy of it ([ADR
008](../../../../docs/contributors/adr/008.md), #605). The programs of
ferro-rfd and ferro-tao use it, ferro-notify_rust's with
`preview-macos-un`, and ferro-global_hotkey's through
ferro-objc2_app_kit's library, on macOS alone. No other system's Ferro gems
use it, so the gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes, and is built as ferro-objc2 is
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md)):
its two crates, how dyld finds the library, and how the extension reaches
Ruby are in that document. This one holds what is dispatch2's: what the
library holds, which features it is built with, and what another gem's build
has to match to use it. Citations are to dispatch2 0.3.1, rustc 1.100.1, and
Cargo 1.100.1, the versions the gem builds with.

## What the library holds

Much of dispatch2 is declarations of functions that macOS defines, and
methods over them that are generic over a closure, which the crate that
calls them compiles. The library holds the rest, such as
`DispatchData::from_static_bytes` and `to_vec` (`src/data.rs:50`, `:112`),
which the fixture calls.

dispatch2 is built on objc2, block2, libc, and bitflags, which other gems'
programs use too, and a crate can't use two shared libraries that each
contain a third (#470, "Facts"). So `ferro_dispatch2_dylib` depends on the
library crates of ferro-objc2, ferro-block2, ferro-libc, and ferro-bitflags,
which `extconf.rb` copies into `ext/` from the releases `needs.yml` lists,
and `lib/ferro/dispatch2.rb` requires those gems first, so that dyld answers
the requests for their libraries with the copies they loaded.

## dispatch2's features

The library is built with `default`, which turns on every feature the crate
has: `std`, `alloc`, `block2`, `libc`, and `objc2` (`Cargo.toml`,
`[features]`). `cargo tree -e normal,no-proc-macro` for
`aarch64-apple-darwin` lists them all for ferro-rfd's and ferro-tao's
programs, and `alloc` and `objc2` for ferro-notify_rust's with
`preview-macos-un`.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds dispatch2 with these, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds dispatch2's items sorts the rest into those the gem builds in
and those it drops.

## A gem that uses ferro-dispatch2

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-dispatch2 and without it. Such a gem does for each of ferro-rb_sys,
ferro-objc2, ferro-block2, ferro-libc, and ferro-bitflags what their design
documents list, and does for dispatch2 what ferro-objc2's lists for objc2
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md),
"A gem that uses ferro-objc2"): it holds `ferro_dispatch2_dylib` at
`ext/ferro_dispatch2_dylib` on every system, and depends on it on macOS
alone.

## What it doesn't do

- It doesn't bind any item of dispatch2 yet, so `Ferro::Dispatch2::Native`
  is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
