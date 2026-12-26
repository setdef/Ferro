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

### Added

- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0). A precompiled gem carries `LICENSE-DEPENDENCIES.md`, which lists every crate in its extension with its license and copyright notices, among them option-ext 0.2.0, which is under the MPL-2.0. Other Rubies and systems install the source gem, as before.

### Changed

- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

## [0.1.0] - 2026-12-11

### Added

- `Ferro::Dirs`, binding dirs 7.0.0: `home_dir`, `cache_dir`, `config_dir`, `config_local_dir`, `data_dir`, `data_local_dir`, `executable_dir`, `preference_dir`, `runtime_dir`, `state_dir`, `audio_dir`, `desktop_dir`, `document_dir`, `download_dir`, `font_dir`, `picture_dir`, `public_dir`, `template_dir`, and `video_dir`, each answering the folder as a new String, or `nil` where the system has none. On Linux and macOS a path's bytes are kept in the filesystem encoding; on Windows a path is UTF-8. Any Ractor may call them.
- On Linux, a line of `user-dirs.dirs` that dirs would crash on, a name of exactly `XDG_DIR` or a value of one double quote, raises `RangeError` with Rust's text, and any other panic inside dirs raises `RuntimeError` with the message `dirs panicked: ` and Rust's text, instead of ending the process.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-dirs/v0.1.0...HEAD
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-dirs/v0.1.0
