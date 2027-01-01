<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-once_cell

ferro-once_cell binds once_cell, the crate of cells that are written once
and of values computed on first use, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). global-hotkey,
dlopen2 and x11-dl below tao, and, in kdl's `v1` option sets, crates below
miette use it. This document holds what spans its files: what the shared
library is, which features it is built with, how the extension reaches
Ruby, how each system's loader finds the library, and what another gem's
build has to match to use it. Citations are to once_cell 1.21.4, magnus
0.10.0, rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_once_cell_dylib` is a Rust `dylib` that depends on once_cell from
crates.io and re-exports it, and `ext/ferro_once_cell` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

Most of once_cell is generic over what a cell holds, so rustc compiles it
into each crate that uses it, and the library holds little compiled code.
A `static` cell is the static of the crate that declares it, not of
once_cell, so this library shares no state between extensions.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either way
(#508). The extension doesn't bind any item of once_cell yet, and the crate
has no public function that is neither generic nor `#[inline]`, so the
extension fills a `sync::OnceCell`. Its generic code calls
`initialize_or_wait` (`src/imp_std.rs`), which is one function for every
type and so is compiled into the library.

## once_cell's features

The library is built with `std`, the crate's default, and the `alloc` and
`race` it turns on, the union of what the crates in Ferro's gems ask of
once_cell on Linux, macOS, and Windows, in every option set. Cargo hashes a
crate's features into the names of its symbols, so a gem that uses the
library builds once_cell with these, and no feature is one an installer can
choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
A crate in a new gem that asks for another of them, `parking_lot`,
`critical-section`, `portable-atomic`, or `unstable`, brings it into the
library, and every gem that uses the library moves with it.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and takes
magnus from ferro-magnus's shared library, as ferro-percent_encoding's
extension does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Reaching Ruby"). It is a gem that uses ferro-magnus, and builds as
ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library,
so ferro-magnus doesn't need this gem.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of once_cell beside the extension, and
`make install` installs it there.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_once_cell_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/once_cell.rb` has ferro-std's `DllFolders` load
  the library from the extension's folder before it requires the
  extension.

`lib/ferro/once_cell.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus` first, so each system's loader answers the requests
for their libraries with the copies those gems loaded.

## A gem that uses ferro-once_cell

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-once_cell and
without it. It asks once_cell for `std` without its default, and still gets the library's build. Such a gem uses ferro-rb_sys too, and does for once_cell
what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For once_cell it:

- holds `ferro_once_cell_dylib` at `ext/ferro_once_cell_dylib`, the path it
  has here, copied from the ferro-once_cell it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_once_cell_dylib` and refers to it in its code;
- asks once_cell for no feature the library lacks;
- locks once_cell at this gem's version;
- builds with this gem's release profile; and
- requires ferro-once_cell at a range of its releases, and requires
  `ferro/once_cell` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of once_cell yet, so `Ferro::OnceCell::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
