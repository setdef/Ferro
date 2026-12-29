<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-icu_properties are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-icu_properties/vX.Y.Z`.

## [Unreleased]

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.1] - 2026-12-29

### Changed

- Requires ferro-std 0.1.1, ferro-rb_sys 0.1.1, ferro-bytes 0.1.1, ferro-magnus 0.1.1, ferro-stable_deref_trait 0.1.1, ferro-zerofrom 0.1.1, ferro-yoke 0.1.1, ferro-zerovec 0.1.1, ferro-tinystr 0.1.1, ferro-litemap 0.1.1, ferro-writeable 0.1.1, ferro-zerotrie 0.1.1, ferro-icu_locale_core 0.1.1, ferro-potential_utf 0.1.1, ferro-utf8_iter 0.1.1, ferro-icu_collections 0.1.1, ferro-icu_provider 0.1.1, and ferro-icu_properties_data 0.1.1, each at that exact version, where it required 0.1.0 of each. A precompiled gem installs with the precompiled gems of those versions, for the same system, which you download from their releases, as the README shows. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

## [0.1.0] - 2026-12-29

### Added

- `require "ferro/icu_properties"`, which loads icu_properties 2.4.0, ICU4X's Rust crate of Unicode character properties, as one shared library that the gem carries beside its extension. ferro-icu_properties loads the Ferro gems it runs on first, and requires each at one exact version: ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-stable_deref_trait, ferro-zerofrom, ferro-yoke, ferro-zerovec, ferro-tinystr, ferro-litemap, ferro-writeable, ferro-zerotrie, ferro-icu_locale_core, ferro-potential_utf, ferro-utf8_iter, ferro-icu_collections, ferro-icu_provider, and ferro-icu_properties_data. A Ferro gem whose Rust was built against that library by rustc 1.100.1, for the same target, runs on this copy of icu_properties once ferro-icu_properties is loaded. The gem doesn't bind any item of icu_properties yet.
- Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, as ferro-std does, and needs that target's standard library and llvm-mingw 20261202's clang.
- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with icu_properties's shared library beside each. Each installs with the precompiled gems of the gems it runs on, for the same system, of the versions it requires, which you download from their releases, as the README shows.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-icu_properties/v0.1.1...HEAD
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-icu_properties/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-icu_properties/v0.1.0
