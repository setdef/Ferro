<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-potential_utf

ferro-potential_utf binds potential_utf, the crate of string and character
types whose contents aren't checked to be valid Unicode, which ICU4X's
crates use ([ADR 008](../../../../docs/contributors/adr/008.md), #518).
This document holds what spans its files: what the shared library holds,
where it takes zerovec and writeable from, why every system loads it, which
features it is built with, and what another gem's build has to match to use
it. Citations are to potential_utf 0.1.6, magnus 0.9.4, rustc 1.100.1, and
Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_potential_utf_dylib` is a Rust `dylib` that depends on
potential_utf from crates.io and re-exports it, and
`ext/ferro_potential_utf` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## zerovec and writeable

potential_utf implements zerovec's traits and writeable's `TryWriteable` for
its types, and their gems hold those two crates as shared libraries. rustc
refuses to build a crate that uses two shared libraries which both contain a
third (#470, "Facts"), so `ferro_potential_utf_dylib` takes each of the two
from its gem's library, by depending on that library's crate and referring to
it
([`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec";
[`gems/writeable/docs/contributors/design.md`](../../../writeable/docs/contributors/design.md),
"A gem that uses ferro-writeable"). zerovec's library takes zerofrom and yoke
from their gems' libraries, and yoke's takes stable_deref_trait from its, so
`ferro_potential_utf_dylib` doesn't depend on the three.

`extconf.rb` copies the library crates of zerovec, writeable, and the three
below zerovec into `ext/`, beside those of ferro-rb_sys, ferro-bytes, and
ferro-magnus, and the gem carries none of their libraries. macOS records the
libraries of zerovec and writeable in `ferro_potential_utf_dylib`, so
`lib/ferro/potential_utf.rb` requires their gems before the extension, on
every system.

## Where the library is found

Most of potential_utf's functions are marked `#[inline]`, and the crate that
calls such a function compiles it. The library holds code for the rest, such
as the `Debug` of `PotentialUtf8` (`src/ustr.rs`), which another gem's Rust
imports when it formats one. So every system has to load the library, and the
extension refers to that `Debug`, since the linkers of Linux and Windows
record a library only for a symbol the extension refers to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates"). Loading ferro-potential_utf puts the library in the process
for another gem's extension, which has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_potential_utf_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/potential_utf.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

A function added to the library for the extension to refer to would do the
same, and lost because the crate has no such function, and a gem adds
nothing its crate lacks.

## potential_utf's features

The library is built with three:

- `alloc`, the crate's default, adds the items that allocate, such as
  `PotentialUtf8::from_boxed_str`. It turns `writeable` on too, since it asks
  for `writeable/alloc`.
- `writeable` implements writeable's `TryWriteable` for `&PotentialUtf8` and
  `&PotentialUtf16`, whose methods are methods Ruby code is to call
  ([`translation.md`](../../../../docs/contributors/design/translation.md),
  the row for another crate's trait).
- `zerovec` adds `PotentialCodePoint::to_unaligned` and implements zerovec's
  traits for the crate's types, which let zerovec's vectors and maps hold
  them. ICU4X's crates ask for it.

`serde` and `databake` implement other crates' traits, which only Rust code
can reach, so both are dropped
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Cargo hashes a crate's features into the names of its symbols, so no feature
is one an installer can choose. A workspace that depends on
`ferro_potential_utf_dylib` builds potential_utf with the three even where
its other crates ask for fewer.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of potential_utf, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of potential_utf
beside the extension, and `make install` installs it there.

## A gem that uses ferro-potential_utf

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-potential_utf and
without it. Such a gem uses ferro-zerovec and ferro-writeable too, and the
gems ferro-zerovec's design document lists, and does for each what its
design document lists. For potential_utf it:

- holds `ferro_potential_utf_dylib` at `ext/ferro_potential_utf_dylib`, the
  path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-potential_utf
  it requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_potential_utf_dylib` and refers to it in its code;
- asks potential_utf for no feature the library lacks;
- locks potential_utf and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-potential_utf at its exact version, and requires
  `ferro/potential_utf` before its extension.

## What it doesn't do

- It doesn't bind any item of potential_utf yet, so
  `Ferro::PotentialUtf::Native` is empty.
- Its library wraps none of potential_utf's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  potential_utf of their own (#527, #528, #529).
