<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-memchr

ferro-memchr binds memchr, the crate that searches bytes for one, two, or
three bytes or for a substring, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #499). regex and the
crates below it, pulldown-cmark, pest, and glib use it. This document holds
what spans its files: what the shared library is, how the extension reaches
Ruby, how each system's loader finds the library, which features it is built
with, and what another gem's build has to match to use it. Citations are to
memchr 2.8.4, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions
the gem builds with.

## Two crates

`ext/ferro_memchr_dylib` is a Rust `dylib` that depends on memchr from
crates.io and re-exports it, and `ext/ferro_memchr` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either way
(#508). The extension doesn't bind any item of memchr yet, so it refers to
the `next` of a `memmem::FindIter` (`src/memmem/mod.rs:276`), which is
neither generic over a type nor marked `#[inline]` and so is compiled into
the library. memchr's functions for single bytes, such as `memchr`, are
marked `#[inline]` (`src/memchr.rs:26-27`), so a reference to one of them
would record nothing.

## memchr's features

The library is built with `default`, which is `std`, which turns on `alloc`
(`Cargo.toml`, `[features]`): the features the crates in Ferro's gems ask of
memchr on Linux, macOS, and Windows. Cargo hashes a crate's features into
the names of its symbols, so a gem that uses the library builds memchr with
these, even where its other crates ask for fewer, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
The library leaves out `logging`, which sends messages to Rust's `log`,
`libc` and `use_std`, which change nothing a search finds, and `core` and
`rustc-dep-of-std`, which are for building Rust's standard library.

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
so ferro-magnus doesn't need this gem: the copy of memchr below rb-sys is
compiled for rb-sys's build script, not linked into a library.

## ferro-rb_sys's lockfile

rb-sys's build script uses bindgen, which reaches memchr through regex, and
a Cargo workspace holds one release of memchr 2. Cargo hashes the release of
each crate below rb-sys, its build script's among them, into the names of
rb-sys's symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). So the memchr this gem binds is also the one
that ferro-rb_sys's `Cargo.lock`, and every gem's that uses its library,
locks below rb-sys, and moving this gem to another release of memchr moves
all of them. `test/test_lockfile.rb` fails when this gem's lock and
ferro-rb_sys's differ.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of memchr beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_memchr_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/memchr.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

`lib/ferro/memchr.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus` first, so each system's loader answers the requests for
their libraries with the copies those gems loaded.

## A gem that uses ferro-memchr

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-memchr and without
it. Such a gem uses ferro-rb_sys too, and does for memchr what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For memchr it:

- holds `ferro_memchr_dylib` at `ext/ferro_memchr_dylib`, the path it has
  here, copied from the ferro-memchr it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_memchr_dylib` and refers to it in its code;
- asks memchr for no feature the library lacks;
- locks memchr at this gem's version;
- builds with this gem's release profile; and
- requires ferro-memchr at its exact version, and requires `ferro/memchr`
  before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of memchr yet, so `Ferro::Memchr::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
