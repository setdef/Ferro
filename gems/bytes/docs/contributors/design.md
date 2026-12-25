<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-bytes

ferro-bytes binds bytes, the crate of types for working with bytes that
magnus uses, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #495). This
document holds what spans its files: what the shared library is, how the
extension reaches Ruby, how each system's loader finds the library, and
what another gem's build has to match to use it. Citations are to rustc
1.100.1 and Cargo 1.100.1, the versions the gem builds with.

## Two crates

`ext/ferro_bytes_dylib` is a Rust `dylib` that depends on bytes from
crates.io and does nothing but re-export it, and `ext/ferro_bytes` is the
extension Ruby loads, a `cdylib`, for the reasons ferro-rb_sys's design
document gives for the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). Loading the extension makes the loader load the library,
so it is in the process before any other Ferro gem's extension that uses
it.

On Linux and Windows the linker records the library only where the
extension refers to one of its symbols, where macOS's records it either
way (#508). The extension doesn't bind any item of bytes yet, so it refers
to `BytesMut::zeroed`, which is neither generic nor marked `#[inline]` and
so is compiled into the library alone.

## Reaching Ruby

The bytes crate doesn't use rb-sys, but the extension calls Ruby's C API
to define its modules, and it does so through ferro-rb_sys's shared
library, as ferro-rb_sys's extension does. Cargo compiles against a
crate's source, so `extconf.rb` copies ferro-rb_sys's library crate into
`ext/ferro_rb_sys_dylib`, the path `ext/ferro_bytes/Cargo.toml` gives,
with that gem's `FerroRbSysLibraryCrate`, from the ferro-rb_sys that
`needs.yml` lists. ferro-rb_sys's design document says how the copy works
("A gem that uses ferro-rb_sys"). In the repository the Rakefile writes it
too, before any Cargo command, and the packaging check writes it into the
unpacked gem.

Three other ways to reach Ruby, and one other way to reach the crate, lost:

- **A path from `Cargo.toml` to the ferro-rb_sys gem's folder.** It holds
  in a checkout, and not for an installed gem, whose folder has its
  version in its name.
- **A copy of rb-sys linked into the extension,** as the gems built before
  ferro-rb_sys hold. It puts a second rb-sys in a process, where Ferro
  holds each crate once (#470).
- **Declarations of the few functions by hand, with `extern "C"`.** They
  are binding code that rb-sys already holds (CONTRIBUTING.md, "Reuse
  before you build"), and they leave the extension off the stack every
  gem is built on ([ADR 009](../../../../docs/contributors/adr/009.md)).
- **magnus.** It is a gem of its own (#511), which uses ferro-bytes, so a
  magnus linked into this extension would be a second copy beside it.

## How the libraries are linked

As ferro-rb_sys's are
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"How the libraries are linked"): every crate builds with
`-C prefer-dynamic` through `RUSTFLAGS`, and `extconf.rb` takes the rustc
check, target, and `rustc_args` from the ferro-std that `needs.yml` lists.
`make` copies the library of bytes beside the extension, and
`make install` installs it there. rb-sys's library stays in ferro-rb_sys.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives
  it, and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_bytes_dylib.dylib`, and the extension carries an rpath
  of `@loader_path`.
- Windows: `lib/ferro/bytes.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the
  extension.

`lib/ferro/bytes.rb` requires `ferro/std` and `ferro/rb_sys` first, so
each system's loader answers the requests for their libraries with the
copies those gems loaded.

## bytes's features

Cargo hashes a crate's features into the names of its symbols, so every
crate that uses the library builds bytes with the library's features,
and no feature of bytes can be one an installer chooses, as with rb-sys's.
The library builds bytes with its default feature, `std`, which magnus
0.9.4 asks for. Whoever binds bytes's items sorts the rest of its
features into those the gem builds in and those it drops.

## A gem that uses ferro-bytes

Another gem's extension uses this library when its build matches the
library's. `test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-bytes and
without it. Such a gem uses ferro-rb_sys too, and does for bytes what
ferro-rb_sys's design document lists for rb-sys: it holds
`ferro_bytes_dylib` at `ext/ferro_bytes_dylib`, copied from the
ferro-bytes it requires with ferro-rb_sys's `FerroRbSysLibraryCrate`,
depends on it and refers to it in its code, asks bytes for no feature the
library lacks, locks bytes at this gem's version, builds with this gem's
release profile, requires ferro-bytes at its exact version, and requires
`ferro/bytes` before its extension.

## What it doesn't do

- It doesn't bind any item of bytes yet, so `Ferro::Bytes::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no
  methods.
- It has no precompiled gem; it installs from source.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
