<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-cfg_if

ferro-cfg_if binds cfg-if, the crate of the `cfg_if!` macro, so that Ferro
holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). Crates in the
programs of ferro-arboard, ferro-kdl, ferro-notify_rust, ferro-rfd,
ferro-tao, and ferro-usage_lib use it, among them crc32fast, libloading,
miette, and parking_lot_core. This document holds what spans its files: why
a crate that is one macro is a shared library, when a system loads it,
which features it is built with, and what another gem's build has to match
to use it. Citations are to cfg-if 1.0.5, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_cfg_if_dylib` is a Rust `dylib` that depends on cfg-if from
crates.io and does nothing but re-export it, and `ext/ferro_cfg_if` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## Why a library with no code

cfg-if's source is one `macro_rules!` macro (`src/lib.rs`), which rustc
expands in each crate that calls it, so the library holds the crate's
metadata and no code. It is a shared library all the same, because rustc
refuses to build a crate that uses two Rust shared libraries which both
contain cfg-if, and builds it when cfg-if is a shared library of its own
(#470, "Facts").

## Where the library is found

The extension refers to the library and imports nothing from it, so each
system's linker decides by its own rule whether the extension depends on
it, as ferro-zerofrom's design document describes
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"): macOS records the library, by the install
name `build.rs` gives it, and the extension carries an rpath of
`@loader_path`, while on Linux and Windows nothing loads it. The other ways
it weighed lose here too.

## Reaching Ruby

The extension reaches Ruby through magnus, as ferro-percent_encoding's
does, from ferro-magnus's shared library, on the libraries of rb-sys and
bytes that ferro-rb_sys and ferro-bytes carry, and builds as
ferro-magnus's design document lists for a gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

## ferro-rb_sys's lockfile

rb-sys's build script uses bindgen, which reaches cfg-if through clang-sys
and libloading, and a Cargo workspace holds one release of cfg-if 1. Cargo
hashes the release of each crate below rb-sys, its build script's among
them, into the names of rb-sys's symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). So the cfg-if this gem binds, 1.0.5, is
also the one that ferro-rb_sys's `Cargo.lock`, and every gem's that uses
its library, locks below rb-sys, and moving this gem to another release
moves all of them. `test/test_lockfile.rb` fails when the locks differ.

## cfg-if's features

cfg-if has `rustc-dep-of-std` and the `core` it turns on, both for building
Rust's standard library, so the library is built with neither, and there is
none an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).

## A gem that uses ferro-cfg_if

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-cfg_if and without
it. Such a gem:

- holds `ferro_cfg_if_dylib` at `ext/ferro_cfg_if_dylib`, the path it has
  here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-cfg_if it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_cfg_if_dylib` and refers to it in its code, since rustc
  links a crate only where code refers to it;
- locks cfg-if at this gem's version;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-cfg_if at a range of its releases, and requires `ferro/cfg_if`
  before its extension.

## What it doesn't do

- `Ferro::CfgIf::Native` is empty, since a macro has no Ruby counterpart.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
