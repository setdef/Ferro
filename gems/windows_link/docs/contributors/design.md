<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-windows_link

ferro-windows_link binds windows-link, the crate of the `link!` macro, so
that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #648). The programs of
ferro-arboard, ferro-notify_rust, ferro-rfd, and ferro-tao use it, on
Windows. This document holds what spans its files: why a crate that is one
macro is a shared library, which release it binds, which systems build it,
when a system loads it, and what another gem's build has to match to use it.
Citations are to windows-link 0.2.1, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## Two crates

`ext/ferro_windows_link_dylib` is a Rust `dylib` that depends on
windows-link from crates.io and re-exports it, and `ext/ferro_windows_link`
is the extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's
design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## Why a library with no code

windows-link's source is one `macro_rules!` macro, `link!`, defined once for
each kind of target (`src/lib.rs`). rustc expands it in each crate that calls
it, so the library holds the crate's metadata and no code. It is a shared
library all the same, because rustc refuses to build a crate that uses two
Rust shared libraries which both contain windows-link, and builds it when
windows-link is a shared library of its own (#470, "Facts").

A Windows DLL can export at most 65,535 names, and this one exports 1, the
symbol in which rustc keeps a dylib's metadata, in the build for x64
(`llvm-readobj --coff-exports`).

## The release

The gem binds windows-link 0.2.1, which isn't the latest release. windows,
windows-core, windows-sys, and windows-version, at the releases the Ferro
gems' programs contain, depend on windows-link 0.2, which Cargo treats as
incompatible with each later 0.x release
([#603](https://github.com/setdef/Ferro/issues/603)).

## ferro-rb_sys's lockfile

rb-sys's build script uses bindgen, which reaches windows-link through
libloading on Windows, and a Cargo workspace holds one release of
windows-link 0.2. Cargo hashes the release of each crate below rb-sys, its
build script's among them, into the names of rb-sys's symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). So the windows-link this gem binds, 0.2.1,
is also the one that ferro-rb_sys's `Cargo.lock`, and every gem's that uses
its library, locks below rb-sys, and moving this gem to another release of
0.2 moves all of them. `test/test_lockfile.rb` fails when the locks differ.

## Systems

The programs that use windows-link do so on Windows alone, so the gem builds
there alone. It has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/windows_link.rb` defines the module and loads
nothing.

## windows-link's features

windows-link has no Cargo features (`Cargo.toml`), so there is none to build
in, drop, or offer. `cargo tree -e features` for `x86_64-pc-windows-gnullvm`
and `aarch64-pc-windows-gnullvm` lists no feature of it in any Ferro
program, in any option set.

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
`make` copies the library of windows-link beside the extension, and
`make install` installs it there. The libraries of the other gems stay in
their gems.

## Where the library is found

The extension refers to the library and imports nothing from it, and a
Windows DLL imports a library only for the symbols it takes from it, as
ferro-zerofrom's design document describes
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"). So nothing loads the library, and
`lib/ferro/windows_link.rb` adds no folder to the DLL search. The gem
carries the library beside the extension all the same, as every gem that
holds a library does, so that a type magnus wraps there later, which the
extension would import, is found where the other gems' libraries are.

## A gem that uses ferro-windows_link

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-windows_link and without it. Such a gem uses ferro-rb_sys too, and
does for windows-link what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For windows-link it:

- holds `ferro_windows_link_dylib` at `ext/ferro_windows_link_dylib`, the
  path it has here, on every system, copied from the ferro-windows_link it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_windows_link_dylib` under
  `[target.'cfg(windows)'.dependencies]`, and refers to it in code under the
  same `cfg`;
- locks windows-link at the version this gem's `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-windows_link at its exact version, and requires
  `ferro/windows_link` before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-arboard, ferro-notify_rust, ferro-rfd, and
ferro-tao, whose programs use windows-link, ship none either; a gem that
does and comes to require this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- `Ferro::WindowsLink::Native` is empty, since a macro has no Ruby
  counterpart.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
