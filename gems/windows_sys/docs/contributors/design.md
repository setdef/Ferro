<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-windows_sys

ferro-windows_sys binds windows-sys, the crate that declares the functions,
types, and constants of Windows' API, so that Ferro holds the crate once
([ADR 008](../../../../docs/contributors/adr/008.md), #648). The programs of
ferro-arboard and ferro-rfd use it, on Windows: arboard and rfd depend on it. This document holds what spans its files: which release it
binds, which features it is built with, why nothing loads the shared library,
and what another gem's build has to match to use it. Its two crates, how its
libraries are linked, and how the extension reaches Ruby are those of
ferro-memchr
([`gems/memchr/docs/contributors/design.md`](../../../memchr/docs/contributors/design.md)).
The library depends on the library crate of ferro-windows_link, which holds
windows-link. Citations are to windows-sys 0.61.2, rustc 1.100.1, and Cargo
1.100.1, the versions the gem builds with.

## The release

The gem binds windows-sys 0.61.2, which isn't the latest release. arboard and
rfd depend on windows-sys 0.61, which Cargo treats as incompatible with each later 0.x release
([#603](https://github.com/setdef/Ferro/issues/603)).

ferro-global_hotkey's program contains windows-sys 0.59, which is
incompatible with 0.61 too, so that copy stays inside ferro-global_hotkey.

## Systems

The programs that use windows-sys 0.61 do so on Windows alone, so the gem
builds there alone. It has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/windows_sys.rb` defines the module and loads
nothing.

## windows-sys's features

windows-sys has a feature for each module of Windows' API (`Cargo.toml`,
`[features]`). The library is built with the union of those that `cargo tree
-e normal,no-proc-macro` for `x86_64-pc-windows-gnullvm` and
`aarch64-pc-windows-gnullvm` lists for windows-sys 0.61.2 in the programs of
ferro-arboard and ferro-rfd, in every option set: `Win32`,
`Win32_Foundation`, `Win32_Graphics`, `Win32_Graphics_Gdi`, `Win32_Storage`,
`Win32_Storage_FileSystem`, `Win32_System`, `Win32_System_Com`,
`Win32_System_DataExchange`, `Win32_System_Memory`, `Win32_System_Ole`,
`Win32_UI`, `Win32_UI_Controls`, `Win32_UI_Shell`, `Win32_UI_Shell_Common`,
and `Win32_UI_WindowsAndMessaging`, and the crate's `default`, which is empty.
A program that comes to ask for another feature is a new release of this gem.
Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds windows-sys with these, and no feature is one an
installer can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).

## Where the library is found

windows-sys declares each function with `link!` (windows-link's macro), so the
function is imported from Windows' DLL by the crate that calls it, and its
types and constants are compiled into that crate too. The extension imports
nothing from the library, so nothing loads it, and
`lib/ferro/windows_sys.rb` adds no folder to the DLL search, as in
ferro-windows_link
([`gems/windows_link/docs/contributors/design.md`](../../../windows_link/docs/contributors/design.md),
"Where the library is found"). The gem carries the library beside the
extension all the same, as every gem that holds a library does.

A Windows DLL can export at most 65,535 names, and this one exports 3, in the
build for x64 (`llvm-readobj --coff-exports`): the symbol in which rustc
keeps a dylib's metadata, and `utf16_len` and `decode_utf8_char`
(`src/core/literals.rs`). Those two are `const fn`s that the crate's `w!`
macro calls as it compiles, hidden from the crate's documentation, so no
crate imports them as it runs.

## A gem that uses ferro-windows_sys

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-windows_sys and without it. Such a gem uses ferro-rb_sys and
ferro-windows_link too, and does for each what their design documents list.
For windows-sys it:

- holds `ferro_windows_sys_dylib` at `ext/ferro_windows_sys_dylib`, the path
  it has here, on every system, copied from the ferro-windows_sys it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_windows_sys_dylib` under
  `[target.'cfg(windows)'.dependencies]`, and refers to it in code under the
  same `cfg`;
- asks windows-sys for no feature the library lacks;
- locks windows-sys and windows-link at the versions this gem's `Cargo.lock`
  locks;
- builds with this gem's release profile; and
- requires ferro-windows_sys at its exact version, and requires
  `ferro/windows_sys` before its extension, on every system.

## Precompiled gems

The gem has none. ferro-arboard and ferro-rfd, whose programs use windows-sys
0.61, ship none either; a gem that does and comes to require this one needs
them first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of windows-sys yet, so `Ferro::WindowsSys::Native`
  is empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
