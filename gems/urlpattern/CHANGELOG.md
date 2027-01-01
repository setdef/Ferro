<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to ferro-urlpattern are recorded here. The format
follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the
gem follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html) for
its own API. Releases are tagged `ferro-urlpattern/vX.Y.Z`.

## [Unreleased]

## [0.4.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. It still requires one exact version of ferro-percent_encoding, ferro-form_urlencoded, ferro-idna, and ferro-url, which have a Ruby API. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.4.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`.

## [0.3.3] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/urlpattern"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.3.2] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-urlpattern from RubyGems.org. With 0.3.1, `gem install` stopped with "ferro-urlpattern requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.3.1 requires. Install this release or a later one.

## [0.3.1] - 2026-12-30

### Added

- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with urlpattern's shared library beside each. Each installs with the precompiled gems of the gems it requires, for the same system, of the versions it requires.

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. Those gems include ferro-serde and ferro-serde_core, which 0.3.0 doesn't require: urlpattern takes serde and serde_core from their libraries, so a process holds one copy of each, where the gem's library held its own. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.3.0] - 2026-12-29

### Changed

- **Breaking:** Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, ferro-magnus 0.1.0, ferro-smallvec 0.1.0, ferro-stable_deref_trait 0.1.0, ferro-zerofrom 0.1.0, ferro-yoke 0.1.0, ferro-zerovec 0.1.0, ferro-tinystr 0.1.0, ferro-litemap 0.1.0, ferro-writeable 0.1.0, ferro-zerotrie 0.1.0, ferro-icu_locale_core 0.1.0, ferro-potential_utf 0.1.0, ferro-utf8_iter 0.1.0, ferro-icu_collections 0.1.0, ferro-icu_provider 0.1.0, ferro-icu_properties_data 0.1.0, ferro-icu_properties 0.1.0, ferro-percent_encoding 0.1.0, ferro-form_urlencoded 0.1.0, ferro-idna 0.6.0, ferro-memchr 0.1.0, ferro-regex 0.1.0, and ferro-url 0.18.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses: Rust's standard library, rb-sys, bytes, magnus, url, regex, memchr, and the crates below them. urlpattern itself is a shared library that the gem carries beside its extension.
- **Breaking:** Installing from source needs rustc 1.100.1, and stops with an error, before it builds anything, for any other rustc. On Windows x64 it also needs the standard library of Rust's `x86_64-pc-windows-gnullvm` target and llvm-mingw 20261202's clang.
- **Breaking:** Installing with Bundler takes one `git` block that lists ferro-urlpattern and the gems it runs on, as the README shows, where it took a `gem` line each for ferro-urlpattern and ferro-url.
- **Breaking:** `UrlPattern.new` and `#with` take only the eight components, and raise `ArgumentError` for a `native:` keyword, as for any unknown keyword. It was a hidden keyword that accepted any object as the pattern's compiled value, so a pattern could match by components other than its own.
- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

### Fixed

- `rbs -r ferro-urlpattern validate` loads the gem's signatures, with those of ferro-url, whose types they name, where it stopped with `RBS::NoTypeFoundError`.
- `Error::Parser` and its message hold the text the crate prints for a character that Rust's `Debug` writes as an escape. A found token of `"b\nc"` was `"b\\nc"`, a backslash and an `n`, in the payload and in the message, and a tab, a carriage return, a NUL, and a character such as a combining mark were wrong the same way.
- `UrlPatternComponentResult#groups` holds the keys the crate's result holds. A pattern made with `with` from a component whose `group_name_list` names more groups than the matcher captures answered `nil` for each extra name, and the crate's result has no such key.
- `RegexSyntax::Rust.dup`, `.clone`, and a `Marshal` round trip answer the constant itself, as the crate's `Copy` for `RegexSyntax` has it. Each was a distinct, unfrozen value that was not `==` to the original.

## [0.2.0] - 2026-12-12

### Added

- `Ferro::Urlpattern::RegExp`, the crate's `RegExp` trait for regex's `Regex`, which a `String` stands for, as a refinement of `String`. After `using Ferro::Urlpattern::RegExp`, `String.syntax` answers `RegexSyntax::Rust`, `String.parse(pattern, flags, force_eval)` answers the pattern of the `Regex` it compiles, or raises `Ferro::Urlpattern::Error` where the regex crate refuses it, and a String, such as a component's `regexp`, answers `matches(text)` and `pattern_string`, which raise `ArgumentError` for a String the regex crate cannot compile. Outside the `using`, String is unchanged.
- std's `Error` on `Error` and every variant: `source` answers `nil`, and `description` answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.

### Changed

- **Breaking:** `UrlPattern.parse` takes `options` as a required argument, as the crate's `UrlPattern::parse` does, and raises `ArgumentError` without it; it defaulted `options` to `UrlPatternOptions.default`. Pass `UrlPatternOptions.default` for the options it defaulted to.

## [0.1.0] - 2026-12-11

### Added

- `Ferro::Urlpattern`, binding urlpattern 0.6.0: `UrlPattern.parse`, `#test`, `#exec`, and `#has_regexp_groups`; `UrlPatternInit` with `parse_constructor_string`; `UrlPatternOptions`; `RegexSyntax`; `UrlPatternMatchInput`; `UrlPatternResult` and `UrlPatternComponentResult`; `Component`, `Matcher`, and `InnerMatcher`; and the `Error` classes, one for each variant of the crate's `Error`. A URL is a `Ferro::Url::Url` from ferro-url, which the gem depends on.
- The crate's `parser` module: `FULL_WILDCARD_REGEXP_VALUE`, `PartType` and `PartModifier`, whose values refuse `dup`, `clone`, and `Marshal.dump` with `TypeError`, as the crate lets no one copy them, `PartModifier#to_s`, `Part`, `parse_pattern_string`, and `Options` with `default`, `hostname`, `pathname`, `escape_regexp_string`, and `generate_segment_wildcard_regexp`. The crate panics when `escape_regexp_string` takes text that is not ASCII, or when a delimiter that is not ASCII reaches `escape_regexp_string` through `generate_segment_wildcard_regexp` or `parse_pattern_string`; those raise `ArgumentError` with the assertion's text, `assertion failed: input.is_ascii()`, instead.
- A frozen `UrlPattern` that `String` or `Quirks::EcmaRegexp` compiled can be shared with another Ractor: `Ractor.make_shareable(pattern)`, then `Ractor.new(pattern)`. Ruby refuses a pattern of a class of your own with `Ractor::Error`.
- Any panic inside urlpattern raises `Ferro::Urlpattern::Error` instead of ending the process.
- `Quirks::EcmaRegexp`, the crate's regular expression type for an ECMAScript engine, with `syntax`, `parse`, `matches`, and `pattern_string`. `UrlPattern.parse` takes the regular expression type as `regexp:`, `String` (for regex's `Regex`, the default) or `Quirks::EcmaRegexp`, and a component's `regexp` is an instance of that type; `UrlPattern.new` and `with` take the type from the components.
- A class of your own as the regular expression type, as the crate's `RegExp` trait lets a Rust caller implement one: any class that answers `syntax` and `parse`, whose instances answer `matches` and `pattern_string`. Its `parse` raises `Ferro::Urlpattern::Error` for the crate's `Err(())`, and any other exception from these methods propagates as itself.
- `UrlPatternInit.parse_constructor_string` takes the regular expression type as its first argument, and its base URL, `nil` for none, as a required third argument, as the crate's function does.
- `Matcher#matches`, the crate's `Matcher::matches`: the captures of an input, `nil` where it does not match, for a `Literal`, a `SingleCapture`, and a `RegExp` that holds a `String`, a `Quirks::EcmaRegexp`, or an object of your own class.
- From the crate's `quirks` module, which a browser or a JavaScript runtime uses around the crate: `Quirks::UrlPatternInit`, a pattern dictionary whose base URL is text; `Quirks::StringOrInit`, a pattern string or such a dictionary; and `Quirks.process_construct_pattern_input`, which turns either, and a base URL as text, into a `UrlPatternInit`. It raises `Error::BaseUrlWithInit` for a dictionary given with a separate base URL, and `Error::Url` for a base URL that is no URL. `Quirks.process_match_input` turns the same kinds of input into a `UrlPatternMatchInput`, answering `nil` where the URL or its base is no URL, and `Quirks.parse_match_input` cuts a match input into a `Quirks::MatchInput`, the eight texts a pattern matches. `Quirks::UrlPatternComponent`, `Quirks::Matcher`, and `Quirks::InnerMatcher` hold a component, a matcher, and an inner matcher with the regular expression as text, and each one's `from` converts a `Component`, `Matcher`, or `InnerMatcher` of any regular expression type. `Quirks::Error` and `Quirks::Component` name `Error` and `Component`, as the crate re-exports them. `Quirks.parse_pattern` parses an init into a `Quirks::UrlPattern`, each component as text with whether the pattern has a regexp group, and `Quirks.parse_pattern_as_lib` into a `UrlPattern`; each takes the regular expression type as its first argument.
- `debug` on `UrlPatternOptions`, `UrlPatternInit`, `UrlPatternMatchInput`, `UrlPatternResult`, `UrlPatternComponentResult`, `RegexSyntax`, each variant of `Error`, the `parser` module's `Options`, `PartType`, `PartModifier`, and `Part`, `Component`, `Matcher`, each `InnerMatcher` variant, `UrlPattern`, and the `quirks` module's `Quirks::UrlPatternInit`, `Quirks::StringOrInit`, `Quirks::MatchInput`, `Quirks::UrlPatternComponent`, `Quirks::Matcher`, `Quirks::InnerMatcher`, and `Quirks::UrlPattern`, answering urlpattern's `Debug` text as Rust formats it. A component result's groups are in a Rust `HashMap`, so with more than one the text shows them in an order that can differ from one call to the next. The crate derives `Debug` for `Component`, `Matcher`, `InnerMatcher`, and `UrlPattern` only where the regular expression type has it, as `regex::Regex` does and `Quirks::EcmaRegexp` and a class of your own do not, so for a value that holds one of those, `respond_to?(:debug)` answers `false` and `debug` raises `NoMethodError`.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-urlpattern/v0.4.1...HEAD
[0.4.1]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.4.1
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.4.0
[0.3.3]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.3.3
[0.3.2]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.3.2
[0.3.1]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.3.1
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.3.0
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-urlpattern/v0.1.0
