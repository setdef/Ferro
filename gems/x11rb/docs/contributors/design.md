<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-x11rb

ferro-x11rb binds x11rb, the crate of bindings to the X11 protocol, so that
Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #648). The programs of
ferro-arboard and ferro-global_hotkey use it, through arboard and
global-hotkey. This document holds what spans its files: which release it
binds, what the shared library is, which systems and features it is built
for, how the extension reaches Ruby, how Linux's loader finds the library,
and what another gem's build has to match to use it. Citations are to x11rb
0.13.2, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the gem
builds with.

## The release it binds

x11rb 0.13.2 is not the crate's latest release, 0.14.0 is, and the gem stays
below 1.0.0 until it binds the latest. arboard and global-hotkey require
x11rb 0.13, which Cargo treats as incompatible with 0.14, so the gem binds
the newest release they can build with, as
[#603](https://github.com/setdef/Ferro/issues/603) decides.

## Two crates

`ext/ferro_x11rb_dylib` is a Rust `dylib` that depends on x11rb from
crates.io and re-exports it, and `ext/ferro_x11rb` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library holds

`ferro_x11rb_dylib` links x11rb, x11rb-protocol, and gethostname. No crate
but x11rb uses the last two in Ferro's gems, so they stay inside the library.
rustix and bitflags are other gems' crates, so the library depends on
ferro-rustix's and ferro-bitflags's library crates, which `extconf.rb` copies
into `ext/` from the releases `needs.yml` lists. ferro-rustix's library is
built with every rustix feature x11rb asks for
([`gems/rustix/docs/contributors/design.md`](../../../rustix/docs/contributors/design.md),
"rustix's features").

Many of x11rb's items are generic over the connection or marked `#[inline]`.
Linux's linker records the library only where the extension refers to one of
its symbols (#508), and the extension doesn't bind any item yet, so it refers
to the `Display` of `errors::ConnectionError` (`src/errors.rs`).

## Systems

Only the Linux programs of Ferro's gems contain x11rb. x11rb compiles on
other systems with an X server, but no Ferro gem's program for macOS or
Windows contains it, so the gem builds on Linux alone and an install
elsewhere needs nothing of x11rb.

The gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/x11rb.rb` defines the module and loads
nothing.

## x11rb's features

The library is built with `xkb`, the union of what
`cargo tree -e normal,no-proc-macro` for `x86_64-unknown-linux-gnu` and
`aarch64-unknown-linux-gnu` lists for x11rb in the programs that contain it:
ferro-global_hotkey asks for `xkb`, and ferro-arboard, in each option set,
for none. The crate has no `default` feature.

Cargo hashes a crate's features into the names of its symbols, so a gem
that uses the library builds x11rb with `xkb`, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds x11rb's items sorts the other features into those the gem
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
`make` copies the library of x11rb beside the extension, and
`make install` installs it there. The libraries of the other gems stay in
their gems.

## Where the library is found

The library's soname is its file name, which `build.rs` gives it, and the
extension carries a run-time search path of `$ORIGIN`.
`lib/ferro/x11rb.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus`, `ferro/bitflags`, and
`ferro/rustix` first, so Linux's loader answers the
requests for their libraries with the copies those gems loaded.

## A gem that uses ferro-x11rb

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-x11rb and without it. Such a gem uses ferro-rb_sys too, and does for
x11rb what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"),
and for ferro-bitflags and
ferro-rustix what their design documents list.
For x11rb it:

- holds `ferro_x11rb_dylib` at `ext/ferro_x11rb_dylib`, the path it has
  here, on every system, copied from the ferro-x11rb it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_x11rb_dylib` under
  `[target.'cfg(target_os = "linux")'.dependencies]`, and refers to it in code
  under the same `cfg`;
- asks x11rb for no feature the library lacks;
- locks x11rb, x11rb-protocol, and gethostname at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-x11rb at its exact version, and requires `ferro/x11rb`
  before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-arboard and ferro-global_hotkey, whose programs use
x11rb, ship none either; a gem that does and
comes to require this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of x11rb yet, so `Ferro::X11rb::Native`
  is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
