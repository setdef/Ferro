<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-tinystr

ferro-tinystr binds tinystr, the crate of ASCII strings of bounded length,
which ICU4X's crates use
([ADR 008](../../../../docs/contributors/adr/008.md), #520). This document
holds what spans its files: what the shared library holds, where it takes
zerovec from, why every system loads it, which features it is built with,
and what another gem's build has to match to use it. Citations are to
tinystr 0.8.5, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions
the gem builds with.

## Two crates

`ext/ferro_tinystr_dylib` is a Rust `dylib` that depends on tinystr from
crates.io and re-exports it, and `ext/ferro_tinystr` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## zerovec

With its `zerovec` feature, tinystr implements zerovec's traits for its
types (`src/ule.rs`), and ferro-zerovec holds zerovec as a shared library.
rustc refuses to build a crate that uses two shared libraries which both
contain a third (#470, "Facts"), so `ferro_tinystr_dylib` takes zerovec
from that library, by depending on its crate and referring to it
([`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec"). zerovec's library takes `ZeroFrom` from
zerofrom and `Yokeable` from yoke, from their gems' libraries, which
`ferro_tinystr_dylib` reaches only through zerovec, so it doesn't name them.
Without the reference to zerovec's crate, a crate that uses
`ferro_tinystr_dylib` and that library fails to build, with "cannot satisfy
dependencies so `zerovec` only shows up once", and the same for each crate
below zerovec.

`extconf.rb` copies the library crates of zerovec, yoke, zerofrom, and
stable_deref_trait into `ext/`, beside those of ferro-rb_sys, ferro-bytes,
and ferro-magnus, and the gem carries none of their libraries. On macOS
`ferro_tinystr_dylib` records them, so `lib/ferro/tinystr.rb` requires
`ferro/zerovec`, which requires the other three gems, before the extension,
on every system.

## Where the library is found

Most of tinystr is generic or `#[inline]`, and the crate that calls such a
function compiles it. The library holds code for the rest, such as the
`Display` of `ParseError` (`src/error.rs`), which another gem's Rust imports
when it shows the error's message. So every system has to load the library,
and the extension refers to that `Display`, since the linkers of Linux and
Windows record a library only for a symbol the extension refers to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates"). Loading ferro-tinystr puts the library in the process for
another gem's extension, which has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_tinystr_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/tinystr.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

A function added to the library for the extension to refer to would do the
same, and lost because the crate has no such function, and a gem adds
nothing its crate lacks.

## tinystr's features

The library is built with two:

- `alloc`, the crate's default, adds the items that allocate, such as
  `PartialEq<String>`
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
  ICU4X's crates ask for tinystr without it, and a workspace that depends on
  `ferro_tinystr_dylib` builds tinystr with it all the same, since Cargo
  unifies the features of a crate.
- `zerovec` implements zerovec's traits for tinystr's types. It reaches only
  Rust, which `cargo-features.md` would drop. It is built in because ICU4X's
  crates ask for it and don't compile without it.

`serde` and `databake` implement other crates' traits, which only Rust code
can reach, and `std` does nothing (tinystr's `Cargo.toml.orig`), so the
three are dropped. No feature is one an installer can choose.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of tinystr, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of tinystr beside
the extension, and `make install` installs it there.

## A gem that uses ferro-tinystr

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-tinystr and without
it. Such a gem uses ferro-zerovec, ferro-yoke, ferro-zerofrom, and
ferro-stable_deref_trait too, and does for each what its design document
lists. For tinystr it:

- holds `ferro_tinystr_dylib` at `ext/ferro_tinystr_dylib`, the path it has
  here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-tinystr it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_tinystr_dylib` and refers to it in its code;
- asks tinystr for no feature the library lacks;
- locks tinystr and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-tinystr at its exact version, and requires `ferro/tinystr`
  before its extension.

## What it doesn't do

- It doesn't bind any item of tinystr yet, so `Ferro::Tinystr::Native` is
  empty.
- Its library wraps none of tinystr's types yet, so no value of them crosses
  between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of tinystr
  of their own (#527, #528, #529), and ferro-tao's does too (#564).
