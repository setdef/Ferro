<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.7.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.7.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`.

## [0.6.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/idna"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.6.1] - 2026-12-30

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.6.0] - 2026-12-29

### Added

- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with idna's shared library beside each. Each installs with the precompiled gems of the twenty gems it runs on, for the same system, of the versions it requires, which you download from their releases, as the README shows.

### Changed

- Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, ferro-magnus 0.1.0, ferro-smallvec 0.1.0, ferro-stable_deref_trait 0.1.0, ferro-zerofrom 0.1.0, ferro-yoke 0.1.0, ferro-zerovec 0.1.0, ferro-tinystr 0.1.0, ferro-litemap 0.1.0, ferro-writeable 0.1.0, ferro-zerotrie 0.1.0, ferro-icu_locale_core 0.1.0, ferro-potential_utf 0.1.0, ferro-utf8_iter 0.1.0, ferro-icu_collections 0.1.0, ferro-icu_provider 0.1.0, ferro-icu_properties_data 0.1.0, and ferro-icu_properties 0.1.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses: Rust's standard library, rb-sys, bytes, magnus, and the crates below idna that ICU4X's crates and idna share. Installing with Bundler takes one `git` block that lists ferro-idna and these twenty gems, as the README shows.
- ferro-idna carries idna, with the crates only idna uses, as a shared library beside its extension, and its deny lists are values of that library's type, so another Ferro gem whose Rust is built against the library takes and makes them as idna's `AsciiDenyList`.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.88 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.
- **Breaking:** `Idna#to_ascii` and `Idna#to_unicode` append to a binary `out` with `<<`, as they do to any other `out` and as `Uts46::Uts46#process` does to a String sink, where they appended its bytes as they were. A binary `out` that holds only ASCII becomes UTF-8 when the text appended is not ASCII, where it stayed binary.

### Fixed

- On Windows with Ruby 4.0, where String lengths are 32 bits, `Idna#to_ascii` and `Idna#to_unicode` with an `out`, and `Uts46::Uts46#process` with a String sink, append output that makes the String exactly `2**31 - 1` bytes, the longest there, where they raised `ArgumentError`, "string sizes too big". Output that would make it `2**31` bytes or more still raises it.
- `Uts46::Uts46#process` with a String sink of `2**31` bytes or more no longer runs a garbage collection for each piece that idna writes to it, which 0.5.0 did on a Ruby with 64-bit String lengths.

## [0.5.0] - 2026-12-11

### Added

- `Uts46::ProcessingError.from`, the crate's `From<fmt::Error> for ProcessingError`: it takes any `StandardError`, which stands for `fmt::Error`, and answers a new `Uts46::ProcessingError::SinkError`, whichever class receives it. Anything but a `StandardError` raises `TypeError`.

### Changed

- **Breaking:** `Uts46::Uts46#process` gives each sink each piece of output as idna writes it, in the middle of idna's work, as idna gives a Rust writer, where it gave the sinks the output once idna had returned. The `output_as_unicode` callable sees each sink as idna has filled it so far. A sink whose `write` raises stops idna at that write, so the callable is asked about no later label. An exception from the callable stops idna at its next write, and the sinks keep what idna wrote before it. A String sink that Ruby refuses an append to keeps the pieces before the refused one, where it kept what it held.

### Fixed

- On Windows with Ruby 4.0, where String lengths are 32 bits, `Uts46::Uts46#process` with a String sink, and `Idna#to_ascii` and `Idna#to_unicode` with an `out`, raise `ArgumentError`, "string sizes too big", for output that would make the String `2**31 - 1` bytes or more, as Ruby does for a longer String that shares nothing. Each ended the process, an empty `out` given a domain of `2**31 - 1` bytes included.

## [0.4.4] - 2026-12-06

### Added

- std's `Error` on `Errors`: `source`, which answers `nil`, and `description`, which answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.

## [0.4.3] - 2026-12-05

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.4.2] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.4.1] - 2026-12-01

## [0.4.0] - 2026-12-01

### Added

- `to_i` on `Hyphens`, `DnsLength`, `ErrorPolicy`, `ProcessingSuccess`, and each variant of `ProcessingError`, the integer a Rust caller reads with `as`.
- **Breaking:** `Uts46#process` takes, for each sink, any object that answers `write` as well as a String, and gives it each piece idna wrote; an exception its `write` raises is raised as `ProcessingError::SinkError`, with the exception as its `cause`. The `TypeError` for any other sink is worded `wrong argument type X (expected String or an object that answers write)`, where it said `no implicit conversion of X into String`; code that matched the old message raises or answers differently.

### Changed

- **Breaking:** the label and the TLD that `to_user_interface` and `process` give the `output_as_unicode` block or callable are Arrays of one-character Strings, as `Punycode.decode` answers and `Punycode.encode` takes, where they were Strings; code that read them as text uses `label.join`.

### Fixed

- **Breaking:** `Idna#to_ascii` and `Idna#to_unicode` append to `out` and leave its encoding as it was, where they replaced its contents and made it UTF-8; a binary `out` stays binary, and an `out` that holds non-ASCII text in another encoding raises `Encoding::CompatibilityError` for non-ASCII output.

## [0.3.1] - 2026-12-01

## [0.3.0] - 2026-11-30

### Fixed

- **Breaking:** `dup` and `clone` of a `Uts46` and of the deprecated `Idna` raise `TypeError`, since the crate lets Rust code copy neither, where they answered an unfrozen copy.
- **Breaking:** a Marshal copy of a `Hyphens`, `DnsLength`, `ErrorPolicy`, or `ProcessingSuccess` value loads as its constant, through the new `_dump` and `_load`, where it was a second, unfrozen instance that was not `==` to the constant; code that compared such a copy gets a different answer.
- **Breaking:** a `TypeError` for a wrong argument spells `nil`, `true`, and `false` by value, as Ruby's `TypeError`s do (`no implicit conversion of nil into String`), where `domain_to_ascii_cow`, `domain_to_ascii_from_cow`, the `Uts46` methods, and `Idna` worded them `NilClass`, `TrueClass`, and `FalseClass`; code that matched the old message raises or answers differently.

## [0.2.1] - 2026-11-29

### Added

- `Errors.default`, idna's `Default` for `Errors`; `Errors.new` stays, as Ruby's exception constructor.

### Fixed

- The RBS type of `output_as_unicode` accepts any object that answers `call`, as the method does, so a `Method` or an instance of a class with `call` passes Steep.

### Changed

- `dup` and `clone` of a `Config` answer the `Config` itself, as for idna's other `Copy` values, so a copy stays frozen and Ractor-shareable.

## [0.2.0] - 2026-11-29

### Added

- idna's deprecated `Config` and `Idna`, marked deprecated as Ruby marks a deprecated constant, so naming either warns when `Warning[:deprecated]` is on. They are idna's only way to ask for transitional processing.

## [0.1.0] - 2026-11-29

### Added

- `debug` on `Errors`, `Uts46::ProcessingSuccess` variants, and `Uts46::ProcessingError` variants, answering idna's `Debug` text as Rust formats it.
- `Ferro::Idna::Error`, raised for a panic inside idna.

### Changed

- **Breaking:** `inspect` on `Hyphens`, `DnsLength`, `ErrorPolicy`, and `ProcessingSuccess` values is Ruby's default, naming the class, instead of the constant path.
- **Breaking:** A panic inside idna raises `Error` ("idna panicked: ..."), not `Errors`, which is raised only for what idna returns.
- `dup` and `clone` on `Hyphens`, `DnsLength`, `ErrorPolicy`, `ProcessingSuccess`, and `AsciiDenyList` values answer the value itself, as for idna's `Copy` types, so a copy stays frozen and equal to its original.
- `Uts46::ProcessingError#==` compares variants, as idna's `PartialEq` does, so two raised `ValidityError`s are equal whatever their backtraces.

### Removed

- **Breaking:** The deprecated `Config` and `Idna`, which idna marks `#[deprecated]`.

### Fixed

- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.

## [0.1.0.pre.1] - 2026-10-27

### Added

- `Ferro::Idna` binding idna 1.1.0: `domain_to_ascii_cow`, `domain_to_ascii_from_cow`, `domain_to_ascii`, `domain_to_ascii_strict`, and `domain_to_unicode`, which returns its text beside an unraised `Errors`.
- `Uts46::Uts46` with `to_ascii`, `to_unicode`, `to_user_interface`, and `process`, whose sinks are Strings; `Uts46.verify_dns_length`; `Uts46::AsciiDenyList` (also `Idna::AsciiDenyList`) with `EMPTY`, `STD3`, and `URL`; and `Hyphens`, `DnsLength`, `ErrorPolicy`, and `ProcessingSuccess` constants.
- `Punycode` with `decode_to_string`, `decode`, `encode_str`, and `encode`.
- The deprecated `Config` and `Idna`, warning as deprecated constants.
- `Errors` and `Uts46::ProcessingError` with a subclass per variant. A panic inside idna raises `Errors` instead of ending the process, and the inputs idna panics on raise `ArgumentError` with idna's message.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-idna/v0.7.1...HEAD
[0.7.1]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.7.1
[0.7.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.7.0
[0.6.2]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.6.2
[0.6.1]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.6.1
[0.6.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.6.0
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.5.0
[0.4.4]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.4.4
[0.4.3]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.4.3
[0.4.2]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.4.2
[0.4.1]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.4.1
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.4.0
[0.3.1]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.3.1
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.3.0
[0.2.1]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.2.1
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.1.0
[0.1.0.pre.1]: https://github.com/setdef/Ferro/releases/tag/ferro-idna/v0.1.0.pre.1
