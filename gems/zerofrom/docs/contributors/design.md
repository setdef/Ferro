<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-zerofrom

ferro-zerofrom binds zerofrom, the crate of the `ZeroFrom` trait, which
ICU4X's crates use, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #508). This document
holds what spans its files: why a crate with no compiled code is a shared
library, when a system loads it, which features it is built with, and what
another gem's build has to match to use it. Citations are to zerofrom
0.1.8, rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_zerofrom_dylib` is a Rust `dylib` that depends on zerofrom from
crates.io and does nothing but re-export it, and `ext/ferro_zerofrom` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## Why a library with no code

zerofrom is a trait whose implementations are generic or `#[inline]`
(`src/zero_from.rs`), so rustc compiles none of it into the library: each
crate that calls it compiles its own copy of what it calls. The library
holds the crate's metadata. It is a shared library all the same, because
rustc refuses to build a crate that uses two Rust shared libraries which
both contain zerofrom, and builds it when zerofrom is a shared library of
its own (#470, "Facts"). Without it, a gem whose Rust used the libraries of
two ICU4X crates that each contain zerofrom could not be built.

## Where the library is found

The extension refers to the library and imports nothing from it, since the
library holds no code to import. So each system's linker decides by its own
rule whether the extension depends on the library:

- macOS records the library in every extension or library that was built
  against it, imports or none, by its install name,
  `@rpath/libferro_zerofrom_dylib.dylib`, which `build.rs` gives it, and
  dyld loads it with them. The extension carries an rpath of
  `@loader_path`. Loading ferro-zerofrom puts the library in the process
  for another gem's extension, which has no search path to it.
- On Linux, where rustc links with `--as-needed`, the linker leaves out a
  library that nothing is imported from, so neither this gem's extension nor
  another gem's asks for it.
- Windows: a DLL imports another only for a symbol it refers to, so none
  asks for it either.

So on Linux and Windows the gem carries a library that nothing loads, and
there is nothing for a loader to find: `build.rs` gives the library no
soname and the extension no run-time search path of `$ORIGIN`, and the
gem's Ruby doesn't call `DllFolders`
([`gems/std/docs/contributors/design.md`](../../../std/docs/contributors/design.md),
"A gem that uses ferro-std"). The library has a soname all the same, its
file name, since rustc 1.100.1 gives one to every dylib it links on Linux.
The gem carries the library on all three
systems, so that one `extconf.rb` builds it on each. The tests of loading
expect what each system does, and none is skipped. An item that compiles
code into the library, such as a type magnus wraps there, would make the
extension import it, and then Linux and Windows need what
ferro-percent_encoding does for them
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Where the library is found").

Other ways lost:

- **A function in the library for the extension to refer to,** so that all
  three systems load it. The crate has no such function, and a gem adds
  nothing its crate lacks. Another gem's extension would still record
  nothing on Linux and Windows unless it referred to the function too.
- **Linker flags that record the library.** `--no-as-needed` does it on
  Linux, and Windows' linker has no equivalent.
- **No library beside the extension,** only the crate for other gems to
  build against. On macOS their extensions record the library, and Ruby
  would fail to load them.

## Reaching Ruby

The extension reaches Ruby through magnus, as ferro-percent_encoding's
does, from ferro-magnus's shared library, on the libraries of rb-sys and
bytes that ferro-rb_sys and ferro-bytes carry, and builds as
ferro-magnus's design document lists for a gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of zerofrom, so
ferro-magnus doesn't need this gem. Every crate builds with
`-C prefer-dynamic`, and `extconf.rb` takes the rustc check, target, and
`rustc_args` from the ferro-std that `needs.yml` lists
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"). `make` copies the library of zerofrom
beside the extension, and `make install` installs it there.

## zerofrom's features

The crate has `alloc`, its default, which implements the trait for `Cow`
and `String`, and `derive`, which re-exports the derive macro of
zerofrom-derive. The library is built with both. A Cargo feature changes
the hash that names a crate's build, and a gem that uses another's copy of
a crate builds it at the owning gem's features (#470, "Facts"), so the
library has every feature its users ask for. ferro-idna, ferro-url, and
ferro-urlpattern build zerofrom with `derive` alone today, as ICU4X's
crates ask. `derive` reaches only Rust, which
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
would drop; it is built in because those crates don't compile without it.
`alloc` is built in because it is the crate's default. No feature is one an
installer can choose.

## A gem that uses ferro-zerofrom

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-zerofrom and
without it. Such a gem:

- holds `ferro_zerofrom_dylib` at `ext/ferro_zerofrom_dylib`, the path it
  has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-zerofrom it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_zerofrom_dylib` and refers to it in its code, since
  rustc links a crate only where code refers to it;
- asks zerofrom for no feature the library lacks;
- locks zerofrom and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-zerofrom at its exact version, and requires
  `ferro/zerofrom` before its extension.

## What it doesn't do

- It doesn't bind any item of zerofrom yet, so `Ferro::Zerofrom::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
