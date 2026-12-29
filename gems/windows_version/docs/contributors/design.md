<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-windows_version

ferro-windows_version binds windows-version, the crate that reads which
version of Windows is running, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #648). tao and
tauri-winrt-notification use it, in the programs of ferro-tao and
ferro-notify_rust, on Windows. This document holds what spans its files: which
release it binds, how Windows finds the shared library, which features it is
built with, and what another gem's build has to match to use it. Its two
crates, how its libraries are linked, and how the extension reaches Ruby are
those of ferro-memchr
([`gems/memchr/docs/contributors/design.md`](../../../memchr/docs/contributors/design.md)).
The library depends on the library crate of ferro-windows_link, which holds
windows-link. Citations are to windows-version 0.1.7, rustc 1.100.1, and
Cargo 1.100.1, the versions the gem builds with.

## The release

The gem binds windows-version 0.1.7, which isn't the latest release. tao and
tauri-winrt-notification depend on windows-version 0.1, which Cargo treats as
incompatible with each later 0.x release
([#603](https://github.com/setdef/Ferro/issues/603)).

## Systems

The programs that use windows-version do so on Windows alone, so the gem
builds there alone. It has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/windows_version.rb` defines the module and loads
nothing.

## windows-version's features

windows-version has no Cargo features (`Cargo.toml`), so there is none to
build in, drop, or offer. `cargo tree -e normal,no-proc-macro` for
`x86_64-pc-windows-gnullvm` and `aarch64-pc-windows-gnullvm` lists none for it
in the programs of ferro-notify_rust, in each option set, and ferro-tao.

## Where the library is found

A Windows DLL imports only what it refers to, so the extension refers to
`OsVersion::current` (`src/lib.rs:38`), which the library defines, and loading
the extension loads the library. Nothing in a DLL says where its imports are,
so `lib/ferro/windows_version.rb` adds the extension's folder to the DLL
search before it requires the extension, as ferro-memchr's Ruby does. Once the
library is loaded, Windows answers another extension's request for it with
that copy, by module name.

A Windows DLL can export at most 65,535 names, and this one exports 4,
in the build for x64 (`llvm-readobj --coff-exports`).

## A gem that uses ferro-windows_version

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-windows_version and without it. Such a gem uses ferro-rb_sys and
ferro-windows_link too, and does for each what their design documents list.
For windows-version it:

- holds `ferro_windows_version_dylib` at `ext/ferro_windows_version_dylib`, the
  path it has here, on every system, copied from the ferro-windows_version it
  requires with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_windows_version_dylib` under
  `[target.'cfg(windows)'.dependencies]`, and refers to it in code under the
  same `cfg`;
- locks windows-version and windows-link at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-windows_version at its exact version, and requires
  `ferro/windows_version` before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-notify_rust and ferro-tao, whose programs use
windows-version, ship none either; a gem that does and comes to require this
one needs them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of windows-version yet, so
  `Ferro::WindowsVersion::Native` is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
