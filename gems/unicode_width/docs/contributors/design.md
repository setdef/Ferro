<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-unicode_width

ferro-unicode_width binds unicode-width 0.1, the crate that says how many
columns text takes in a terminal, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #604, #561). miette 7,
whose library ferro-miette carries, and miette 5 below kdl 4 use it. This
document holds what spans its files: what the shared library is, which
release and features it is built with, how the extension reaches Ruby, how
each system's loader finds the library, and what another gem's build has to
match to use it. Citations are to unicode-width 0.1.14, magnus 0.10.0, rustc
1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_unicode_width_dylib` is a Rust `dylib` that depends on unicode-width from
crates.io and re-exports it, and `ext/ferro_unicode_width` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

unicode-width's public methods are marked `#[inline]` (`src/lib.rs`), so
rustc compiles them into each crate that uses them, and the library holds its
tables and the functions those methods call. On Linux and Windows the linker
records the library only where the extension refers to one of its symbols,
where macOS's records it either way (#508). The extension doesn't bind any
item of unicode-width yet, so it refers to the width of a `str`, whose code,
compiled into the extension, imports the library's tables.

## The release

The gem binds 0.1.14, not unicode-width's latest release, which is on 0.2.
miette 7.6.0, and the miette 5.10.0 that kdl 4, below ferro-kdl's `v1` and
`v1-fallback` sets, depends on, require `^0.1`, which Cargo treats as
incompatible with 0.2. 0.1.14 is the newest release all of them can build
with, so the gem binds it, as #603 decides, and stays below 1.0.0 until it
can bind the latest. usage-lib also uses unicode-width 0.2, an incompatible
release that only usage-lib contains, so it stays inside ferro-usage_lib.

## unicode-width's features

The library is built with `default`, which is `cjk`: the union of what
`cargo tree` shows the crates in Ferro's gems asking of unicode-width 0.1 on
Linux, macOS, and Windows, in every option set. Cargo hashes a crate's
features into the names of its symbols, so a gem that uses the library builds
unicode-width with these, and no feature is one an installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
The crate's other features, `no_std`, which turns nothing on, and
`rustc-dep-of-std`, for building Rust's standard library, are left out
(`Cargo.toml`, `[features]`).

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
`make` copies the library of unicode-width beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and magnus
stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_unicode_width_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/unicode_width.rb` has ferro-std's `DllFolders`
  load the library from the extension's folder before it requires the
  extension.

`lib/ferro/unicode_width.rb` requires `ferro/std`, `ferro/rb_sys`, `ferro/bytes`,
and `ferro/magnus`
first, so each system's loader answers the requests for their libraries with
the copies those gems loaded.

## A gem that uses ferro-unicode_width

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-unicode_width and without
it. Such a gem uses ferro-rb_sys too, and does for unicode-width what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For unicode-width it:

- holds `ferro_unicode_width_dylib` at `ext/ferro_unicode_width_dylib`, the path it has
  here, copied from the ferro-unicode_width it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_unicode_width_dylib` and refers to it in its code;
- asks unicode-width for no feature the library lacks;
- locks unicode-width at this gem's version;
- builds with this gem's release profile; and
- requires ferro-unicode_width at a range of its releases, and requires
  `ferro/unicode_width` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of unicode-width yet, so `Ferro::UnicodeWidth::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's install
  that its build matches the library's.
