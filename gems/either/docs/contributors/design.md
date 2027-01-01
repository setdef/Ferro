<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-either

ferro-either binds either, the crate whose `Either` type holds a value of one
of two types, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). itertools below
usage-lib, and itertools and rayon below image, which notify-rust uses, are
built on it. This document holds what spans its files: why a crate with no
compiled code is a shared library, when a system loads it, which release and
features it is built with, and what another gem's build has to match to use
it. Citations are to either 1.19.0, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_either_dylib` is a Rust `dylib` that depends on either from
crates.io and does nothing but re-export it, and `ext/ferro_either` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## Why a library with no code

`Either<L, R>` is generic over both types it holds, as are its methods and
its trait implementations (`src/lib.rs`, `src/iterator.rs`), so rustc
compiles each into the crate that uses it, and the library holds the crate's
metadata and no code for another crate to import. It is a shared library all
the same, because rustc refuses to build a crate that uses two Rust shared
libraries which both contain either, and builds it when either is a shared
library of its own (#470, "Facts").

## Where the library is found

The extension refers to the library and imports nothing from it, so each
system's linker decides by its own rule whether the extension depends on it,
as ferro-zerofrom's design document describes
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"): macOS records the library, by the install name
`build.rs` gives it, and the extension carries an rpath of `@loader_path`,
while on Linux and Windows nothing loads it. The other ways it weighed lose
here too. An item that compiles code into the library, such as a type magnus
wraps there, would make the extension import it, and then Linux and Windows
need what ferro-percent_encoding does for them
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Where the library is found").

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native layer
does ([ADR 009](../../../../docs/contributors/adr/009.md)), from
ferro-magnus's shared library, on the libraries of rb-sys and bytes that
ferro-rb_sys and ferro-bytes carry, and builds as ferro-magnus's design
document lists for a gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

## The release and ferro-rb_sys's lockfile

rb-sys's build script uses bindgen, which reaches either through itertools,
and a Cargo workspace holds one release of either 1. Cargo hashes the release
of each crate below rb-sys, its build script's among them, into the names of
rb-sys's symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). So the either this gem binds is also the one
that ferro-rb_sys's `Cargo.lock`, and every gem's that uses its library,
locks below rb-sys, and moving this gem to another release of either moves
all of them. 1.19.0 is either's latest release.

## either's features

The crate has `std`, its default, `use_std`, an older name that turns `std`
on, and `serde` (`Cargo.toml`, `[features]`). The library is built with `std`
and `use_std`, the union of what `cargo tree` shows the crates in Ferro's
gems asking of either on Linux, macOS, and Windows, in every option set:
ferro-usage_lib and ferro-notify_rust ask for both, through the crates below
usage-lib and image, and
no other gem's program contains either. Cargo hashes a crate's features into
the names of its symbols, so a gem that uses the library builds either with
these, and no feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`serde` is left out, since no gem's program asks for it, and whoever binds
either's items sorts it into those the gem builds in and those it drops.

## A gem that uses ferro-either

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-either and without
it. Such a gem:

- holds `ferro_either_dylib` at `ext/ferro_either_dylib`, the path it has
  here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-either it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_either_dylib` and refers to it in its code, since rustc
  links a crate only where code refers to it;
- asks either for no feature the library lacks;
- locks either at this gem's version;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-either at a range of its releases, and requires `ferro/either`
  before its extension.

## What it doesn't do

- It doesn't bind any item of either yet, so `Ferro::Either::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
