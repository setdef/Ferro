<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-rustix

ferro-rustix binds rustix, the crate of safe bindings to Unix and Linux
system calls, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #606). Crates in the
programs of ferro-arboard, ferro-global_hotkey, ferro-notify_rust, and
ferro-rfd use it, among them x11rb, gethostname, wayland-backend,
wl-clipboard-rs, and zbus. ferro-x11rb builds on this gem. This document
holds what spans its files: what the shared library is, which systems and
features it is built for, how the extension reaches Ruby, how Linux's
loader finds the library, and what another gem's build has to match to use
it. Citations are to rustix 1.1.7, magnus 0.9.4, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_rustix_dylib` is a Rust `dylib` that depends on rustix from
crates.io and re-exports it, and `ext/ferro_rustix` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

## What the library holds

rustix calls Linux directly on x86, x86_64, Arm, AArch64, and RISC-V 64,
through the types and constants of linux-raw-sys, and not through the C
library (`Cargo.toml`, the `linux-raw-sys` and `libc` targets). No crate
but rustix uses linux-raw-sys in Ferro's gems, so it stays inside the
library. bitflags is another gem's crate, so `ferro_rustix_dylib` depends
on ferro-bitflags's library crate, which `extconf.rb` copies into `ext/`
from the release `needs.yml` lists.

Building with `--cfg rustix_use_libc` in `RUSTFLAGS` changes the crates
below rustix and the code inside it, so a build that sets it doesn't match
this library.

Most of rustix is generic over its file descriptor arguments or marked
`#[inline]`. Linux's linker records the library only where the extension
refers to one of its symbols (#508), and the extension doesn't bind any
item yet, so it refers to the `Display` of `io::Errno`
(`src/io/errno.rs:28`).

## Systems

Only the Linux programs of Ferro's gems contain rustix, in their default
builds and in every option set they offer. rustix compiles on macOS and
Windows too, but no Ferro gem's program for either contains it, so the gem
builds on Linux alone and an install elsewhere needs nothing of rustix.

The gem has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/rustix.rb` defines the module and loads
nothing.

## rustix's features

The library is built with `event`, `fs`, `net`, `pipe`, `process`,
`system`, `time`, and `std`, the default, which turns on `alloc`
(`Cargo.toml`, `[features]`). It is the union of what
`cargo tree -e normal,no-proc-macro` for `x86_64-unknown-linux-gnu` and
`aarch64-unknown-linux-gnu` lists for rustix in each program that contains
it, in its default build and in every option set:

| Program | Features it asks for, besides `alloc` and `std` |
| - | - |
| ferro-arboard | `event`, `fs`, `net`, `system`, and `process` with `wayland-data-control` |
| ferro-global_hotkey | `event`, `fs`, `net`, `system` |
| ferro-notify_rust | `event`, `net`, `pipe`, `process`, `time` |
| ferro-rfd | `event`, `fs`, `net`, `process` |

Cargo hashes a crate's features into the names of its symbols, so a gem
that uses the library builds rustix with these, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds rustix's items sorts the other features into those the gem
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
`make` copies the library of rustix beside the extension, and
`make install` installs it there. The libraries of the other gems stay in
their gems.

## Where the library is found

The library's soname is its file name, which `build.rs` gives it, and the
extension carries a run-time search path of `$ORIGIN`.
`lib/ferro/rustix.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus`, and `ferro/bitflags` first, so Linux's loader answers the
requests for their libraries with the copies those gems loaded.

## A gem that uses ferro-rustix

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-rustix and without it. Such a gem uses ferro-rb_sys too, and does for
rustix what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"),
and for ferro-bitflags what
its design document lists.
For rustix it:

- holds `ferro_rustix_dylib` at `ext/ferro_rustix_dylib`, the path it has
  here, on every system, copied from the ferro-rustix it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_rustix_dylib` under
  `[target.'cfg(target_os = "linux")'.dependencies]`, and refers to it in code
  under the same `cfg`;
- asks rustix for no feature the library lacks;
- locks rustix and linux-raw-sys, the crate below it, at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-rustix at its exact version, and requires `ferro/rustix`
  before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-arboard, ferro-global_hotkey, ferro-notify_rust, and ferro-rfd,
whose programs use rustix, ship none either; a gem that does and
comes to require this one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of rustix yet, so `Ferro::Rustix::Native`
  is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
