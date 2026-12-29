<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-objc2_core_foundation

ferro-objc2_core_foundation binds objc2-core-foundation, the crate through
which Rust uses Core Foundation, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #605). The programs of
ferro-arboard, ferro-global_hotkey, ferro-notify_rust, ferro-rfd, and
ferro-tao use it, on macOS alone. No other system's Ferro gems use it, so
the gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes, and is built as ferro-objc2 is
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md)):
its two crates, how dyld finds the library, and how the extension reaches
Ruby are in that document. This one holds what is objc2-core-foundation's:
what the library holds, which features it is built with, and what another
gem's build has to match to use it. Citations are to
objc2-core-foundation 0.3.2, rustc 1.100.1, and Cargo 1.100.1, the versions
the gem builds with.

## What the library holds

The library holds the crate's Rust methods over Core Foundation's functions,
such as `CFString::from_str` (`src/string.rs:32`), which the fixture calls,
and leaves the functions themselves to the framework.

objc2-core-foundation is built on objc2, block2, libc, bitflags, and
dispatch2, which other gems' programs use too, and a crate can't use two
shared libraries that each contain a third (#470, "Facts"). So
`ferro_objc2_core_foundation_dylib` depends on the library crates of
ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags, and ferro-dispatch2,
which `extconf.rb` copies into `ext/` from the releases `needs.yml` lists,
and `lib/ferro/objc2_core_foundation.rb` requires those gems first, so that
dyld answers the requests for their libraries with the copies they loaded.

## objc2-core-foundation's features

The library is built with `default` and `CFBase`. `cargo tree -e
normal,no-proc-macro` for `aarch64-apple-darwin` lists a part of these 54
features, most of them the name of one of Core Foundation's headers, for
each program: from 19 for ferro-tao's to 53, all of `default`, for
ferro-notify_rust's with `preview-macos-un`. `CFBase` gates nothing
(`Cargo.toml`, `[features]`), and `default` leaves it out, but a crate in
ferro-rfd's program asks for it, and Cargo hashes it into the symbols' names
all the same.

`block2`, `dispatch2`, and `libc` are among the features only
`preview-macos-un` asks for, so without that option set the library would be
built on objc2 and bitflags alone. It has them in every build, because one
library serves every gem.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds objc2-core-foundation with these, and no feature is
one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds objc2-core-foundation's items sorts the rest into those the
gem builds in and those it drops.

## A gem that uses ferro-objc2_core_foundation

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-objc2_core_foundation and without it. Such a gem does for each of
ferro-rb_sys, ferro-objc2, ferro-block2, ferro-libc, ferro-bitflags, and
ferro-dispatch2 what their design documents list, and does for
objc2-core-foundation what ferro-objc2's lists for objc2
([`gems/objc2/docs/contributors/design.md`](../../../objc2/docs/contributors/design.md),
"A gem that uses ferro-objc2"): it holds `ferro_objc2_core_foundation_dylib`
at `ext/ferro_objc2_core_foundation_dylib` on every system, and depends on
it on macOS alone.

## What it doesn't do

- It doesn't bind any item of objc2-core-foundation yet, so
  `Ferro::Objc2CoreFoundation::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
