<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-block2

ferro-block2 binds block2, the crate that makes Apple's C blocks from Rust
closures, so that a process holds one copy of it ([ADR
008](../../../../docs/contributors/adr/008.md), #605). The programs of
ferro-global_hotkey, ferro-notify_rust, ferro-rfd, and ferro-tao use it, on
macOS alone. No other system's Ferro gems use it, so the gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes, and is built as ferro-objc2 is
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md)):
its two crates, how dyld finds the library, and how the extension reaches
Ruby are in that document. This one holds what is block2's: what the library
holds, which features it is built with, and what another gem's build has to
match to use it. Citations are to block2 0.6.2, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## What the library holds

Nearly all of block2 is generic over a block's arguments, its result, and
the closure, so the crate that makes or calls a block compiles that code.
The library holds the rest, such as the function that panics when
`RcBlock::new` can't allocate (`src/rc_block.rs`, `rc_new_fail`), which the
fixture's closure imports.

block2 is built on objc2, which other gems' programs use too, and a crate
can't use two shared libraries that each contain a third (#470, "Facts"). So
`ferro_block2_dylib` depends on the library crate of ferro-objc2, which
`extconf.rb` copies into `ext/` from the release `needs.yml` lists, and
`lib/ferro/block2.rb` requires that gem first, so that dyld answers the
request for that gem's library with the copy it loaded.

## block2's features

The library is built with `default`, which is `std`, which turns on `alloc`
(`Cargo.toml`, `[features]`). `cargo tree -e normal,no-proc-macro` for
`aarch64-apple-darwin` lists those three for ferro-global_hotkey's,
ferro-rfd's, and ferro-tao's programs in every option set, and for
ferro-notify_rust's with `preview-macos-un`; its default build asks for
`alloc` alone.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds block2 with these, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds block2's items sorts the rest into those the gem builds in and
those it drops.

## A gem that uses ferro-block2

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-block2 and without it. Such a gem does for each of ferro-rb_sys and
ferro-objc2 what their design documents list, and does for block2 what
ferro-objc2's lists for objc2
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md),
"A gem that uses ferro-objc2"): it holds `ferro_block2_dylib` at
`ext/ferro_block2_dylib` on every system, and depends on it on macOS alone.

## What it doesn't do

- It doesn't bind any item of block2 yet, so `Ferro::Block2::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
