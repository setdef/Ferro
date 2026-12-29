<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-pin_project_lite

ferro-pin_project_lite binds pin-project-lite, the crate of the
`pin_project!` macro, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #606). Crates in the
programs of ferro-notify_rust, ferro-tao, and, with `gtk4`, ferro-rfd use it, among them futures-util, futures-lite,
event-listener, and ordered-stream. This document holds what spans its
files: why a crate that is one macro is a shared library, which systems
load it, and what another gem's build has to match to use it. Citations are
to pin-project-lite 0.2.19, rustc 1.100.1, and Cargo 1.100.1, the versions
the gem builds with.

## Two crates

`ext/ferro_pin_project_lite_dylib` is a Rust `dylib` that depends on pin-project-lite from
crates.io and re-exports it, and `ext/ferro_pin_project_lite` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## Why a library with no code

pin-project-lite's source is one `macro_rules!` macro, `pin_project!`, and
the helpers it expands to (`src/lib.rs`), which rustc expands in each crate
that calls it, so the library holds the crate's metadata and no code. It is
a shared library all the same, because rustc refuses to build a crate that
uses two Rust shared libraries which both contain pin-project-lite, and
builds it when pin-project-lite is a shared library of its own (#470,
"Facts").

## Systems

The Linux programs of ferro-notify_rust, ferro-tao, and, with `gtk4`,
ferro-rfd contain it, and on macOS ferro-notify_rust's does with
`preview-macos-un`. No Windows program does, so the gem builds on Linux and
macOS alone.

The gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/pin_project_lite.rb` defines the module and loads
nothing.

## pin-project-lite's features

pin-project-lite has no Cargo features (`Cargo.toml`), so there is none to
build in, drop, or offer.

## Reaching Ruby

The extension reaches Ruby through magnus, from ferro-magnus's shared
library, on the libraries of rb-sys and bytes that ferro-rb_sys and
ferro-bytes carry, and builds as ferro-magnus's design document lists for a
gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of pin-project-lite beside the extension, and
`make install` installs it there. The libraries of the other gems stay in
their gems.

## Where the library is found

The extension refers to the library and imports nothing from it, so each
system's linker decides by its own rule whether the extension depends on
it, as ferro-zerofrom's design document describes
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"): macOS records the library, by the install
name `build.rs` gives it, and the extension carries an rpath of
`@loader_path`, while on Linux nothing loads it.

## A gem that uses ferro-pin_project_lite

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-pin_project_lite and without it. Such a gem uses ferro-rb_sys too, and does for
pin-project-lite what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys").
For pin-project-lite it:

- holds `ferro_pin_project_lite_dylib` at `ext/ferro_pin_project_lite_dylib`, the path it has
  here, on every system, copied from the ferro-pin_project_lite it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_pin_project_lite_dylib` under
  `[target.'cfg(any(target_os = "linux", target_os = "macos"))'.dependencies]`, and refers to it in code
  under the same `cfg`;
- asks pin-project-lite for no feature the library lacks;
- locks pin-project-lite at the version this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-pin_project_lite at its exact version, and requires `ferro/pin_project_lite`
  before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-notify_rust, ferro-rfd, and ferro-tao,
whose programs use pin-project-lite, ship none either; a gem that does and
comes to require this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- `Ferro::PinProjectLite::Native` is empty, since a macro has no Ruby counterpart.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
