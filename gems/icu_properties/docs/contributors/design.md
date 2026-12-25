<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-icu_properties

ferro-icu_properties binds icu_properties, the crate of Unicode character
properties in ICU4X
([ADR 008](../../../../docs/contributors/adr/008.md), #524). This document
holds what spans its files: what the shared library holds, where it takes
the crates it uses from, where the property data comes from, why every
system loads it, which features it is built with, and what another gem's
build has to match to use it. Citations are to icu_properties 2.4.0,
icu_properties_data 2.4.0, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1,
the versions the gem builds with.

## Two crates

`ext/ferro_icu_properties_dylib` is a Rust `dylib` that depends on
icu_properties from crates.io and re-exports it, and
`ext/ferro_icu_properties` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## The crates below it

icu_properties uses icu_collections, icu_locale_core, icu_properties_data,
icu_provider, zerotrie, and zerovec, whose gems hold them as shared
libraries. rustc refuses to build a crate that uses two shared libraries
which both contain a third (#470, "Facts"), so `ferro_icu_properties_dylib`
takes each of the six from its gem's library, by depending on that library's
crate and referring to it
([`gems/icu_collections/docs/contributors/design.md`](../../../icu_collections/docs/contributors/design.md),
"A gem that uses ferro-icu_collections";
[`gems/icu_locale_core/docs/contributors/design.md`](../../../icu_locale_core/docs/contributors/design.md),
"A gem that uses ferro-icu_locale_core";
[`gems/icu_properties_data/docs/contributors/design.md`](../../../icu_properties_data/docs/contributors/design.md),
"A gem that uses ferro-icu_properties_data";
[`gems/icu_provider/docs/contributors/design.md`](../../../icu_provider/docs/contributors/design.md),
"A gem that uses ferro-icu_provider";
[`gems/zerotrie/docs/contributors/design.md`](../../../zerotrie/docs/contributors/design.md),
"A gem that uses ferro-zerotrie";
[`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec"). The crates below those come from their
gems' libraries through the six, so `ferro_icu_properties_dylib` doesn't
name them.

`extconf.rb` copies the library crates of the six, and of the gems below
them, into `ext/`, beside those of ferro-rb_sys, ferro-bytes, and
ferro-magnus, and the gem carries none of their libraries.
`lib/ferro/icu_properties.rb` requires their gems before the extension, on
every system.

## The property data

icu_properties_data's items are macros, so the data is compiled into the
crates that call icu_properties's code, and first of all into
icu_properties, whose `Baked` provider calls the macros with its
`compiled_data` feature (`src/provider.rs`)
([`gems/icu_properties_data/docs/contributors/design.md`](../../../icu_properties_data/docs/contributors/design.md),
"A library with no code").

The library doesn't have all of the data that another gem's extension can
read from icu_properties. It has the byte strings of 139 of the crate's 141
data files, and not those of the two files of the names of the canonical
combining classes. And a generic item, such as
`CodePointSetData::new::<Alphabetic>`, is compiled in the crate that calls
it, with the data it reads, so an extension that calls one holds a copy of
that property's data beside the library's (both seen in the built files, on
Linux x86_64).

icu_properties_data's build script reads `ICU4X_DATA_DIR`, and with it set
the crate takes its macros from that folder. The gem neither sets nor clears
the variable, as ferro-icu_properties_data doesn't
([`gems/icu_properties_data/docs/contributors/design.md`](../../../icu_properties_data/docs/contributors/design.md),
"The data folder"). A gem that uses this library compiles icu_properties
again from its copy of the library crate, in the environment of its own
install, and the data its generic calls read comes from that compile. So two
installs with different values can put different data in one process
(#568).

## Where the library is found

Much of icu_properties is generic or `#[inline]`, and the crate that calls
such a function compiles it. The library holds code for the rest, such as
`CodePointSetData::new_for_ecma262` (`src/runtime.rs`), which looks a
property up by its ECMAScript name and which another gem's Rust imports to
call it. So every system has to load the library, and the extension refers
to that function, since the linkers of Linux and Windows record a library
only for a symbol the extension refers to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates"). Loading ferro-icu_properties puts the library in the process
for another gem's extension, which has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_icu_properties_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/icu_properties.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

A function added to the library for the extension to refer to would do the
same, and lost because the crate has compiled code to refer to, and a gem
adds nothing its crate lacks.

## icu_properties's features

The library is built with the default feature, which turns on
`compiled_data`. ferro-idna, ferro-url, and ferro-urlpattern all build
icu_properties with `compiled_data`, the first two without the default,
through idna_adapter, and ferro-urlpattern with it, through urlpattern
(#470, "Facts"). Cargo hashes a crate's features into the names of its
symbols, so the library is built with the default too, and a workspace that
depends on `ferro_icu_properties_dylib` builds icu_properties with both
features even where its other crates ask for `compiled_data` alone.

Whoever binds icu_properties's items sorts `alloc`, `serde`, `datagen`,
`harfbuzz_traits`, `log`, `unicode_bidi`, and `unstable` into those the
library builds in and those it drops. No feature is one an installer can
choose.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of icu_properties, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of
icu_properties beside the extension, and `make install` installs it there.

## A gem that uses ferro-icu_properties

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-icu_properties and
without it. It asks icu_properties for `compiled_data` alone, as idna does.
Such a gem uses ferro-icu_collections, ferro-icu_locale_core,
ferro-icu_properties_data, ferro-icu_provider, ferro-zerotrie, and
ferro-zerovec too, and the gems their design documents list, and does for
each what its design document lists. For icu_properties it:

- holds `ferro_icu_properties_dylib` at `ext/ferro_icu_properties_dylib`,
  the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-icu_properties
  it requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_icu_properties_dylib` and refers to it in its code;
- asks icu_properties for no feature the library lacks;
- locks icu_properties and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-icu_properties at its exact version, and requires
  `ferro/icu_properties` before its extension.

## What it doesn't do

- It doesn't bind any item of icu_properties yet, so
  `Ferro::IcuProperties::Native` is empty.
- Its library wraps none of icu_properties's types yet, so no value of them
  crosses between gems.
- It doesn't keep `ICU4X_DATA_DIR` from the build (#568).
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  icu_properties of their own (#527, #528, #529).
