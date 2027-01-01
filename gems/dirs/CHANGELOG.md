<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-dirs are recorded here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the gem
follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for its
own API. Releases are tagged `ferro-dirs/vX.Y.Z`.

## [Unreleased]

## [0.2.4] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.2.3] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.2.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/dirs"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.2.1] - 2026-12-30

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.2.0] - 2026-12-29

### Added

- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). A precompiled gem carries `LICENSE-DEPENDENCIES.md`, which lists every crate in its extension with its license and copyright notices, among them option-ext 0.2.0, which is under the MPL-2.0. Each installs with the precompiled gems of the gems it runs on, for the same system, of the versions it requires, which you download from their releases, as the README shows. Other Rubies and systems install from source.

### Changed

- **Breaking:** Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, ferro-magnus 0.1.0, and ferro-libc 0.1.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses: Rust's standard library, rb-sys, bytes, magnus, and libc. So installing with Bundler takes one `git` block that lists ferro-dirs and these five gems, as the README shows.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.88 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- Installing the gem with Bundler from its git repository needs `submodules: true`, as the README's Gemfile lines show, since Bundler builds ferro-magnus against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

## [0.1.0] - 2026-12-11

### Added

- `Ferro::Dirs`, binding dirs 7.0.0: `home_dir`, `cache_dir`, `config_dir`, `config_local_dir`, `data_dir`, `data_local_dir`, `executable_dir`, `preference_dir`, `runtime_dir`, `state_dir`, `audio_dir`, `desktop_dir`, `document_dir`, `download_dir`, `font_dir`, `picture_dir`, `public_dir`, `template_dir`, and `video_dir`, each answering the folder as a new String, or `nil` where the system has none. On Linux and macOS a path's bytes are kept in the filesystem encoding; on Windows a path is UTF-8. Any Ractor may call them.
- On Linux, a line of `user-dirs.dirs` that dirs would crash on, a name of exactly `XDG_DIR` or a value of one double quote, raises `RangeError` with Rust's text, and any other panic inside dirs raises `RuntimeError` with the message `dirs panicked: ` and Rust's text, instead of ending the process.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-dirs/v0.2.4...HEAD
[0.2.4]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.2.4
[0.2.3]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.2.3
[0.2.2]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.2.2
[0.2.1]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.2.1
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.1.0
