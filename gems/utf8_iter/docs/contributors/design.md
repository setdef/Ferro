<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-utf8_iter

ferro-utf8_iter binds utf8_iter, the crate that iterates over the
characters of bytes that may be invalid UTF-8, which idna and ICU4X's
crates use, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #514). This document
holds what spans its files: what the shared library is, why it holds a
second crate, how the extension reaches Ruby, how each system's loader
finds the library, and what another gem's build has to match to use it.
Citations are to utf8_iter 1.1.0, utf_types 1.0.0, magnus 0.9.4, rustc
1.100.1, and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_utf8_iter_dylib` is a Rust `dylib` that depends on utf8_iter
from crates.io and re-exports it, and `ext/ferro_utf8_iter` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either
way (#508). The extension doesn't bind any item of utf8_iter yet, so it
refers to the `Display` of `Utf8CharsError` (`src/report.rs:30-34`), which
is neither generic nor marked `#[inline]` and so is compiled into the
library. The crate's iterators are generic or marked `#[inline(always)]`,
and a reference to such a function compiles a copy into the extension,
which on those two systems leaves the library out.

## utf_types

utf8_iter depends on utf_types, the crate of the types for UTF-8 and UTF-16
code units (`Cargo.toml`), and rustc links it into the library with
utf8_iter. utf8_iter doesn't re-export it, and its `Utf8Handler` trait
takes its types (`src/handler.rs:44-103`), so a crate that implements the
trait depends on utf_types itself, and rustc takes that copy from the
library too. utf_types has no gem of its own: no other crate in these
gems uses it, and a Rubyist reaches none of it (#506).

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 009](../../../../docs/contributors/adr/009.md)), and
takes magnus from ferro-magnus's shared library, as
ferro-percent_encoding's extension does
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Reaching Ruby"). It is a gem that uses ferro-magnus, and builds as
ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus").

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of utf8_iter beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_utf8_iter_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/utf8_iter.rb` adds the extension's folder to the
  DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/utf8_iter.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, and `ferro/magnus` first, so each system's loader answers
the requests for their libraries with the copies those gems loaded.

## A gem that uses ferro-utf8_iter

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-utf8_iter and
without it. Such a gem uses ferro-rb_sys too, and does for utf8_iter what
ferro-rb_sys's design document lists for rb-sys
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"A gem that uses ferro-rb_sys"). For utf8_iter it:

- holds `ferro_utf8_iter_dylib` at `ext/ferro_utf8_iter_dylib`, the path it
  has here, copied from the ferro-utf8_iter it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`;
- depends on `ferro_utf8_iter_dylib` and refers to it in its code;
- locks utf8_iter and utf_types at this gem's versions;
- builds with this gem's release profile; and
- requires ferro-utf8_iter at its exact version, and requires
  `ferro/utf8_iter` before its extension.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## What it doesn't do

- It doesn't bind any item of utf8_iter yet, so `Ferro::Utf8Iter::Native`
  is empty.
- Its library wraps none of utf8_iter's types yet, so no value of them
  crosses between gems.
- It doesn't offer a Cargo feature, since utf8_iter has none.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-idna, ferro-url, and ferro-urlpattern still link copies of
  utf8_iter of their own (#527, #528, #529).
