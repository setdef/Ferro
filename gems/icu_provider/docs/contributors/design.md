<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-icu_provider

ferro-icu_provider binds icu_provider, the crate of the traits and types
through which ICU4X's libraries load their data
([ADR 008](../../../../docs/contributors/adr/008.md), #523). This document
holds what spans its files: what the shared library holds, where it takes
the crates it uses from, why every system loads it, which features it is
built with, and what another gem's build has to match to use it. Citations
are to icu_provider 2.4.0, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1,
the versions the gem builds with.

## Two crates

`ext/ferro_icu_provider_dylib` is a Rust `dylib` that depends on
icu_provider from crates.io and re-exports it, and
`ext/ferro_icu_provider` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## The crates below it

icu_provider takes locales from icu_locale_core, `StableDeref` from
stable_deref_trait, `Writeable` from writeable, `Yoke` from yoke,
`ZeroFrom` from zerofrom, its baked data's tries from zerotrie, and
`ZeroVec` and its kin from zerovec. Each is a shared library of its own
gem. rustc refuses to build a crate that uses two shared libraries which
both contain a third (#470, "Facts"), so `ferro_icu_provider_dylib` takes
the seven crates from those libraries, by depending on their library crates
and referring to them
([`gems/icu_locale_core/docs/contributors/design.md`](../../../icu_locale_core/docs/contributors/design.md),
"A gem that uses ferro-icu_locale_core";
[`gems/stable_deref_trait/docs/contributors/design.md`](../../../stable_deref_trait/docs/contributors/design.md),
"A gem that uses ferro-stable_deref_trait";
[`gems/writeable/docs/contributors/design.md`](../../../writeable/docs/contributors/design.md),
"A gem that uses ferro-writeable";
[`gems/yoke/docs/contributors/design.md`](../../../yoke/docs/contributors/design.md),
"A gem that uses ferro-yoke";
[`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"A gem that uses ferro-zerofrom";
[`gems/zerotrie/docs/contributors/design.md`](../../../zerotrie/docs/contributors/design.md),
"A gem that uses ferro-zerotrie";
[`gems/zerovec/docs/contributors/design.md`](../../../zerovec/docs/contributors/design.md),
"A gem that uses ferro-zerovec"). icu_provider reaches litemap and tinystr
only through icu_locale_core and zerotrie, whose libraries take them from
their gems' libraries, so `ferro_icu_provider_dylib` doesn't depend on the two.

`extconf.rb` copies the library crates of those nine gems into `ext/`,
beside those of ferro-rb_sys, ferro-bytes, and ferro-magnus, and the gem
carries none of their libraries. macOS records them in
`ferro_icu_provider_dylib`, those with no code among them, so
`lib/ferro/icu_provider.rb` requires their gems before the extension, on
every system.

## Where the library is found

Much of icu_provider is generic or `#[inline]`, and the crate that calls
such a function compiles it. The library holds code for the rest, such as
the `Display` of `DataError` (`src/error.rs`), which another gem's Rust
imports when it shows the error's message. So every system has to load the
library, and the extension refers to that `Display`, since the linkers of
Linux and Windows record a library only for a symbol the extension refers
to
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates"). Loading ferro-icu_provider puts the library in the process
for another gem's extension, which has no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_icu_provider_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/icu_provider.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

A function added to the library for the extension to refer to lost: the
crate has compiled code to refer to, and a gem adds nothing its crate
lacks.

## icu_provider's features

The crate has no default feature. The library is built with three:

- `alloc` and `std` add items Ruby code is to reach, such as
  `IterableDataProvider` and, from `std`, `DataErrorKind::Io`
  ([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
- `baked` adds the module that data compiled into a program is read
  through. `icu_normalizer` and `icu_properties` 2.4.0 ask for it with their
  `compiled_data` feature.

`logging` turns on the `log` crate, a Rust logger, which `cargo-features.md`
drops, and `zerotrie` doesn't gate any item of the crate, so both are dropped.

Whoever binds icu_provider's items sorts `sync`, `serde`,
`deserialize_json`, `deserialize_bincode_1`, `deserialize_postcard_1`, and
`export` into those the library builds in and those it drops. `sync` keeps a
`DataPayload`'s cart in an `Arc` in place of an `Rc`, which changes what
another thread or Ractor may do with a payload. The other five bring crates
into the library that no Ferro gem shares, serde among them, which
ferro-urlpattern's extension contains and which a process holds once (#470).
`export` also turns on zerovec's `databake`, which ferro-zerovec's library
isn't built with.

No feature is one an installer can choose, since Cargo hashes a crate's
features into the names of its symbols. A workspace that depends on
`ferro_icu_provider_dylib` builds icu_provider with the three even where its
other crates ask for fewer.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of icu_provider, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of icu_provider
beside the extension, and `make install` installs it there.

## A gem that uses ferro-icu_provider

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-icu_provider and
without it. Such a gem uses ferro-icu_locale_core and ferro-zerotrie too,
and the gems their design documents list, and does for each what its design
document lists. For icu_provider it:

- holds `ferro_icu_provider_dylib` at `ext/ferro_icu_provider_dylib`, the
  path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-icu_provider
  it requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_icu_provider_dylib` and refers to it in its code;
- asks icu_provider for no feature the library lacks;
- locks icu_provider and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-icu_provider at its exact version, and requires
  `ferro/icu_provider` before its extension.

## What it doesn't do

- It doesn't bind any item of icu_provider yet, so
  `Ferro::IcuProvider::Native` is empty.
- Its library wraps none of icu_provider's types yet, so no value of them
  crosses between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  icu_provider of their own (#527, #528, #529), and ferro-tao's does too
  (#564).
