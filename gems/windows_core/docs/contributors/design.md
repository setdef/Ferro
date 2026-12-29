<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-windows_core

ferro-windows_core binds windows-core, the crate of the types through which
Rust calls COM and the Windows Runtime, so that a process holds one copy of
it ([ADR 008](../../../../docs/contributors/adr/008.md), #648). The programs
of ferro-notify_rust and ferro-tao use it, on Windows. This document holds
what spans its files: what the shared library holds, which release it binds,
how Windows finds it, which features it is built with, and what another gem's
build has to match to use it. Its two crates, how its libraries are linked,
and how the extension reaches Ruby are those of ferro-memchr
([`gems/memchr/docs/contributors/design.md`](../../../memchr/docs/contributors/design.md)).
Citations are to windows-core 0.62.2, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## What the library holds

`ext/ferro_windows_core_dylib` links windows-core, windows-result, and
windows-strings. windows-core re-exports the other two (`src/lib.rs`), and no
gem binds them: the only programs that contain them contain windows-core. So
a gem whose Rust uses windows-result or windows-strings takes them from this
library, as ferro-windows's library will, and rustc doesn't refuse its build
for two copies.

windows-link is in ferro-windows_link's library, so this library depends on
that gem's library crate and refers to it.

## The release

The gem binds windows-core 0.62.2, which isn't the latest release. windows,
at the release the Ferro gems' programs contain, depends on windows-core 0.62,
which Cargo treats as incompatible with each later 0.x release
([#603](https://github.com/setdef/Ferro/issues/603)).

## Systems

The programs that use windows-core do so on Windows alone, so the gem builds
there alone. It has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/windows_core.rb` defines the module and loads
nothing.

## windows-core's features

The library is built with `default`, which is `std`. `cargo tree -e
normal,no-proc-macro` for `x86_64-pc-windows-gnullvm` and
`aarch64-pc-windows-gnullvm` lists those two, and no other, for windows-core
in the programs of ferro-notify_rust, in each option set, and ferro-tao.
`std` turns on the `std` of windows-result and windows-strings. Cargo hashes
a crate's features into the names of its symbols, so a gem that uses the
library builds windows-core with these, and no feature is one an installer
can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).

## Where the library is found

A Windows DLL imports only what it refers to, so the extension refers to
`GUID::new` (`src/guid.rs:23`), which the library defines, and loading the
extension loads the library. Nothing in a DLL says where its imports are, so
`lib/ferro/windows_core.rb` adds the extension's folder to the DLL search
before it requires the extension, as ferro-memchr's Ruby does. Once the
library is loaded, Windows answers another extension's request for it with
that copy, by module name.

A Windows DLL can export at most 65,535 names, and this one exports 139, in
the build for x64 (`llvm-readobj --coff-exports`).

## A gem that uses ferro-windows_core

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-windows_core and without it. Such a gem uses ferro-rb_sys and
ferro-windows_link too, and does for each what their design documents list.
For windows-core it:

- holds `ferro_windows_core_dylib` at `ext/ferro_windows_core_dylib`, the path
  it has here, on every system, copied from the ferro-windows_core it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_windows_core_dylib` under
  `[target.'cfg(windows)'.dependencies]`, and refers to it in code under the
  same `cfg`;
- asks windows-core for no feature the library lacks;
- locks windows-core, windows-result, windows-strings, and windows-link at
  the versions this gem's `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-windows_core at its exact version, and requires
  `ferro/windows_core` before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-notify_rust and ferro-tao, whose programs use
windows-core, ship none either; a gem that does and comes to require this one
needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of windows-core yet, so
  `Ferro::WindowsCore::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
