<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-miette

ferro-miette binds miette, the crate for diagnostic errors, so that a
process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #604). kdl and
usage-lib use it. This document holds what spans its files: what the shared
library is, which features it is built with, how the extension reaches Ruby,
how each system's loader finds the library, and what another gem's build has
to match to use it. Citations are to miette 7.6.0, magnus 0.10.0, rustc
1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_miette_dylib` is a Rust `dylib` that depends on miette from
crates.io and re-exports it, and `ext/ferro_miette` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

On Linux and Windows the linker records the library only where the extension
refers to one of its symbols, where macOS's records it either way (#508). The
extension doesn't bind any item of miette yet, so it refers to the `Display`
of `InstallError` (`src/eyreish/mod.rs:71`), which is neither generic nor
marked `#[inline]` and so is compiled into the library.

## The other libraries

miette depends on cfg-if and on unicode-width 0.1, so its library takes each
from the library of its gem, ferro-cfg_if and ferro-unicode_width, as its
`needs.yml` lists, and a process holds one copy of each. cfg-if is a macro,
which compiles to no code, so only macOS's linker records its library as one
miette's library needs. miette's plain-text report handler measures columns
with unicode-width's tables, which its library imports from the library of
unicode-width.

unicode-width is at 0.1.14 because miette requires 0.1, which Cargo treats
as incompatible with the 0.2 that the crate's latest release is
([`gems/unicode_width/docs/contributors/design.md`](../../../unicode_width/docs/contributors/design.md),
"The release").

A gem that uses miette's library needs ferro-cfg_if and ferro-unicode_width
too, and holds their library crates at `ext/ferro_cfg_if_dylib` and
`ext/ferro_unicode_width_dylib`, the paths `ferro_miette_dylib` takes them
by.

## miette's features

The library is built with none of miette's features. That is the union of
what `cargo tree` shows the crates in Ferro's gems asking of miette 7 on
Linux, macOS, and Windows, in every option set: kdl and usage-lib depend on
it with `default-features = false`, and ask for nothing. So miette's default,
`derive`, is left out, with `fancy` and the features it stands for,
`syntect-highlighter`, and `serde` (`Cargo.toml`, `[features]`). Cargo hashes
a crate's features into the names of its symbols, so a gem that uses the
library builds miette with none of them, and no feature is one an installer
can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
Whoever binds miette's items sorts the features into those the gem builds in
and those it drops.

miette 5.10.0, which kdl uses for KDL 1 in its `v1` and `v1-fallback` sets,
is an incompatible release that only kdl contains, so it stays inside
ferro-kdl.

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
`make` copies the library of miette beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, magnus, cfg-if, and unicode-width
stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_miette_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/miette.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/miette.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
`ferro/magnus`, `ferro/cfg_if`, and `ferro/unicode_width`
first, so each system's loader answers the requests for their libraries with
the copies those gems loaded.

## A gem that uses ferro-miette

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-miette and without
it. Such a gem uses ferro-rb_sys too, and does for miette what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For miette it:

- holds `ferro_miette_dylib` at `ext/ferro_miette_dylib`, the path it has
  here, copied from the ferro-miette it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_miette_dylib` and refers to it in its code;
- asks miette for no feature the library lacks;
- locks miette, cfg-if, and unicode-width at this gem's versions;
- builds with this gem's release profile; and
- requires ferro-miette at a range of its releases, and requires `ferro/miette`
  before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of miette yet, so `Ferro::Miette::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
