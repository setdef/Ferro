<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-icu_collections

ferro-icu_collections binds icu_collections, the crate of the sets of code
points and the tries that ICU4X's crates look text up in
([ADR 008](../../../../docs/contributors/adr/008.md), #521). This document
holds what spans its files: what the shared library holds, where it takes
the crates below it from, why every system loads it, which features it is
built with, and what another gem's build has to match to use it. Citations
are to icu_collections 2.4.0, magnus 0.9.4, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_icu_collections_dylib` is a Rust `dylib` that depends on
icu_collections from crates.io and re-exports it, and
`ext/ferro_icu_collections` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## The crates below it

icu_collections uses potential_utf, utf8_iter, yoke, zerofrom, and zerovec,
whose gems hold them as shared libraries. rustc refuses to build a crate that
uses two shared libraries which both contain a third (#470, "Facts"), so
`ferro_icu_collections_dylib` takes each of the five from its gem's library,
by depending on that library's crate and referring to it
([`gems/potential_utf/docs/contributors/design.md`](../../../potential_utf/docs/contributors/design.md),
"A gem that uses ferro-potential_utf";
[`gems/utf8_iter/docs/contributors/design.md`](../../../utf8_iter/docs/contributors/design.md),
"A gem that uses ferro-utf8_iter";
[`gems/yoke/docs/contributors/design.md`](../../../yoke/docs/contributors/design.md),
"A gem that uses ferro-yoke";
[`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"A gem that uses ferro-zerofrom";
[`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec"). Without the reference to utf8_iter's
library, a crate that uses it beside `ferro_icu_collections_dylib` fails to
build, with "cannot satisfy dependencies so `utf8_iter` only shows up once".
`test/test_sharing.rb` builds such a crate. potential_utf's library takes
writeable from its gem's, and yoke's takes stable_deref_trait from its, so
`ferro_icu_collections_dylib` doesn't depend on those two.

`extconf.rb` copies the library crates of the five, writeable, and
stable_deref_trait into `ext/`, beside those of ferro-rb_sys, ferro-bytes,
and ferro-magnus, and the gem carries none of their libraries. macOS records
the libraries of all seven in `ferro_icu_collections_dylib`, so
`lib/ferro/icu_collections.rb` requires their gems before the extension, on
every system.

## Where the library is found

Much of icu_collections is generic or `#[inline]`, and the crate that calls
such a function compiles it. The library holds code for the rest, such as
the `Display` of `CodePointTrieError` (`src/codepointtrie/error.rs`), which
another gem's Rust imports when it shows the error's message. So every system
has to load the library, and the extension refers to that `Display`, since
the linkers of Linux and Windows record a library only for a symbol the
extension refers to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates"). Loading ferro-icu_collections puts the library in the process
for another gem's extension, which has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_icu_collections_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/icu_collections.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

A function added to the library for the extension to refer to would do the
same, and lost because the crate has no such function, and a gem adds
nothing its crate lacks.

## icu_collections's features

icu_collections has no default features. The library is built with `alloc`,
which adds the crate's builders, `CodePointInversionListBuilder` and
`CodePointTrieBuilder`, and its other items that allocate, which Ruby code is
to reach. `serde` and `databake` implement other crates' traits, which only
Rust code can reach, so both are dropped
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Cargo hashes a crate's features into the names of its symbols, so no feature
is one an installer can choose. A workspace that depends on
`ferro_icu_collections_dylib` builds icu_collections with `alloc` even where
its other crates don't ask for it.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of icu_collections, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of
icu_collections beside the extension, and `make install` installs it there.

## A gem that uses ferro-icu_collections

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-icu_collections and
without it. Such a gem uses ferro-potential_utf, ferro-utf8_iter,
ferro-yoke, ferro-zerofrom, and ferro-zerovec too, and the gems their design
documents list, and does for each what its design document lists. For
icu_collections it:

- holds `ferro_icu_collections_dylib` at `ext/ferro_icu_collections_dylib`,
  the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-icu_collections
  it requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_icu_collections_dylib` and refers to it in its code;
- asks icu_collections for no feature the library lacks;
- locks icu_collections and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-icu_collections at its exact version, and requires
  `ferro/icu_collections` before its extension.

## What it doesn't do

- It doesn't bind any item of icu_collections yet, so
  `Ferro::IcuCollections::Native` is empty.
- Its library wraps none of icu_collections's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  icu_collections of their own (#527, #528, #529).
