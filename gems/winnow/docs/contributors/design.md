<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-winnow

ferro-winnow binds winnow, the crate of parser combinators, so that a process
holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #604). usage-lib, and
zbus below notify-rust on Linux, use it. This document holds what spans its
files: what the shared library is, which features it is built with, how the
extension reaches Ruby, how each system's loader finds the library, and what
another gem's build has to match to use it. Citations are to winnow 1.0.5,
magnus 0.10.0, rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds
with.

## Two crates

`ext/ferro_winnow_dylib` is a Rust `dylib` that depends on winnow from
crates.io and re-exports it, and `ext/ferro_winnow` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

Most of winnow is generic, so rustc compiles it into each crate that uses it,
and the library holds little compiled code. On Linux and Windows the linker
records the library only where the extension refers to one of its symbols,
where macOS's records it either way (#508). The extension doesn't bind any
item of winnow yet, so it refers to the `trace` of `&BStr` as a `Stream`
(`src/stream/bstr.rs`), which is neither generic over a type nor marked
`#[inline]` and so is compiled into the library.

## The release

winnow 0.7, which kdl 6 uses, is incompatible with winnow 1, and only kdl
contains it, so it stays inside ferro-kdl (#470, "Facts"). The gem binds
1.0.5, winnow 1's latest release.

## winnow's features

The library is built with `std`, `ascii`, `binary`, and `parser`, winnow's
default features, and `unstable-recover`, the union of what `cargo tree`
shows the crates in Ferro's gems asking of winnow 1 on Linux, macOS, and
Windows, in every option set: usage-lib asks for `unstable-recover`, and on
Linux zbus, below notify-rust, asks for the default ones.
`std` turns on `alloc`. Cargo hashes a crate's features into the names of its
symbols, so a gem that uses the library builds winnow with these, and no
feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
`simd`, which searches with memchr, `debug`, which prints a trace of each
parser, are left out. No
gem's program asks for `simd`, so winnow's library needs no memchr library,
and `Cargo.lock` lists memchr below winnow without a build compiling it for
winnow, since `std` names it as a weak feature, `memchr?/std`.
Whoever binds winnow's items sorts them into those the gem builds in and
those it drops.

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
`make` copies the library of winnow beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and magnus
stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_winnow_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/winnow.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/winnow.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus`
first, so each system's loader answers the requests for their libraries with
the copies those gems loaded.

## A gem that uses ferro-winnow

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-winnow and without
it. Such a gem uses ferro-rb_sys too, and does for winnow what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For winnow it:

- holds `ferro_winnow_dylib` at `ext/ferro_winnow_dylib`, the path it has
  here, copied from the ferro-winnow it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_winnow_dylib` and refers to it in its code;
- asks winnow for no feature the library lacks;
- locks winnow at this gem's version;
- builds with this gem's release profile; and
- requires ferro-winnow at a range of its releases, and requires `ferro/winnow`
  before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of winnow yet, so `Ferro::Winnow::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
