<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-icu_properties_data

ferro-icu_properties_data binds icu_properties_data, the crate of the data
of Unicode character properties that ICU4X's `icu_properties` compiles in
([ADR 008](../../../../docs/contributors/adr/008.md), #497). This document
holds what spans its files: why a crate of macros has a shared library,
where its data ends up, which systems load the library, how the extension
reaches Ruby, and what another gem's build has to match to use it.
Citations are to icu_properties_data 2.4.0, icu_properties 2.4.0, magnus
0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_icu_properties_data_dylib` is a Rust `dylib` that depends on
icu_properties_data from crates.io and re-exports it, and
`ext/ferro_icu_properties_data` is the extension Ruby loads, a `cdylib`,
for the reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## A library with no code

The crate's items are macros (`data/`). Each writes a data provider
trait's implementation, with the static data it answers from, into the
crate that calls it. So rustc compiles none of the crate into the library,
which holds Rust's metadata alone, and the data is in the code of the crate
that calls the macros: `icu_properties` calls them for its `Baked`
provider (`src/provider.rs`, at 2.4.0). So a gem that uses that data takes
it from ferro-icu_properties's library of `icu_properties`, or compiles it
into its own code where it calls a generic item, and gets none of it from
this library
([`gems/icu_properties/docs/contributors/design.md`](../../../icu_properties/docs/contributors/design.md),
"The property data").

The library is there for rustc all the same: it refuses to build a crate
that uses two shared libraries which both contain icu_properties_data
(#470, "Facts"), so a Ferro library whose crate uses icu_properties_data
takes it from this one.

## Where the library is found

The extension refers to the library with
`use ferro_icu_properties_data_dylib as _`, since rustc links a crate only
where code refers to it, and imports nothing from it, since the library
holds no code to import. So each system's linker decides by its own rule
whether the extension depends on the library:

- macOS records the library in every extension or library that was built
  against it, imports or none, by its install name,
  `@rpath/libferro_icu_properties_data_dylib.dylib`, which `build.rs` gives
  it. The extension carries an rpath of `@loader_path`, and Ruby can't load
  it without the library beside it. Loading ferro-icu_properties_data puts
  the library in the process for another gem's extension, which has no
  search path to it.
- On Linux, where rustc links with `--as-needed`, the linker leaves out a
  library that nothing is imported from, and a Windows DLL imports another
  only for a symbol it refers to. So no process loads the library there.
  Neither `build.rs` gives a soname or an `$ORIGIN` path, and the gem's
  Ruby adds no folder to Windows' DLL search.

The gem carries the library on all three, so that one `extconf.rb` builds
it on each. The tests of loading expect what each system does,
`RECORDS_UNUSED_LIBRARY`, and none is skipped. An item that compiles code
into the library, such as a type magnus wraps there, would make the
extension import it, and then Linux and Windows need what
ferro-percent_encoding does for them
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Where the library is found").

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and
takes magnus from ferro-magnus's shared library, which runs on the
libraries of rb-sys and bytes that ferro-rb_sys and ferro-bytes carry. It
is a gem that uses ferro-magnus, and builds as ferro-magnus's design
document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of
icu_properties_data, so ferro-magnus doesn't need this gem.

The libraries are linked as ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of icu_properties_data beside the extension, and
`make install` installs it there.

## The data folder

The crate's build script sets `cfg(icu4x_custom_data)` where the
environment has `ICU4X_DATA_DIR`, and the crate then takes its macros from
`mod.rs` in that folder instead of `data/` (`build.rs`, `src/lib.rs`). The
gem neither sets nor clears the variable. A gem that uses this library
compiles the crate itself, from its copy of the library crate, in its
install's environment.

## A gem that uses ferro-icu_properties_data

Another gem's extension or library uses this library when its build matches
the library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with
ferro-icu_properties_data and without it. Such a gem:

- holds `ferro_icu_properties_data_dylib` at
  `ext/ferro_icu_properties_data_dylib`, the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the
  ferro-icu_properties_data it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_icu_properties_data_dylib` and refers to it in its
  code;
- locks icu_properties_data at the version this gem's `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-icu_properties_data at its exact version, and requires
  `ferro/icu_properties_data` before its extension.

## What it doesn't do

- It doesn't bind any item of icu_properties_data yet, so
  `Ferro::IcuPropertiesData::Native` is empty.
- It doesn't offer a Cargo feature, since icu_properties_data has none.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  icu_properties_data of their own (#527, #528, #529).
