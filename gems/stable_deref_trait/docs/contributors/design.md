<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-stable_deref_trait

ferro-stable_deref_trait binds stable_deref_trait, the crate of the marker
traits `StableDeref` and `CloneStableDeref`, which url and urlpattern use
through idna's ICU crates, so that Ferro holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #505). This document
holds what spans its files: why a crate with no code has a shared library,
what each system loads, how the extension reaches Ruby, and what another
gem's build has to match to use the crate. Citations are to
stable_deref_trait 1.2.1, rustc 1.100.1, and Cargo 1.100.1, the versions
the gem builds with.

## A library with no code

`ext/ferro_stable_deref_trait_dylib` is a Rust `dylib` that depends on
stable_deref_trait from crates.io and does nothing but re-export it, and
`ext/ferro_stable_deref_trait` is the extension Ruby loads, a `cdylib`.

The crate declares two marker traits and implements them for types of
`std` and `alloc` (`src/lib.rs`), so it compiles to no machine code, and
the library holds Rust's metadata alone. The library is there for rustc:
it refuses to build a crate that uses two shared libraries which both
contain a third (#470, "Facts"), and the libraries of the crates that use
these traits would each contain them. A crate that depends on
`ferro_stable_deref_trait_dylib` gets stable_deref_trait from it, so two
such libraries share it, and a crate can use both. `test/test_sharing.rb`
builds that shape.

## What each system loads

The extension refers to nothing in the library, which has nothing to refer
to. So each system's linker decides by its own rule whether the extension
depends on the library:

- macOS: the linker records the library, by its install name,
  `@rpath/libferro_stable_deref_trait_dylib.dylib`, which `build.rs` gives
  it. The extension carries an rpath of `@loader_path`, and Ruby can't
  load it without the library beside it. A gem built against the library
  records it too, and dyld answers it with the copy ferro-stable_deref_trait
  loaded.
- Linux and Windows: the linker records nothing, so no process loads the
  library. The extension and every gem built against it load without it.

The gem carries the library on all three, so that one `extconf.rb` builds
it on each. Its Ruby doesn't add a folder to Windows' DLL search, since no
DLL imports this library. The tests take what the linker of each system does from
`StableDerefTraitSuite::RECORDS_LIBRARY`, so that each test runs on all
three systems.

Another way lost: a function of the library's own for the extension to
refer to, so that every system's linker records the library. The crate has
no such function, a gem adds nothing its crate lacks, and the function
would be there only to steer a linker.

A gem whose crate compiles to code refers to a symbol of it, so that every
system's linker records its library
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Two crates").

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and takes
magnus from ferro-magnus's shared library, which runs on the libraries of
rb-sys and bytes that ferro-rb_sys and ferro-bytes carry. It is a gem that
uses ferro-magnus, and builds as ferro-magnus's design document lists for
one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of stable_deref_trait,
so ferro-magnus doesn't need this gem, and this gem can need ferro-magnus.

The libraries are linked as ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.

## stable_deref_trait's features

The crate has `std`, its default, which turns on `alloc`. Each only adds
impls of the traits for types of Rust's standard library, so both reach
only Rust, and the library is built with the default: a gem whose crate
asks for neither, as yoke does, gets the impls all the same. No feature is
offered at install, since a choice would change what other gems' Rust
compiles against.

## A gem that uses ferro-stable_deref_trait

Another gem's build uses this library when each of its shared libraries and
its extension takes stable_deref_trait from it. Such a gem:

- holds `ferro_stable_deref_trait_dylib` at
  `ext/ferro_stable_deref_trait_dylib`, the path it has here, copied from
  the ferro-stable_deref_trait it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_stable_deref_trait_dylib` in each crate that uses
  stable_deref_trait, and refers to it in that crate's code, since rustc
  reads a dependency only where the code refers to it;
- locks stable_deref_trait at the version this gem's `Cargo.lock` locks;
- gives every crate `-C prefer-dynamic`; and
- requires ferro-stable_deref_trait at its exact version, and requires
  `ferro/stable_deref_trait` before its extension, which on macOS records
  the library.

Neither the library nor the crate has a symbol whose name Cargo's hash of
that path would change. The path is the one every library crate takes, so
that a symbol added to the library later doesn't move any dependent's copy
([`repository.md`](../../../../docs/contributors/design/repository.md),
"A gem that depends on another gem").
`test/fixtures/dependent` stands for such a gem.

## What it doesn't do

- It doesn't bind any item of stable_deref_trait yet, so
  `Ferro::StableDerefTrait::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build takes the crate from the library.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  stable_deref_trait of their own (#527, #528, #529).
