<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-percent_encoding

ferro-percent_encoding binds percent-encoding, the crate that percent
encodes and decodes text and bytes, which url and form_urlencoded use, so
that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #500). This document
holds what spans its files: what the shared library is, how the extension
reaches Ruby, how each system's loader finds the library, and what another
gem's build has to match to use it. Citations are to percent-encoding
2.3.2, magnus 0.9.4, rustc 1.100.1, and Cargo 1.100.1, the versions the
gem builds with.

## Two crates

`ext/ferro_percent_encoding_dylib` is a Rust `dylib` that depends on
percent-encoding from crates.io and does nothing but re-export it, and
`ext/ferro_percent_encoding` is the extension Ruby loads, a `cdylib`, for
the reasons ferro-rb_sys's design document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

The linker records the library only where the extension refers to one of
its symbols, and the extension doesn't bind any item of percent-encoding
yet, so it refers to `PercentEncode`'s `Display`, which is neither generic
nor marked `#[inline]` (`src/lib.rs`, at 2.3.2) and so is compiled into
the library. The crate's encoding and decoding functions are marked
`#[inline]`, so a reference to one of them would compile a copy into the
extension and leave the library out.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native
layer does ([ADR 003](../../../../docs/contributors/adr/003.md)), and
takes magnus from ferro-magnus's shared library, which runs on the
libraries of rb-sys and bytes that ferro-rb_sys and ferro-bytes carry.
It is a gem that uses ferro-magnus, and builds as ferro-magnus's design
document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). Its `extconf.rb` copies four crates
into `vendor/`, each from the release `needs.yml` lists, with
ferro-rb_sys's `FerroRbSysLibraryCrate`: the library crates of
ferro-rb_sys, ferro-bytes, and ferro-magnus, and the patched magnus that
ferro-magnus holds, at `vendor/magnus_magnus`, its path there, since
Cargo hashes that path into the names of magnus's symbols. In the
repository the Rakefile writes them too, before any Cargo command, and the
packaging check writes them into the unpacked gem.

ferro-std, ferro-rb_sys, and ferro-bytes reach Ruby without magnus,
because ferro-magnus's library is built on their crates and needs their
gems. magnus uses nothing of percent-encoding, so ferro-magnus doesn't
need this gem, and this gem can need ferro-magnus. Two other ways lost:

- **rb-sys alone, through ferro-rb_sys's library,** as ferro-bytes's
  extension reaches Ruby. It leaves the native layer off magnus, where
  ADR 003 puts every gem, and the items to bind would need by hand what
  magnus already does: wrapping a Rust value in a Ruby object, converting
  values, and raising Ruby's exceptions.
- **A copy of magnus linked into the extension,** as the gems built before
  ferro-magnus hold. It puts a second magnus in a process, where Ferro
  holds each crate once (#470).

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of percent-encoding beside the extension, and
`make install` installs it there. The libraries of rb-sys, bytes, and
magnus stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_percent_encoding_dylib.dylib`, and the extension
  carries an rpath of `@loader_path`.
- Windows: `lib/ferro/percent_encoding.rb` adds the extension's folder to
  the DLL search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/percent_encoding.rb` requires `ferro/std`, `ferro/rb_sys`,
`ferro/bytes`, and `ferro/magnus` first, so each system's loader answers
the requests for their libraries with the copies those gems loaded.

## percent-encoding's features

The crate has `std`, its default, which turns on `alloc`. The library is
built with the default, so both are built in: `alloc` adds the items that
allocate, such as `PercentDecode::decode_utf8`, and `std` changes nothing
a caller sees. Cargo hashes a crate's features into the names of its
symbols, so no feature of percent-encoding can be one an installer
chooses, as with rb-sys's. A workspace that depends on
`ferro_percent_encoding_dylib` builds percent-encoding with these features
even where its other crates ask for fewer, as url asks for `alloc` without
the default.

## A gem that uses ferro-percent_encoding

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-percent_encoding
and without it. Such a gem uses ferro-rb_sys too, and does for
percent-encoding what ferro-rb_sys's design document lists for rb-sys: it
depends on `ferro_percent_encoding_dylib` and refers to it in its code,
locks percent-encoding at this gem's version, builds with this gem's
release profile, requires ferro-percent_encoding at its exact version, and
requires `ferro/percent_encoding` before its extension. It copies
`ferro_percent_encoding_dylib` into its
`vendor/ferro_percent_encoding_dylib` with ferro-rb_sys's
`FerroRbSysLibraryCrate`, from the ferro-percent_encoding it requires.

## What it doesn't do

- It doesn't bind any item of percent-encoding yet, so
  `Ferro::PercentEncoding::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
- ferro-url and ferro-urlpattern still link copies of percent-encoding of
  their own (#528, #529).
