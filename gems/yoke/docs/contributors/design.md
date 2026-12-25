<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-yoke

ferro-yoke binds yoke, the crate of `Yoke`, which keeps data that borrows
from a cart, such as a buffer, together with the cart, and which ICU4X's
crates use ([ADR 008](../../../../docs/contributors/adr/008.md), #515).
This document holds what spans its files: what the shared library holds,
where it takes yoke's traits from, why every system loads it, which
features it is built with, and what another gem's build has to match to use
it. Citations are to yoke 0.8.4, magnus 0.9.4, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_yoke_dylib` is a Rust `dylib` that depends on yoke from
crates.io and re-exports it, and `ext/ferro_yoke` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## The one item the library holds

yoke's functions are generic or inline, so the crate that calls one
compiles it. What the library holds of the crate is one static, inside
`sentinel_for` (`src/cartable_ptr.rs`): a `CartableOptionPointer` that
holds `None` holds the static's address, and `is_none` compares with it.
A crate built against the library that uses a `CartableOptionPointer`
imports the static from it (seen in the symbols of the library and of an
extension, on macOS arm64). Two copies of yoke would each hold a static,
and a `None` that one copy made would read as `Some` in the other. So the
library holds more than the metadata that lets rustc build a crate which
uses two libraries that each use yoke (#470, "Facts"), where
ferro-zerofrom's holds that alone.

## yoke's traits

yoke takes `StableDeref` from stable_deref_trait and `ZeroFrom` from
zerofrom, which their gems hold as shared libraries. rustc refuses to build
a crate that uses two shared libraries which both contain a third, so
`ferro_yoke_dylib` takes each trait's crate from its gem's library, by
depending on that library's crate and referring to it
([`gems/stable_deref_trait/docs/contributors/design.md`](../../../stable_deref_trait/docs/contributors/design.md),
"A gem that uses ferro-stable_deref_trait";
[`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"A gem that uses ferro-zerofrom"). Without either reference, a crate that
uses `ferro_yoke_dylib` and that trait's library fails to build, with
"cannot satisfy dependencies so `zerofrom` only shows up once", or the same
for stable_deref_trait. `test/test_sharing.rb` builds such a crate.

`extconf.rb` copies the two library crates into `ext/`, beside those of
ferro-rb_sys, ferro-bytes, and ferro-magnus, and the gem carries neither
library. macOS records both in `ferro_yoke_dylib`, though it imports
nothing from them, so `lib/ferro/yoke.rb` requires `ferro/stable_deref_trait`
and `ferro/zerofrom` before the extension, on every system.

## Where the library is found

The extension reads yoke's static, through a `CartableOptionPointer`'s
`is_none` that it compiles, so that every system's linker records the
library, as
[`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates", explains. Loading ferro-yoke therefore puts the library in
the process for another gem's library, which may import the static and has
no search path to it.

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_yoke_dylib.dylib`, and the extension carries an rpath of
  `@loader_path`.
- Windows: `lib/ferro/yoke.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

Other ways lost:

- **No reference from the extension,** as ferro-zerofrom's has none. On
  Linux and Windows nothing would then load the library, and another gem's
  extension that uses `CartableOptionPointer` would fail to load.
- **A function in the library for the extension to refer to.** The crate
  has no function that is compiled there, and a gem adds nothing its crate
  lacks.

## yoke's features

The library builds yoke with its default features, `alloc` and `zerofrom`,
and with `derive`, which ICU4X's crates ask for. They ask for yoke without
`alloc`, and a workspace that depends on `ferro_yoke_dylib` builds yoke with
it all the same, since Cargo unifies the features of a crate. `derive`
re-exports a derive macro, which reaches only Rust and which
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
would drop; it is built in because those crates don't compile without it.
`serde` doesn't gate any item of the crate, so it is dropped. No feature is one an
installer can choose.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, and builds as ferro-magnus's design document lists for a gem that
uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of yoke, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of yoke beside
the extension, and `make install` installs it there.

## A gem that uses ferro-yoke

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-yoke and without
it. Such a gem uses ferro-stable_deref_trait and ferro-zerofrom too, and
does for each what its design document lists. For yoke it:

- holds `ferro_yoke_dylib` at `ext/ferro_yoke_dylib`, the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-yoke it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_yoke_dylib` and refers to it in its code;
- asks yoke for no feature the library lacks;
- locks yoke and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-yoke at its exact version, and requires `ferro/yoke`
  before its extension.

## What it doesn't do

- It doesn't bind any item of yoke yet, so `Ferro::Yoke::Native` is empty.
- Its library wraps none of yoke's types yet, so no value of them crosses
  between gems.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of yoke of
  their own (#527, #528, #529).
