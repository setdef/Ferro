<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-crossbeam_utils

ferro-crossbeam_utils binds crossbeam-utils, the crate of tools for
concurrent code, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604).
crossbeam-channel, concurrent-queue below tao, and rayon's crates below
notify-rust use it. ferro-crossbeam_channel builds on this gem. This
document holds what spans its files: what the shared library is, which
features it is built with, how the extension reaches Ruby, how each
system's loader finds the library, and what another gem's build has to
match to use it. Citations are to crossbeam-utils 0.8.23, magnus 0.9.4,
rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_crossbeam_utils_dylib` is a Rust `dylib` that depends on crossbeam-utils from
crates.io and re-exports it, and `ext/ferro_crossbeam_utils` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library shares

`sync::ShardedLock` numbers each thread in statics of the crate
(`src/sync/sharded_lock.rs`, `THREAD_INDICES`), so one copy numbers a
process's threads once. Much of the rest is generic or `#[inline]`, which
rustc compiles into each crate that uses it. On Linux and Windows the
linker records the library only where the extension refers to one of its
symbols, where macOS's records it either way (#508). The extension doesn't
bind any item of crossbeam-utils yet, so it refers to
`sync::Parker::park`, which is neither generic nor marked `#[inline]` and
so is compiled into the library.

## crossbeam-utils's features

The library is built with `std`, its default, the union of what the crates
in Ferro's gems ask of crossbeam-utils on Linux, macOS, and Windows. Cargo
hashes a crate's features into the names of its symbols, so a gem that uses
the library builds crossbeam-utils with it, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`nightly` needs a nightly rustc, and `loom` is for loom's model checker.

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
`make` copies the library of crossbeam-utils beside the extension, and
`make install` installs it there.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_crossbeam_utils_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/crossbeam_utils.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

`lib/ferro/crossbeam_utils.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus` first, so each system's loader answers the requests
for their libraries with the copies those gems loaded.

## A gem that uses ferro-crossbeam_utils

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-crossbeam_utils and
without it. Such a gem uses ferro-rb_sys too, and does for crossbeam-utils
what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For crossbeam-utils it:

- holds `ferro_crossbeam_utils_dylib` at `ext/ferro_crossbeam_utils_dylib`, the path it
  has here, copied from the ferro-crossbeam_utils it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_crossbeam_utils_dylib` and refers to it in its code;
- asks crossbeam-utils for no feature the library lacks;
- locks crossbeam-utils at this gem's version;
- builds with this gem's release profile; and
- requires ferro-crossbeam_utils at its exact version, and requires
  `ferro/crossbeam_utils` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-global_hotkey, ferro-tao, and ferro-notify_rust,
whose programs use crossbeam-utils, ship none either; a gem that does and
comes to require this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of crossbeam_utils yet, so `Ferro::CrossbeamUtils::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
