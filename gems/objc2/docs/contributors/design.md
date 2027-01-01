<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-objc2

ferro-objc2 binds objc2, the crate through which Rust reaches the
Objective-C runtime, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #605). The programs of
ferro-arboard, ferro-global_hotkey, ferro-notify_rust, ferro-rfd, and
ferro-tao use it, on macOS alone, and it is the first gem whose crate not
every system's Ferro gems use. What that means for each such gem, and why,
is in
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use". This document holds what else spans the
gem's files: what the shared library is, how dyld finds it, which features
it is built with, and what another gem's build has to match to use it.
Citations are to objc2 0.6.5, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_objc2_dylib` is a Rust `dylib` that depends on objc2 from
crates.io and does nothing but re-export it, and `ext/ferro_objc2` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

Both depend on objc2 with no `cfg` of their own, because no build compiles
them on another system. objc2 itself refuses one: off Apple's systems it
fails with a `compile_error!` unless a GNUstep feature is on
(`src/lib.rs:219`).

## Where the library is found

The library's install name is `@rpath/libferro_objc2_dylib.dylib`, which
`build.rs` gives it, and the extension carries an rpath of `@loader_path`.
macOS's linker records a library that an extension is linked with whether or
not the extension imports a symbol from it
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"), so the extension only names the crate, and
doesn't refer to a function of objc2's to keep the library, as ferro-memchr's
extension does for Linux and Windows. Loading ferro-objc2 puts the library
in the process for another gem's extension, which has no search path to it.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, on the libraries of rb-sys and bytes that ferro-rb_sys and
ferro-bytes carry, and builds as ferro-magnus's design document lists for a
gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). `extconf.rb` leaves out what the other
gems' have for Windows alone: the short target folder, and the RbConfig keys
that differ only in case
([`repository.md`](../../../../docs/contributors/design/repository.md), "Long
paths on Windows" and "magnus and rb-sys on Ruby 4.1").

## objc2's features

The library is built with `default`, which is `std`, which turns on `alloc`
(`Cargo.toml`, `[features]`). `cargo tree -e normal,no-proc-macro` for
`aarch64-apple-darwin` lists those three, and no other, for objc2 in each of
the five programs, in their default builds and in every option set they
offer. Cargo hashes a crate's features into the names of its symbols, so a
gem that uses the library builds objc2 with these, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds objc2's items sorts the rest into those the gem builds in and
those it drops.

## A gem that uses ferro-objc2

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-objc2 and without it. Such a gem uses ferro-rb_sys too, and does for
objc2 what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For objc2 it:

- holds `ferro_objc2_dylib` at `ext/ferro_objc2_dylib`, the path it has
  here, on every system, copied from the ferro-objc2 it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_objc2_dylib` under
  `[target.'cfg(target_os = "macos")'.dependencies]`, and refers to it in
  code under the same `cfg`;
- asks objc2 for no feature the library lacks;
- locks objc2 and objc2-encode, the crate below it, at the versions this
  gem's `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-objc2 at a range of its releases, and requires `ferro/objc2`
  before its extension, on every system.

## What it doesn't do

- It doesn't bind any item of objc2 yet, so `Ferro::Objc2::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
