<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-libc

ferro-libc binds libc, the crate that declares the functions and types of
each system's C library, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #565). time, num_threads
below it, and crates in other gems' programs use it. This document holds what
spans its files: why a crate with no compiled code is a shared library, when a
system loads it, which features it is built with, and what another gem's build
has to match to use it. Citations are to libc 0.2.192, rustc 1.100.1, and
Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_libc_dylib` is a Rust `dylib` that depends on libc from crates.io
and does nothing but re-export it, and `ext/ferro_libc` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates").

The copy of libc that Rust's standard library uses is another crate, built
into std's shared library, so ferro-std's library and this one don't
conflict.

## Why a library with no code

libc's items are declarations of the C library, constants, types, and
functions marked `#[inline]` (`src/macros.rs`, `f!` and `safe_f!`), so the
library holds the crate's metadata and no code for another crate to import.
It is a shared library all the same, because rustc refuses to build a crate
that uses two Rust shared libraries which both contain libc, and builds it
when libc is a shared library of its own (#470, "Facts").

## Where the library is found

The extension refers to the library and imports nothing from it, so each
system's linker decides by its own rule whether the extension depends on it,
as ferro-zerofrom's design document describes
([`gems/zerofrom/docs/contributors/design.md`](../../../zerofrom/docs/contributors/design.md),
"Where the library is found"): macOS records the library, by the install name
`build.rs` gives it, and the extension carries an rpath of `@loader_path`,
while on Linux and Windows nothing loads it. The other ways it weighed lose
here too. An item that compiles code into the library, such as a type magnus
wraps there, would make the extension import it, and then Linux and Windows
need what ferro-percent_encoding does for them
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Where the library is found").

## Reaching Ruby

The extension reaches Ruby through magnus, as ferro-percent_encoding's does,
from ferro-magnus's shared library, on the libraries of rb-sys and bytes that
ferro-rb_sys and ferro-bytes carry, and builds as ferro-magnus's design
document lists for a gem that uses it
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). magnus uses nothing of this gem's library, so
ferro-magnus doesn't need this gem: the copy of libc below rb-sys is compiled
for rb-sys's build script, not linked into a library.

## libc's features

The crate has `std`, its default, `extra_traits`, which derives more traits
for its types, and features that only rustc's standard library build uses
(`Cargo.toml`, `[features]`). The library is built with `std`, which the
crates in Ferro's gems that use libc ask for, and Cargo hashes a crate's
features into the names of its symbols, so a gem that uses the library builds
libc with it. No feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)),
and whoever binds libc's items sorts the rest into those the gem builds in and
those it drops.

## A gem that uses ferro-libc

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-libc and without it.
Such a gem:

- holds `ferro_libc_dylib` at `ext/ferro_libc_dylib`, the path it has here
  ([`repository.md`](../../../../docs/contributors/design/repository.md),
  "A gem that depends on another gem"), copied from the ferro-libc it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_libc_dylib` and refers to it in its code, since rustc
  links a crate only where code refers to it;
- asks libc for no feature the library lacks;
- locks libc at this gem's version;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-libc at its exact version, and requires `ferro/libc` before
  its extension.

## What it doesn't do

- It doesn't bind any item of libc yet, so `Ferro::Libc::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it has no methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
