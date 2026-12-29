<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-crossbeam_channel

ferro-crossbeam_channel binds crossbeam-channel, the crate of channels that
many threads send to and receive from, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #604). global-hotkey,
for the events it reports, and tao use it. This document holds what spans
its files: what the shared library is, which features it is built with, how
the extension reaches Ruby, how each system's loader finds the library, and
what another gem's build has to match to use it. Citations are to
crossbeam-channel 0.5.17, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1,
the versions the gem builds with.

## Two crates

`ext/ferro_crossbeam_channel_dylib` is a Rust `dylib` that depends on crossbeam-channel from
crates.io and re-exports it, and `ext/ferro_crossbeam_channel` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library shares

A channel is a value, so a sender and receiver that one extension makes
reach only whoever holds them, whichever copy of the crate made them.
Most of the crate is generic over what a channel carries, which rustc
compiles into each crate that uses it. On Linux and Windows the linker
records the library only where the extension refers to one of its symbols,
where macOS's records it either way (#508). The extension doesn't bind any
item of crossbeam-channel yet, so it refers to `after`, which is neither
generic nor marked `#[inline]` and so is compiled into the library.

## crossbeam-utils

crossbeam-channel depends on crossbeam-utils, which ferro-crossbeam_utils
holds, and rustc refuses to build a crate that uses two shared libraries
which both contain it. So the library takes crossbeam-utils from that gem's
library: the dylib crate depends on `ferro_crossbeam_utils_dylib` and
refers to it, and `needs.yml` lists ferro-crossbeam_utils. The gem holds that
library crate at `ext/ferro_crossbeam_utils_dylib`, the path it has in its
own gem, locks crossbeam-utils at that gem's release, and requires that gem
before its extension.

## crossbeam-channel's features

The library is built with `std`, its default, the union of what the crates
in Ferro's gems ask of crossbeam-channel on Linux, macOS, and Windows. The
crate has no other feature, and `std` turns on crossbeam-utils's `std`,
which ferro-crossbeam_utils's library has.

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
`make` copies the library of crossbeam-channel beside the extension, and
`make install` installs it there.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_crossbeam_channel_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/crossbeam_channel.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

`lib/ferro/crossbeam_channel.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus`, and `ferro/crossbeam_utils` first, so each system's loader answers the requests
for their libraries with the copies those gems loaded.

## A gem that uses ferro-crossbeam_channel

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-crossbeam_channel and
without it. Such a gem uses ferro-rb_sys too, and does for crossbeam-channel
what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For crossbeam-channel it:

- holds `ferro_crossbeam_channel_dylib` at `ext/ferro_crossbeam_channel_dylib`, the path it
  has here, copied from the ferro-crossbeam_channel it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_crossbeam_channel_dylib` and refers to it in its code;
- asks crossbeam-channel for no feature the library lacks;
- locks crossbeam-channel at this gem's version;
- builds with this gem's release profile; and
- requires ferro-crossbeam_channel at its exact version, and requires
  `ferro/crossbeam_channel` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

Such a gem also does for crossbeam-utils what ferro-crossbeam_utils's design
document lists
([`gems/crossbeam_utils/docs/contributors/design.md`](../../../crossbeam_utils/docs/contributors/design.md),
"A gem that uses ferro-crossbeam_utils").

## Precompiled gems

The gem has none. ferro-global_hotkey and ferro-tao, whose programs use
crossbeam-channel, ship none either; a gem that does and comes to require
this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of crossbeam_channel yet, so `Ferro::CrossbeamChannel::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
