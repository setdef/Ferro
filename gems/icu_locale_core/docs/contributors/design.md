<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-icu_locale_core

ferro-icu_locale_core binds icu_locale_core, the crate of Unicode language
and locale identifiers, which ICU4X's crates use
([ADR 008](../../../../docs/contributors/adr/008.md), #522). This document
holds what spans its files: what the shared library holds, where it takes
the crates it uses from, why every system loads it, which features it is
built with, and what another gem's build has to match to use it. Citations
are to icu_locale_core 2.4.0, magnus 0.9.4, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_icu_locale_core_dylib` is a Rust `dylib` that depends on
icu_locale_core from crates.io and re-exports it, and
`ext/ferro_icu_locale_core` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## litemap, tinystr, writeable, and zerovec

icu_locale_core keeps its subtags in tinystr's strings and its extensions in
litemap's maps, writes itself with writeable, and, with its `zerovec`
feature, implements zerovec's traits for its subtags (`src/helpers.rs`). A
gem holds each of the four as a shared library. rustc refuses to build a
crate that uses two shared libraries which both contain a third (#470,
"Facts"), so `ferro_icu_locale_core_dylib` takes each of the four from its
gem's library, by depending on that library's crate and referring to it
([`gems/litemap/docs/contributors/design.md`](../../../litemap/docs/contributors/design.md),
"A gem that uses ferro-litemap";
[`gems/tinystr/docs/contributors/design.md`](../../../tinystr/docs/contributors/design.md),
"A gem that uses ferro-tinystr";
[`gems/writeable/docs/contributors/design.md`](../../../writeable/docs/contributors/design.md),
"A gem that uses ferro-writeable";
[`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec"). zerovec's library takes zerofrom and yoke
from their gems' libraries, and yoke's takes stable_deref_trait from its, so
`ferro_icu_locale_core_dylib` doesn't depend on the three.

`extconf.rb` copies the library crates of litemap, tinystr, writeable,
zerovec, and the three below zerovec into `ext/`, beside those of
ferro-rb_sys, ferro-bytes, and ferro-magnus, and the gem carries none of
their libraries. macOS records the libraries of the four in
`ferro_icu_locale_core_dylib`, litemap's among them though it holds no code,
so `lib/ferro/icu_locale_core.rb` requires their gems before the extension,
on every system.

## Where the library is found

Much of icu_locale_core is generic or `#[inline]`, and the crate that calls
such a function compiles it. The library holds code for the rest, such as
the `Display` of `ParseError` (`src/parser/errors.rs`), which another gem's
Rust imports when it shows the error's message. So every system has to load
the library, and the extension refers to that `Display`, since the linkers
of Linux and Windows record a library only for a symbol the extension refers
to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates"). Loading ferro-icu_locale_core puts the library in the process
for another gem's extension, which has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_icu_locale_core_dylib.dylib`, and the extension carries
  an rpath of `@loader_path`.
- Windows: `lib/ferro/icu_locale_core.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

A function added to the library for the extension to refer to would do the
same, and lost because the crate has no such function, and a gem adds
nothing its crate lacks.

## icu_locale_core's features

The crate has no default feature. The library is built with two:

- `alloc` adds the items that allocate, such as `Locale::try_from_str`
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
  It turns on `alloc` in litemap, tinystr, and writeable, whose libraries
  are built with it.
- `zerovec` implements zerovec's traits for the crate's subtags, which let
  zerovec's vectors and maps hold them. It reaches only Rust, which
  `cargo-features.md` would drop. It is built in because ICU4X's crates ask
  for it, as `cargo tree -e normal,no-proc-macro,features` shows for
  icu_properties in ferro-idna, ferro-url, and ferro-urlpattern.

`serde` and `databake` implement other crates' traits, which only Rust code
can reach, so both are dropped. No feature is one an installer can choose,
since Cargo hashes a crate's features into the names of its symbols. A
workspace that depends on `ferro_icu_locale_core_dylib` builds
icu_locale_core with the two even where its other crates ask for fewer.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of icu_locale_core, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of
icu_locale_core beside the extension, and `make install` installs it there.

## A gem that uses ferro-icu_locale_core

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-icu_locale_core and
without it. Such a gem uses ferro-litemap, ferro-tinystr, ferro-writeable,
and ferro-zerovec too, and the gems ferro-zerovec's design document lists,
and does for each what its design document lists. For icu_locale_core it:

- holds `ferro_icu_locale_core_dylib` at `ext/ferro_icu_locale_core_dylib`,
  the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the
  ferro-icu_locale_core it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_icu_locale_core_dylib` and refers to it in its code;
- asks icu_locale_core for no feature the library lacks;
- locks icu_locale_core and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-icu_locale_core at its exact version, and requires
  `ferro/icu_locale_core` before its extension.

## What it doesn't do

- It doesn't bind any item of icu_locale_core yet, so
  `Ferro::IcuLocaleCore::Native` is empty.
- Its library wraps none of icu_locale_core's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  icu_locale_core of their own (#527, #528, #529), and ferro-tao's does too
  (#564).
