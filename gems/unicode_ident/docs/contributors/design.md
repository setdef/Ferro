<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-unicode_ident

ferro-unicode_ident binds unicode-ident, the crate that says whether a
character can start or continue a Unicode identifier, so that a process
holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #565). proc-macro2
depends on it, which ferro-time's and ferro-notify_rust's programs use, and
so does syn, which ferro-notify_rust's program uses. This document holds
what spans its files: what the shared library is, how the extension reaches
Ruby, how each system's loader finds the library, and what another gem's
build has to match to use it. Citations are to unicode-ident 1.0.27, magnus
0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_unicode_ident_dylib` is a Rust `dylib` that depends on
unicode-ident from crates.io and re-exports it, and
`ext/ferro_unicode_ident` is the extension Ruby loads, a `cdylib`, for the
reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either way
(#508). The extension doesn't bind any item of unicode-ident yet, so it
refers to `is_xid_start` (`src/lib.rs:269`), which is neither generic nor
marked `#[inline]` and so is compiled into the library.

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
so ferro-magnus doesn't need this gem: the copy of unicode-ident below
magnus-macros is compiled for the build, not linked into magnus's library.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of unicode-ident beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_unicode_ident_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/unicode_ident.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/unicode_ident.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, and `ferro/magnus` first, so each system's loader answers
the requests for their libraries with the copies those gems loaded.

## A gem that uses ferro-unicode_ident

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-unicode_ident and
without it. Such a gem uses ferro-rb_sys too, and does for unicode-ident
what ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For unicode-ident it:

- holds `ferro_unicode_ident_dylib` at `ext/ferro_unicode_ident_dylib`, the
  path it has here, copied from the ferro-unicode_ident it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_unicode_ident_dylib` and refers to it in its code;
- locks unicode-ident at this gem's version;
- builds with this gem's release profile; and
- requires ferro-unicode_ident at its exact version, and requires
  `ferro/unicode_ident` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of unicode-ident yet, so
  `Ferro::UnicodeIdent::Native` is empty.
- It doesn't offer a Cargo feature, since unicode-ident has none.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
