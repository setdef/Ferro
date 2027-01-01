<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-num_traits

ferro-num_traits binds num-traits, the crate of traits for numbers, such as
`Num`, `Zero`, `Float`, and `PrimInt`, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #604). image below
arboard and notify-rust, chrono below notify-rust, kdl, and usage-lib use it.
This document holds what spans its files: what the shared library is, which
release and features it is built with, how the extension reaches Ruby, how
each system's loader finds the library, and what another gem's build has to
match to use it. Citations are to num-traits 0.2.19, magnus 0.10.0, rustc
1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_num_traits_dylib` is a Rust `dylib` that depends on num-traits from
crates.io and re-exports it, and `ext/ferro_num_traits` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

Most of num-traits is trait declarations, generic functions, and methods
marked `#[inline]`, which rustc compiles into each crate that uses them, so
the library holds little compiled code. On Linux and Windows the linker
records the library only where the extension refers to one of its symbols,
where macOS's records it either way (#508). The extension doesn't bind any
item of num-traits yet, so it refers to the `Display` of `ParseFloatError`
(`src/lib.rs:199`), which is neither generic nor marked `#[inline]` and so
is compiled into the library.

## num-traits's features

The library is built with `std`, the crate's default, and `i128`, the union
of what `cargo tree` shows the crates in Ferro's gems asking of it on Linux,
macOS, and Windows, in every option set: each asks for `std`, and on Linux
notify-rust's program asks for `i128` too, which changes nothing since
num-traits 0.2.19 declares it as an empty feature (`Cargo.toml`,
`[features]`). Cargo hashes a crate's features into the names of its symbols,
so a gem that uses the library builds num-traits with these, and no feature
is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`libm`, which computes floating-point functions without the standard
library, is left out, and whoever binds num-traits's items sorts it into
those the gem builds in and those it drops.

## autocfg

num-traits's build script uses autocfg, and Cargo hashes the release of each
crate below a library's crate, its build script's among them, into the names
of its symbols
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). The gem locks autocfg 1.5.1, the release
that every other Ferro gem's `Cargo.lock` has, so a gem that moves onto this
library keeps it.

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
`make` copies the library of num-traits beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and magnus
stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_num_traits_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/num_traits.rb` has ferro-std's `DllFolders` load
  the library from the extension's folder before it requires the
  extension.

`lib/ferro/num_traits.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus`
first, so each system's loader answers the requests for their libraries with
the copies those gems loaded.

## A gem that uses ferro-num_traits

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-num_traits and without
it. Such a gem uses ferro-rb_sys too, and does for num-traits what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For num-traits it:

- holds `ferro_num_traits_dylib` at `ext/ferro_num_traits_dylib`, the path it has
  here, copied from the ferro-num_traits it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_num_traits_dylib` and refers to it in its code;
- asks num-traits for no feature the library lacks;
- locks num-traits and autocfg at this gem's versions;
- builds with this gem's release profile; and
- requires ferro-num_traits at a range of its releases, and requires
  `ferro/num_traits` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of num-traits yet, so `Ferro::NumTraits::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
