<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-image

ferro-image binds image, the crate that reads, writes, and changes images,
so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #607). arboard and
notify-rust use it. This document holds what spans its files: what the shared
library is, which features it is built with, which crates below image it
holds and which it takes from other gems, what holds the lockfile back, how
each system's loader finds the library, and what another gem's build has to
match to use it. Citations are to image 0.25.10, magnus 0.10.0, rustc 1.100.1,
and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_image_dylib` is a Rust `dylib` that depends on image from
crates.io and re-exports it, and `ext/ferro_image` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library, so
it is in the process before any other Ferro gem's extension that uses it.

On Linux and Windows the linker records the library only where the extension
refers to one of its symbols, where macOS's records it either way (#508). The
extension doesn't bind any item of image yet, so it refers to the `Display`
of `ImageError` (`src/error.rs:359`), which is neither generic nor marked
`#[inline]` and so is compiled into the library.

## image's features

The library is built with every feature that image's default features,
`rayon` and `default-formats`, turn on but `avif`, on every system. That has
what the crates in Ferro's gems use of image on Linux, macOS, and Windows, in
every option set: arboard asks for `png` on Linux, `bmp` and `png` on
Windows, and `tiff` on macOS, and notify-rust opens images in the default
formats. Every system's library has every one of them, so that an item one
gem's program uses is there whichever gem's install brought the crate. Cargo
hashes a crate's features into the names of its symbols, so a gem that uses
the library builds image with these, and no feature is one an installer can
choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).
[#735](https://github.com/setdef/Ferro/issues/735) asks for a choice of
`avif`.

`avif` only writes AVIF (`src/codecs/avif/mod.rs`), and brings in ravif and
rav1e, an AV1 encoder. Of the crates Ferro binds, only notify-rust asks for
it, through its `images` feature, which turns on image's default formats
(notify-rust 4.19.1, `Cargo.toml`), and notify-rust only opens images
(`src/image.rs`). A process holds one copy of image, so with `avif` in this
library, every app that uses ferro-arboard would ship an AV1 encoder that a
Rust app with arboard doesn't, and whoever distributes a build of rav1e
takes on the conditions of the Alliance for Open Media Patent License 1.0,
which rav1e 0.8.1 holds in `PATENTS`: include its text, make their own
patent claims that AV1 needs available under it, and lose the patents it
grants them if they sue over an AV1 implementation (sections 1.2.1, 1.3,
2.9, and 2.10) ([#653](https://github.com/setdef/Ferro/issues/653)). A gem
whose crate asks for `default-formats`, as notify-rust's `images` does, asks
instead for the crate's feature that leaves the formats to the build,
`images_no_default_features`, and takes this library's.

`Cargo.lock` still lists ravif, rav1e, and crates below them, though no build
compiles them: image's `rayon` and `nasm` features name features of ravif as
`ravif?/`, and Cargo locks what a weak feature names. `cargo tree` shows what
is built.

`avif-native` reads AVIF through dav1d, a C library, `nasm` builds rav1e's
assembly, which needs the nasm assembler, and `serde` implements another crate's traits. No gem's program
asks for any of them, so none is built in. Whoever binds image's items sorts
them, with `benchmarks` and `color_quant`, into those the gem builds in and
those it drops.

## Crates below image

The library takes each crate below image that has a gem from that gem's
library: bitflags, cfg-if, crossbeam-utils, either, num-traits, and
smallvec. The extension takes `std`, rb-sys, bytes, and magnus the same
way. So the gem needs ten others, and a source install compiles each in a
folder of its own.

The library holds every other crate below image, the codecs among them, such
as png, tiff, and exr, and rayon, which no other gem's program contains.

## The lockfile

`Cargo.lock` locks the crates below image at the releases ferro-notify_rust's
lock has, so that every image format the library has reads and writes as it
does there, but for the crates a gem's library holds, which it locks as that
library does.

exr stays at 1.74.2. exr 1.74.3 depends on multiversion on x86 and x86_64
(`Cargo.toml`, `[target.'cfg(any(target_arch = "x86", target_arch = "x86_64"))'.dependencies.multiversion]`),
and multiversion-macros turns on syn 2's `visit` feature. magnus-macros is
built on syn 2, so magnus's symbols got other names than ferro-magnus's
library exports, and the extension failed to load on Linux x86_64 with
`undefined symbol`, where it loaded on macOS arm64. Any crate below image
can do this to any library the gem uses, on one architecture alone, so
`test/test_lockfile.rb` compares what Cargo builds below each library's
crate, features included, with what that library's gem builds. When it fails
after a lockfile change, hold back the crate that asked for the feature.

## Reaching Ruby

The extension reaches Ruby through magnus, as every Ferro gem's native layer
does ([ADR 009](../../../../docs/contributors/adr/009.md)), and takes magnus
from ferro-magnus's shared library. It is a gem that uses ferro-magnus, and
builds as ferro-magnus's design document lists for one
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus").

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of image beside the extension, and `make install`
installs it there. The other libraries stay in their gems.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_image_dylib.dylib`, and the extension carries an rpath of
  `@loader_path`.
- Windows: `lib/ferro/image.rb` has ferro-std's `DllFolders` load the
  library from the extension's folder before it requires the extension.

`lib/ferro/image.rb` requires each gem that `needs.yml` lists first, so each
system's loader answers the requests for their libraries with the copies
those gems loaded.

## A gem that uses ferro-image

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-image and without
it. It writes and reads images with code it takes from the library. Such a
gem uses ferro-rb_sys and each gem in "Crates below image" too, and does for
each what its design document lists. For image it:

- holds `ferro_image_dylib` at `ext/ferro_image_dylib`, the path it has
  here, copied from the ferro-image it requires with ferro-rb_sys's
  `FerroRbSysLibraryCrate`, with the library crates that one uses;
- depends on `ferro_image_dylib` and refers to it in its code;
- asks image for no feature the library lacks;
- locks image and every crate below it at this gem's versions;
- builds with this gem's release profile; and
- requires ferro-image at a range of its releases, and requires `ferro/image`
  before its extension.

## Precompiled gems

A precompiled gem carries image's library beside the extension of each Ruby
ABI it holds, where the build's `make install` put it, and depends on the
precompiled gems of the gems it runs on, whose libraries the extension and
image's library import
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems"). Its `LICENSE-DEPENDENCIES.md` lists the crates the two
link, which don't include rav1e: `tasks/platform_gem.rb` takes them from
`cargo tree`, not from `Cargo.lock`.

## What it doesn't do

- It doesn't bind any item of image yet, so `Ferro::Image::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
