<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-windows

ferro-windows binds windows, the crate through which Rust calls Windows' API,
COM, and the Windows Runtime, so that a process holds one copy of it
([ADR 008](../../../../docs/contributors/adr/008.md), #648). The programs of
ferro-notify_rust and ferro-tao use it, on Windows: tao and
tauri-winrt-notification depend on it. This document holds what spans its
files: what the shared library holds, which release it binds, how Windows
finds it, which features it is built with, and what another gem's build has to
match to use it. Its two crates, how its libraries are linked, and how the
extension reaches Ruby are those of ferro-memchr
([`gems/memchr/docs/contributors/design.md`](../../../memchr/docs/contributors/design.md)).
Citations are to windows 0.62.2, rustc 1.100.1, and Cargo 1.100.1, the
versions the gem builds with.

## What the library holds

`ext/ferro_windows_dylib` links windows, windows-collections, windows-future,
windows-numerics, and windows-threading. No gem binds the last four: the only
programs that contain them contain windows. A gem whose Rust uses one of them
takes it from this library, and rustc doesn't refuse its build for two copies.

windows-core, windows-result, and windows-strings are in ferro-windows_core's
library, and windows-link in ferro-windows_link's, so this library depends on
those gems' library crates and refers to them.

## The release

The gem binds windows 0.62.2, which isn't the latest release. tao and
tauri-winrt-notification depend on windows 0.62, which Cargo treats as
incompatible with each later 0.x release
([#603](https://github.com/setdef/Ferro/issues/603)).

## Systems

The programs that use windows do so on Windows alone, so the gem builds there
alone. It has the shape
[`repository.md`](../../../../docs/contributors/design/repository.md), "A
crate that only some systems use", describes: elsewhere `extconf.rb` writes
no Makefile, and `lib/ferro/windows.rb` defines the module and loads nothing.

## windows's features

windows has a feature for each namespace of the APIs it calls (`Cargo.toml`,
`[features]`). The library is built with the union of those that `cargo tree
-e normal,no-proc-macro` for `x86_64-pc-windows-gnullvm` and
`aarch64-pc-windows-gnullvm` lists for windows in the programs of
ferro-notify_rust, in each option set, and ferro-tao: `default`, which is
`std`, and `Data`, `Data_Xml`, `Data_Xml_Dom`, `Foundation`,
`Foundation_Collections`, `UI`, `UI_Notifications`, `Win32`, `Win32_Devices`,
`Win32_Devices_HumanInterfaceDevice`, `Win32_Foundation`,
`Win32_Globalization`, `Win32_Graphics`, `Win32_Graphics_Dwm`,
`Win32_Graphics_Gdi`, `Win32_System`, `Win32_System_Com`,
`Win32_System_Com_StructuredStorage`, `Win32_System_DataExchange`,
`Win32_System_Diagnostics`, `Win32_System_Diagnostics_Debug`,
`Win32_System_LibraryLoader`, `Win32_System_Memory`, `Win32_System_Ole`,
`Win32_System_Registry`, `Win32_System_SystemInformation`,
`Win32_System_SystemServices`, `Win32_System_Threading`,
`Win32_System_WindowsProgramming`, `Win32_UI`, `Win32_UI_Accessibility`,
`Win32_UI_Controls`, `Win32_UI_HiDpi`, `Win32_UI_Input`,
`Win32_UI_Input_Ime`, `Win32_UI_Input_KeyboardAndMouse`,
`Win32_UI_Input_Pointer`, `Win32_UI_Input_Touch`, `Win32_UI_Shell`,
`Win32_UI_TextServices`, and `Win32_UI_WindowsAndMessaging`. A program that
comes to ask for another feature is a new release of this gem.

Cargo hashes a crate's features into the names of its symbols, so a gem that
uses the library builds windows with these, and no feature is one an installer
can choose
([`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)).

## Where the library is found

A Windows DLL imports only what it refers to, so the extension refers to
`XmlDocument::new` (`src/Windows/Data/Xml/Dom/mod.rs`), which the library
defines, and loading the extension loads the library. Nothing in a DLL says
where its imports are, so `lib/ferro/windows.rb` adds the extension's folder
to the DLL search before it requires the extension, as ferro-memchr's Ruby
does. Once the library is loaded, Windows answers another extension's request
for it with that copy, by module name.

A Windows DLL can export at most 65,535 names, and this one exports 5,788,
in the build for x64 (`llvm-readobj --coff-exports`). A feature the programs
come to ask for adds to that number.

## A gem that uses ferro-windows

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it on every system, and loads it with
ferro-windows and without it. Such a gem uses ferro-rb_sys,
ferro-windows_link, and ferro-windows_core too, and does for each what their
design documents list. For windows it:

- holds `ferro_windows_dylib` at `ext/ferro_windows_dylib`, the path it has
  here, on every system, copied from the ferro-windows it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_windows_dylib` under
  `[target.'cfg(windows)'.dependencies]`, and refers to it in code under the
  same `cfg`;
- asks windows for no feature the library lacks;
- locks windows, the crates the library holds with it, and those of
  ferro-windows_core's and ferro-windows_link's libraries at the versions this
  gem's `Cargo.lock` locks;
- builds with this gem's release profile; and
- requires ferro-windows at its exact version, and requires `ferro/windows`
  before its extension, on every system.

A type magnus wraps in the library would add symbols whose names hold the
library crate's path
([`gems/percent_encoding/docs/contributors/design.md`](../../../percent_encoding/docs/contributors/design.md),
"Wrapped types"), so a gem holds the crate at the path it has here, and
wrapping a type in the library leaves that path as it is.

## Precompiled gems

The gem has none. ferro-notify_rust and ferro-tao, whose programs use windows,
ship none either; a gem that does and comes to require this one needs them
first
([`repository.md`](../../../../docs/contributors/design/repository.md),
"Precompiled gems").

## What it doesn't do

- It doesn't bind any item of windows yet, so `Ferro::Windows::Native` is
  empty.
- Its extension doesn't mark itself Ractor-safe, since it defines no methods.
- Nothing in it lists the gems that use it, or checks at another gem's
  install that its build matches the library's.
