<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-zerotrie

ferro-zerotrie binds zerotrie, the crate of tries that map byte strings to
numbers, which ICU4X's crates use
([ADR 008](../../../../docs/contributors/adr/008.md), #516). This document
holds what spans its files: what the shared library holds, where it takes
the crates below zerotrie from, why every system loads it, which features it is
built with, and what another gem's build has to match to use it. Citations
are to zerotrie 0.2.5, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_zerotrie_dylib` is a Rust `dylib` that depends on zerotrie from
crates.io and re-exports it, and `ext/ferro_zerotrie` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library holds

Much of the crate is generic or marked `#[inline]`, which the crate that
uses it compiles. The rest is compiled into the library, such as the
`Display` of `ZeroTrieBuildError` (`src/error.rs:8-10`) and the `probe`
methods of the cursors (`src/cursor.rs:399`). The library exports
functions of the crate and no static (seen in the symbols of the library,
on macOS arm64), so two copies of zerotrie would share no state. The
library is there because rustc refuses to build a crate that uses two
shared libraries which both contain zerotrie (#470, "Facts").

## The crates below it

zerotrie takes `LiteMap` from litemap, `ZeroVec` from zerovec, which its
`dense` module stores tries in, `Yokeable` from yoke, and `ZeroFrom` from
zerofrom. Each is a shared library of its own gem, so
`ferro_zerotrie_dylib` takes the four crates from those, by depending on
their library crates and referring to them
([`gems/litemap/docs/contributors/design.md`](../../../litemap/docs/contributors/design.md),
"A gem that uses ferro-litemap";
[`gems/yoke/docs/contributors/design.md`](../../../yoke/docs/contributors/design.md),
"A gem that uses ferro-yoke";
[`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"A gem that uses ferro-zerofrom";
[`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec"). Without the reference to litemap's or
zerovec's, a crate that uses `ferro_zerotrie_dylib` and that crate's library
fails to build, with "cannot satisfy dependencies so `litemap` only shows up
once", or the same for zerovec. zerovec's library takes yoke and zerofrom
from their gems' libraries, so the build succeeds without the references to
those two (all four checked on macOS arm64). The library refers to them all
the same, as it does for each shared library of a crate it uses. yoke uses
stable_deref_trait, which zerotrie reaches only through yoke, so
`ferro_zerotrie_dylib` doesn't name it. `test/test_sharing.rb` builds a
crate that uses all of them.

`extconf.rb` copies the library crates of litemap, yoke, zerofrom, zerovec,
and stable_deref_trait into `ext/`, beside those of ferro-rb_sys,
ferro-bytes, and ferro-magnus, and the gem carries none of those libraries.
macOS records them, so `lib/ferro/zerotrie.rb` requires their gems before
the extension, on every system.

## Where the library is found

The extension refers to the `Display` of `ZeroTrieBuildError`, so that
every system's linker records the library, as
[`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates", explains. Loading ferro-zerotrie therefore puts the library
in the process for another gem's extension, which may import the crate's
code from it and has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_zerotrie_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/zerotrie.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

A function added to the library for the extension to refer to lost: the
crate has compiled code to refer to, and a gem adds nothing its crate
lacks.

## zerotrie's features

zerotrie has no default features. The library is built with five:

- `alloc`, `dense`, and `litemap` add items Ruby code is to reach: the
  builders and iterators that allocate, the `dense` module, and the
  conversions to and from litemap's `LiteMap`
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
- `yoke` and `zerofrom` implement yoke's and zerofrom's traits, which only
  Rust code reaches, and `cargo-features.md` would drop them. They are built
  in because `icu_properties` 2.4.0 asks for them and doesn't compile
  without them.

`serde`, `databake`, and `zerovec` implement other crates' traits, which only
Rust code can reach, so they are dropped. No feature is one an installer can
choose.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of zerotrie, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of zerotrie
beside the extension, and `make install` installs it there.

## A gem that uses ferro-zerotrie

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-zerotrie and
without it. Such a gem uses ferro-litemap, ferro-yoke, ferro-zerofrom,
ferro-zerovec, and ferro-stable_deref_trait too, and does for each what its
design document lists. For zerotrie it:

- holds `ferro_zerotrie_dylib` at `ext/ferro_zerotrie_dylib`, the path it
  has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-zerotrie it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_zerotrie_dylib` and refers to it in its code;
- asks zerotrie for no feature the library lacks;
- locks zerotrie and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-zerotrie at its exact version, and requires
  `ferro/zerotrie` before its extension.

## What it doesn't do

- It doesn't bind any item of zerotrie yet, so `Ferro::Zerotrie::Native` is
  empty.
- Its library wraps none of zerotrie's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of zerotrie
  of their own (#527, #528, #529).
