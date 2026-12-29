<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-parking_lot

ferro-parking_lot binds parking_lot, the crate of `Mutex`, `RwLock`,
`Condvar`, `Once`, and `ReentrantMutex`, so that a process holds one copy of
it ([ADR 008](../../../../docs/contributors/adr/008.md), #648). The programs
of ferro-arboard and ferro-tao use it. parking_lot keeps one table of parked
threads for a process (`parking_lot_core`'s `HASHTABLE`), which a second copy
would split. This document holds what spans its files: which release it
binds, what the shared library holds, which systems and features it is built
for, how each system's loader finds it, and what another gem's build has to
match to use it. Citations are to parking_lot 0.12.5, parking_lot_core 0.9.12,
rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## The release it binds

parking_lot 0.12.5 is not the crate's latest release, 0.13.0 is, and the gem
stays below 1.0.0 until it binds the latest. arboard and tao require
parking_lot 0.12, which Cargo treats as incompatible with 0.13, so the gem
binds the newest release they can build with, as
[#603](https://github.com/setdef/Ferro/issues/603) decides.

## Two crates

`ext/ferro_parking_lot_dylib` is a Rust `dylib` that depends on parking_lot
from crates.io and re-exports it, and `ext/ferro_parking_lot` is the extension
Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives
for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library holds

`ferro_parking_lot_dylib` links parking_lot, parking_lot_core, lock_api, and
scopeguard. No program in Ferro's gems uses the last three but through
parking_lot, so they stay inside the library. cfg-if, smallvec, libc on
Linux, and windows-link on Windows are other gems' crates, so the library
depends on those gems' library crates, which `extconf.rb` copies into `ext/`
from the releases `needs.yml` lists. The library of each is built with every
feature parking_lot_core asks for.

Most of parking_lot is generic or marked `#[inline]`, through lock_api. The
linker records a library for the extension only where the extension refers to
one of its symbols (#508), and the extension doesn't bind any item yet, so it
refers to the `Debug` of `Once` (`src/once.rs:320`).

## Systems

The programs of ferro-arboard and ferro-tao that contain parking_lot are
those of Linux, and of ferro-tao also those of Windows. No macOS program
does, so the gem builds on Linux and Windows alone. It has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/parking_lot.rb` defines the module and loads
nothing.

## parking_lot's features

The library is built with none. `cargo tree -e normal,no-proc-macro` for
`x86_64-unknown-linux-gnu`, `aarch64-unknown-linux-gnu`,
`x86_64-pc-windows-gnullvm`, and `aarch64-pc-windows-gnullvm` lists only
`default`, which is empty, for parking_lot in each program that contains it.
Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds parking_lot with none, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds parking_lot's items sorts its features into those the gem
builds in and those it drops.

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
`make` copies the library of parking_lot beside the extension, and
`make install` installs it there. The libraries of the other gems stay in
their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- Windows: nothing in a DLL says where its imports are, so
  `lib/ferro/parking_lot.rb` adds the extension's folder to the DLL search
  before it requires the extension, with ferro-std's `DllFolders`. Once the
  library is loaded, Windows answers another extension's request for it with
  that copy, by module name.

`lib/ferro/parking_lot.rb` requires the gems whose libraries it runs on
first, so each system's loader answers the requests for their libraries with
the copies those gems loaded.

A Windows DLL can export at most 65,535 names, and this one exports
40, in the build for x64 (`llvm-readobj --coff-exports`).

## A gem that uses ferro-parking_lot

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-parking_lot and without it. Such a gem uses ferro-rb_sys, ferro-cfg_if,
ferro-smallvec, ferro-libc, and ferro-windows_link too, and does for each
what its design document lists. For parking_lot it:

- holds `ferro_parking_lot_dylib` at `ext/ferro_parking_lot_dylib`, the path
  it has here, on every system, copied from the ferro-parking_lot it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_parking_lot_dylib` under
  `[target.'cfg(any(target_os = "linux", windows))'.dependencies]`, and refers
  to it in code under the same `cfg`;
- asks parking_lot for no feature the library lacks;
- locks parking_lot, parking_lot_core, lock_api, and scopeguard at the
  versions this gem's `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-parking_lot at its exact version, and requires
  `ferro/parking_lot` before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-arboard and ferro-tao, whose programs use parking_lot,
ship none either; a gem that does and comes to require this one needs them
first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of parking_lot yet, so
  `Ferro::ParkingLot::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
