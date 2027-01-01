<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Version 0.2.0 was never tagged, so its link goes to its release commit.

## [Unreleased]

## [0.20.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. It still requires one exact version of ferro-percent_encoding, ferro-form_urlencoded, and ferro-idna, which have a Ruby API. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.20.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`. A copy for another Ractor may abort the process instead, which skips every `ensure`.

## [0.19.1] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/url"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.19.0] - 2026-12-30

### Added

- After `using Ferro::Url::FormUrlencoded::Target`, a String answers `as_mut_string` and `finish`.

### Changed

- **Breaking:** The iterator that `Url#query_pairs.into_owned` answers is one iterator, which `next` and a walk both move, so a walk yields the pairs that remain, and a second `to_a` answers `[]`. A frozen one raises `FrozenError` from a walk, where the walk yielded the pairs.
- **Breaking:** A frozen `Serializer`, one from `Url#query_pairs_mut` included, raises `FrozenError` from each method that writes, where it wrote to its target. A finished one, or one whose block has ended, raises `FrozenError` too, where it raised `IOError`, and so does `encoding_override` of a frozen one given what it can't call, where it raised `TypeError`.
- **Breaking:** A call of such a `Serializer` from code that one of its calls runs, such as an encoding override, raises `RuntimeError`, or `ThreadError` from a Fiber that the code starts. A trap handler that interrupts a call on its own thread runs such code, so a call there raises `RuntimeError`. Another thread's call waits, and raises `ThreadError` in a trap handler.
- **Breaking:** A frozen `FormUrlencoded.byte_serialize` iterator raises `FrozenError` from `next`, from a `peek` that would take a slice, and from a walk, at its end too, where it raised `StopIteration` or answered `[]`.
- **Breaking:** A `BasicObject` that lacks what a parameter of a `Serializer` asks for raises `TypeError`, where it raised `NoMethodError`.
- **Breaking:** A proxy that has `method_missing` and neither `respond_to?` nor `respond_to_missing?` raises `TypeError` as an encoding override, as a target that lends its String, as an Enumerable, or as the String that an override or a target's `as_mut_string` answers, for a `Serializer` and for the pairs of `Url.parse_with_params`, since it doesn't say that it responds. It was taken.
- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- `next` and `peek` of a frozen `Url#query_pairs` iterator raise `FrozenError` without moving it, where a pair was lost. Its copies, walks, and `into_owned` yield Strings of their own, where they shared the ones `peek` had answered. Threads that share one and call `next` each get pairs no other gets.
- `next` of what `Url#query_pairs.into_owned` answers works from a second thread, where it raised `FiberError`, and threads that share it and call `next` each get pairs of their own.
- Threads that share a `FormUrlencoded.byte_serialize` iterator and call `next`, or walk it, each get slices of their own, where two could get the same one.
- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.18.0] - 2026-12-29

### Changed

- **Breaking:** Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, ferro-magnus 0.1.0, ferro-smallvec 0.1.0, ferro-stable_deref_trait 0.1.0, ferro-zerofrom 0.1.0, ferro-yoke 0.1.0, ferro-zerovec 0.1.0, ferro-tinystr 0.1.0, ferro-litemap 0.1.0, ferro-writeable 0.1.0, ferro-zerotrie 0.1.0, ferro-icu_locale_core 0.1.0, ferro-potential_utf 0.1.0, ferro-utf8_iter 0.1.0, ferro-icu_collections 0.1.0, ferro-icu_provider 0.1.0, ferro-icu_properties_data 0.1.0, ferro-icu_properties 0.1.0, ferro-percent_encoding 0.1.0, ferro-form_urlencoded 0.1.0, and ferro-idna 0.6.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses: Rust's standard library, rb-sys, bytes, magnus, and the crates below url, idna and form_urlencoded among them. So installing with Bundler takes one `git` block that lists ferro-url and these twenty-three gems, a precompiled install takes twenty-four gem files, and `require "ferro/url"` also loads ferro-idna, as the README shows.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.91 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- **Breaking:** `Ferro::Url::FormUrlencoded` is ferro-form_urlencoded's `Ferro::FormUrlencoded`, as url re-exports form_urlencoded, so ferro-url's classes there are that gem's. A value's class name, `inspect`, and the messages that hold them say `Ferro::FormUrlencoded::Parse` where they said `Ferro::Url::FormUrlencoded::Parse`, and code that reopens `module Ferro::Url::FormUrlencoded` adds to ferro-form_urlencoded's module. A panic of the form_urlencoded crate inside it raises `RuntimeError`, as `form_urlencoded panicked: ...`, where it raised `Ferro::Url::Error`, and the reference for these classes is ferro-form_urlencoded's.
- ferro-url carries url as a shared library beside its extension, and its `Url`s and `OpaqueOrigin`s are values of that library's types, so another Ferro gem whose Rust is built against the library takes and makes them as url's.
- **Breaking:** each precompiled gem holds its Ruby 4.1 extension compiled for Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), where it held one for Ruby 4.1.0-preview1 on Linux and macOS and, on Windows, one for Fledge's build of Ruby's master of 2026-12-08 (commit fa7fcd4952). RubyGems offers each precompiled gem to Ruby 4.0 and 4.1, where it offered it to no Ruby from 4.1.0 on. On a prerelease of Ruby 4.1.0 or a build of Ruby's master, `require` raises `LoadError`, which says to install from source with Bundler, as "Installation" in the README shows. On Windows, the extension passes String and Array lengths as 64-bit numbers, so use it only on Outfit's build: a Ruby 4.1 that takes 32-bit lengths, such as one compiled with GCC from Ruby's source, loads it and then reads wrong lengths.
- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

### Fixed

- On a Ruby whose ABI a precompiled gem lacks an extension for, the `LoadError` that `require` raises says to install from source with Bundler, and gives the address of the README that shows how. It said to run `gem install ferro-url --platform ruby` or to add `force_ruby_platform: true` to the Gemfile. The gem is not on RubyGems.org, so that `gem install` doesn't find it.
- `rbs -r ferro-url validate` loads the gem's signatures, where it stopped with `RBS::NoTypeFoundError` unless you added `-r ipaddr -r socket`.
- On Windows with Ruby 4.0, a `FormUrlencoded::Serializer` appends a tail that makes its String target exactly `2**31 - 1` bytes, the longest there, where it raised `ArgumentError`, "string sizes too big". Only an append that would make the target `2**31` bytes or more raises it.
- `Url#max` and `Url#min` answer for a `Url` of any class, as `Ord::max` and `Ord::min` do, where they raised `TypeError` when the receiver was an instance of a subclass of `Url` and the argument was a plain `Url` or an instance of another subclass. An argument that is not a `Url` still raises `TypeError`.

## [0.17.1] - 2026-12-13

### Fixed

- On Windows with Ruby 4.0, where String lengths are 32 bits, `FormUrlencoded::Serializer` appends to a String target that it would make `2**31 - 1` bytes or more by raising `ArgumentError`, "string sizes too big", as Ruby does for a longer String that shares nothing. A short target that an append made exactly `2**31 - 1` bytes, shared or not, ended the process.

## [0.17.0] - 2026-12-12

### Removed

- The precompiled gems for Linux with musl, `x86_64-linux-musl` and `aarch64-linux-musl`, are no longer built, so a release has no gem file for either. On Linux with musl, as on Alpine, install the source gem, which compiles the extension and needs Rust and libclang.

## [0.16.0] - 2026-12-11

### Added

- `Url#max`, `Url#min`, `Host#max`, and `Host#min`, which answer the greater or the lesser of the receiver and the argument as the crate's `Ord::max` and `Ord::min` do: one of the two objects, and on a tie the argument for `max` and the receiver for `min`, where `[a, b].max` answers `a`. An argument that is not a `Url` (or a `Host`) raises `TypeError`.

### Changed

- **Breaking:** on Windows, each precompiled gem holds its Ruby 4.1 extension compiled for Fledge's build of Ruby's master of 2026-12-08 (commit fa7fcd4952), the Ruby Fledge's Windows apps run on, where it held one for RubyInstaller's head build of 2026-11-10. On that head build, requiring the gem raises `LoadError`, where it loaded. There, install the source gem, which compiles its extension for the Ruby that installs it: `gem install ferro-url --platform ruby`, or in a Gemfile, `gem "ferro-url", force_ruby_platform: true`.

### Fixed

- On Windows with a Ruby whose String lengths are 32 bits, a `String` of `2**31 - 1` bytes, the longest there, no longer ends the process in these calls: `PathSegmentsMut#push` and `#extend`, when a segment is a subclass's instance or has instance variables; `FormUrlencoded::Serializer#clear`, on a target longer than the serializer's start position, and `#append_pair`, `#append_key_only`, `#extend_pairs`, and `#extend_keys_only`, on such a target that is not a valid UTF-8 String; and `FormUrlencoded::ByteSerialize#size_hint` and `#debug`, after `#next` and then `#peek` have moved the iterator past the start of its input.
- On ARM64 Windows, the precompiled gem's extension no longer imports `libunwind.dll`, a DLL Windows doesn't have, so requiring the gem works on a computer without one, where it raised `LoadError`.

## [0.15.2] - 2026-12-06

### Added

- std's `Error` on `ParseError`: `source`, which answers `nil`, and `description`, which answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.
- Every precompiled gem holds an extension compiled for Ruby 4.0 beside the one for the 4.1 prerelease it held (4.1.0-preview1 on macOS and Linux, RubyInstaller's head build of 2026-11-10 on Windows), and requires Ruby `>= 4.0, < 4.1.0`, so Ruby 4.0 installs and loads it where it compiled the source gem.

### Changed

- A precompiled gem keeps its compiled extension in a folder named for the Ruby ABI it was compiled for (`RbConfig::CONFIG["ruby_version"]`). On a Ruby whose ABI it holds no extension for, requiring the gem raises `LoadError`, which says to install the source gem (`force_ruby_platform: true`), where loading the extension failed (on Windows, with `127: The specified procedure could not be found`).

## [0.15.1] - 2026-12-05

### Added

- Precompiled gem for Windows on arm64 (`aarch64-mingw-ucrt`), which installs with no Rust.

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.15.0] - 2026-12-04

### Added

- Precompiled gems for Linux on x86_64 and arm64 with musl (`x86_64-linux-musl` and `aarch64-linux-musl`), which install with no Rust.

### Changed

- **Breaking:** `Url.parse`, `from_str`, `try_from`, `parse_with_params`, `from_file_path`, and `from_directory_path` on a subclass of `Url` answer an instance of that subclass, where they answered a `Url`.

### Fixed

- Ractors that each make their first `Url`, parse of form data, or opaque origin at once no longer hang the process.
- An instance of a subclass of a `ParseError` variant showed its class's name as its message; it now shows the variant's text.

## [0.12.0] - 2026-12-03

### Fixed

- A `FormUrlencoded::Serializer` call that makes a String of 2 GiB or more no longer asks Ruby for a buffer of 2 GiB first, which on a Ruby with wide Strings cost 2 GiB until a garbage collection.
- **Breaking:** A `Url` change after which the `Url` is longer than 4 GiB (`u32::MAX` bytes) raises `ParseError::Overflow` and leaves the `Url` as it was, such as `set_path` or a `PathSegmentsMut` call that passes it with a query or a fragment after the path, where url's offsets wrapped and later reads raised `Error` or answered the wrong bytes. A change that url accepted with its offsets whole, such as `set_fragment` to a fragment of 4 GiB, raises too, where it used to succeed.

## [0.11.4] - 2026-12-02

### Fixed

- A `PathSegmentsMut` call or a `FormUrlencoded::Serializer` call on a `Url`'s query costs what url's call costs, where each copied the whole `Url`, so a loop that built a path or a query took time in the square of its length.

## [0.11.3] - 2026-12-02

### Fixed

- On Windows with Ruby 4.0, `FormUrlencoded.byte_serialize`, `PathSegmentsMut#push`, and `PathSegmentsMut#extend` take a String of `2**31 - 1` bytes, the longest there, where each raised `ArgumentError`, and a `FormUrlencoded::Serializer` takes one as its target, where it ended the process.
- On Windows with Ruby 4.0, a `FormUrlencoded::Serializer` whose target is a String of `2**31 - 1` bytes that another String shares raises `ArgumentError`, "string sizes too big", for an append that makes it longer, as Ruby does for one that shares nothing, where it ended the process.

## [0.11.2] - 2026-12-01

## [0.11.1] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.11.0] - 2026-12-01

### Fixed

- **Breaking:** `Url#[]` with `BeforePassword` or `AfterPassword` at either end of a range, on a URL with an authority and nothing after its `//` such as `x://`, raises `RangeError` with "index out of bounds: the len is 4 but the index is 4", where it raised `Error` with "url panicked: ...", and Rust's panic message no longer reaches standard error.

## [0.10.2] - 2026-12-01

## [0.10.1] - 2026-12-01

## [0.10.0] - 2026-12-01

### Fixed

- **Breaking:** `FormUrlencoded::Serializer.for_suffix` on a String that is not UTF-8 text puts its start at the same character in the converted UTF-8 text, where it kept the start's number, so for an ISO-8859-1 `"é=1"` and a start of 3, `append_pair("b", "2")` adds no `&`, where it added one. A start inside a character of the String's encoding, such as an odd start in UTF-16, raises `EncodingError` at the first call that writes.

## [0.9.1] - 2026-12-01

## [0.9.0] - 2026-11-30

### Fixed

- **Breaking:** `OpaqueOrigin#dup` and `#clone` answer a frozen copy, as every other value of `Origin` does, where they answered an unfrozen one.

## [0.8.0] - 2026-11-30

### Added

- The RBS type alias `Ferro::Url::FormUrlencoded::encoding_override`, form_urlencoded's `EncodingOverride`, and `Ferro::Url::encoding_override`, as url re-exports it: `nil`, or an object that answers `call` with a String and returns a String. `ParseOptions#encoding_override` and `FormUrlencoded::Serializer#encoding_override` take one in their signatures.

### Fixed

- **Breaking:** `FormUrlencoded::ByteSerialize#size_hint` and `#debug` count a slice `peek` took, which is still to come, where they described the iterator past it: after `next` and `peek` on `byte_serialize("a b")`, `size_hint` answers `[1, 2]`, where it answered `[1, 1]`.
- **Breaking:** `ParseError#==` compares two errors of variants the gem has no class for by their `debug`, the variant's name, as url compares variants, where any two such errors were equal.

## [0.7.0] - 2026-11-30

### Added

- `PathSegmentsMut#extend`, `FormUrlencoded::Serializer#extend_pairs` and `#extend_keys_only`, and `Url.parse_with_params` take a `Url` as a segment, name, or value, and read its `as_str`, as url takes anything that is `AsRef<str>` and a Rust caller passes `&url`.
- `ParseError#to_i` and `SyntaxViolation#to_i`, the integer value Rust's `as` cast gives each variant, from 0 for `EmptyHost` to 9 for `Overflow`, and from 0 for `Backslash` to 10 for `UnencodedAtSign`.
- `ParseError#debug` on the base class: url's `Debug` text for an error of a variant the gem has no subclass for, which a later url may add, and `nil` for a `ParseError` made with `new`.

### Changed

- **Breaking:** A change whose result would be 4 GiB or more, from a `set_` method, a `PathSegmentsMut` call, or a `FormUrlencoded::Serializer` call from `Url#query_pairs_mut`, raises `ParseError::Overflow` with url's message, where it raised `Error` with "url panicked: called `Result::unwrap()` on an `Err` value: Overflow". The `Url` keeps the value it had before the call, as before.
- **Breaking:** `FormUrlencoded::Parse#into_owned` answers a `FormUrlencoded::ParseIntoOwned`, an `Enumerator` subclass whose `dup` and `clone` raise `TypeError`, as the crate's type has no copy, where it answered a plain `Enumerator`. Sending one to another Ractor raises `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1.

## [0.6.0] - 2026-11-30

### Added

- `Position#to_i`, the integer value Rust's `as` cast gives each position, from 0 for `BeforeScheme` to 15 for `AfterFragment`.

### Changed

- **Breaking:** `Host::Domain`, `Host::Ipv4`, `Host::Ipv6`, `Origin::Opaque`, and `Origin::Tuple` hold their fields by position, as the url crate's tuple variants do: `new` takes them in order, and `to_a` and `deconstruct` give them back, so `in Host::Domain[domain]` matches as Rust's pattern does. They are no longer `Data` classes, so the readers `domain`, `address`, `value`, `scheme`, `host`, and `port`, a `new` with keywords, `to_h`, and `with` are gone.
- **Breaking:** `FormUrlencoded::Parse` and `FormUrlencoded::ByteSerialize` are subclasses of `Enumerator`, so they have `peek` and `rewind`, and `next` raises `StopIteration` at the end, where it answered `nil`. A walk of a `Parse` with `each`, `to_a`, or another Enumerable method starts where `next` stands and leaves the `Parse` there, as a Rust `for` loop over the copied iterator does, where it left the `Parse` at the end. Ruby 4.0 refuses to send a `Parse` to another Ractor, as it does any Enumerator.
- **Breaking:** The `new` of each `Host` and `Origin` variant refuses a field Rust would refuse, raising `TypeError`, `EncodingError`, or `RangeError` at once, where it took any field and raised once the value was used. `Origin::Tuple` takes a port as url's other `u16` arguments do, so `443.9` is 443.

### Fixed

- A syntax violation the gem has no constant for, which a later url release may report, reaches the `ParseOptions#syntax_violation_callback` callable as a `SyntaxViolation` with url's description and `Debug` text, where looking it up would have raised `NameError` out of the parse.
- **Breaking:** `FormUrlencoded::Serializer#extend_pairs` and `Url.parse_with_params` raise `ArgumentError` for an item that is an Array of other than two elements, and `TypeError` for one that is no Array, naming the item's index as `Array#to_h` does, before they write anything, where they dropped a third element and read a missing value as `nil`.
- **Breaking:** `PathSegmentsMut` and `FormUrlencoded::Serializer` cannot be copied, as the url crate's types have no `Clone`: `dup`, `clone`, and `Marshal.dump` raise `TypeError`, and sending one to another Ractor raises `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1, where each made a copy that shared the original's state.
- **Breaking:** Every host and origin, whether the gem answers it or you build it, is frozen down to its fields and `Ractor.shareable?`, so its domain, address, or scheme can no longer be changed in place, and a Hash key stays as it was put in. A variant holds a frozen copy of the String or `IPAddr` you pass, and an `IPAddr`'s prefix length or zone ID is dropped, so `eql?` and `hash` agree with `==`.

## [0.5.0] - 2026-11-30

### Added

- `FormUrlencoded::Serializer.new` and `.for_suffix` take any object that answers `as_mut_string` and `finish`, as form_urlencoded takes any `Target`: the serializer appends to the String `as_mut_string` answers, and `#finish` answers what the object's `finish` answers. A String, or an object that answers `to_str`, is still a String target.

### Fixed

- **Breaking:** A `FormUrlencoded::Serializer`'s encoding override gets each name and value as UTF-8 text, as form_urlencoded hands it a `&str`, so a String in another encoding reaches it converted and an object that answers `to_str` reaches it as that String, and `nil`, a Symbol, or an Integer raises `TypeError` without calling it, where the override got the argument as passed.
- **Breaking:** `Url.parse_with_params` parses `input` before it reads `iter`, as url does, so `iter`'s `each` no longer runs for an `input` that raises a `ParseError`, and a name or value that is not text raises `TypeError` only for an `input` that parses, where it raised for an `input` that did not.

## [0.4.0] - 2026-11-30

### Added

- `ParseError.from`, which answers `ParseError::IdnaError` for a `Ferro::Idna::Errors` and raises `TypeError` for anything else, as url's `From<idna::Errors> for ParseError` converts. The gem takes the value by its class name and does not depend on ferro-idna.

### Changed

- **Breaking:** `Url#socket_addrs` takes a callable or a block for `default_port_number`, which url requires, and raises `ArgumentError` for both or neither, where it took a block only and treated a missing one as `nil`. Pass `-> {}` or `{ nil }` for the old answer.

### Fixed

- `Host#==` compares the variant and its domain or address, as url's `PartialEq` for `Host` does, so a host you build with something an address cannot be, such as `Host::Ipv4.new("1.2.3.4")`, is `==` to an equal one instead of raising `TypeError`.
- `PathSegmentsMut#push` takes an object that answers `to_str`, as every text argument does, instead of changing the URL and then raising `NoMethodError` (or `TypeError` from `debug`, for a Struct).
- `FormUrlencoded::Serializer` appends to a String target in place, as form_urlencoded does, so a run of `append_pair` calls costs what it writes instead of growing with the square of the target's length.
- **Breaking:** Every `SyntaxViolation` constant is shareable between Ractors: `description` and `to_s` answer a frozen String.
- **Breaking:** `ParseOptions#base_url` keeps a frozen copy of the Url it is given (the Url itself when it is frozen), so a later change to that Url no longer changes what the options parse against, as url's borrowed base cannot.
- **Breaking:** `FormUrlencoded::Serializer#extend_pairs`, `#extend_keys_only`, `PathSegmentsMut#extend`, and `Url.parse_with_params` raise `TypeError`, naming the argument, for one that does not answer `each` (`nil` and a String included), where they raised `NoMethodError` or, for `nil`, appended nothing.
- `FormUrlencoded::Serializer.new` and `.for_suffix` take an object that answers `to_str` for the target, as every other text argument does.
- **Breaking:** `ParseError#==` answers whether the other error is of the same variant class, as url's derived `PartialEq` does, instead of also comparing messages and backtraces.
- **Breaking:** `dup` and `clone` of a `Position`, a `SyntaxViolation`, and a `ParseOptions` answer the value itself, as for url's `Copy` types, so a copy stays frozen and equal to its original; `clone(freeze: false)` raises `ArgumentError`.

## [0.3.0] - 2026-11-29

### Added

- `Host#to_owned`, which answers the host itself, and `FormUrlencoded::Parse#into_owned`, which answers an Enumerator of the pairs that remain, leaving the `Parse` where it was.

## [0.2.0] - 2026-11-29

### Added

- `Url#into_string`, which url deprecates in favor of `Url#to_s` and keeps: it answers the serialization and warns when `Warning[:deprecated]` is on. A `Url` that is not frozen is consumed, as it is in Rust, and any later call on it raises `IOError`; a frozen `Url` is not.

## [0.1.4] - 2026-11-29

### Added

- A precompiled gem carries `LICENSE-DEPENDENCIES.md`, which lists the crates its extension links with their licenses, copyright notices, and NOTICE files.

### Fixed

- On Ruby 4.1, a `Url` that is not frozen, a `PathSegmentsMut`, or a `FormUrlencoded::Parse` passed to another Ractor arrives there as its own copy, as on Ruby 4.0, where Ruby 4.1 raised `Ractor::Error` ("can not copy").

## [0.1.3] - 2026-11-29

### Changed

- Binds url 2.5.9 and form_urlencoded 1.2.3, where it bound url 2.5.8 and form_urlencoded 1.2.2.
- A path percent-encodes `^` and `` ` ``, as the URL Standard does: `http://localhost/a^b` has the path `/a%5Eb`.
- A `blob:` URL's origin is its inner URL's only when the inner URL's scheme is `http`, `https`, or `file`; any other gives an opaque origin.
- A `file:` URL keeps its host before a Windows drive letter: `file://example.net/C:/` keeps `example.net`.
- A backslash ends a port only in a special scheme: `htup://a:b@c:2\9/` raises `ParseError::InvalidPort`, and `http://a:b@c:2\9/` parses as `http://a:b@c:2/9/`.
- `FormUrlencoded::Serializer.for_suffix` takes a start past the end of its target as the target's end, where it raised `ArgumentError`.

### Fixed

- `Url#origin` no longer overflows the stack for a URL with thousands of nested `blob:` prefixes.
- Parsing a path of many `..` segments no longer takes time that grows with the square of their number.
- Its precompiled gems carry `LICENSES/Unicode-3.0.txt`, the license of the ICU4X code and data compiled into them.
- The macOS precompiled gem's extension names itself, `ferro_url.bundle`, as its install name, where it named a folder of the machine that built it.

## [0.1.2] - 2026-11-22

### Changed

- Its precompiled gems admit every prerelease of Ruby 4.1.0, where each required exactly the Ruby it was built on.

## [0.1.1] - 2026-11-22

### Fixed

- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.

## [0.1.0] - 2026-11-05

### Added

- `debug` on `Url`, `Host`, `Origin`, `OpaqueOrigin`, `Position`, `SyntaxViolation`, each `ParseError` variant, `PathSegmentsMut`, and `FormUrlencoded::ByteSerialize`, answering url's `Debug` text as Rust formats it.
- `Url#path_segments_mut` and `Url#query_pairs_mut` take a block, the Rust value's scope: they yield the value, return the block's value, and drop the value when the block ends, after which any call on it raises `IOError`.
- `FormUrlencoded::Parse` and `FormUrlencoded::ByteSerialize`, form_urlencoded's iterators, with `next` (`nil` at the end), `each`, and `Enumerable`; `Parse#dup` copies its place, and `ByteSerialize#size_hint` is form_urlencoded's.

### Changed

- **Breaking:** `inspect` on `Url`, `OpaqueOrigin`, `Position`, and `SyntaxViolation` is Ruby's default, naming the class; url's `Debug` text moved to `debug`.
- **Breaking:** `Url#query_pairs` and `FormUrlencoded.parse` return a `FormUrlencoded::Parse`, and `FormUrlencoded.byte_serialize` a `FormUrlencoded::ByteSerialize`, instead of an Enumerator; each reads one item per `next`, and `each` consumes what remains.
- **Breaking:** A `FormUrlencoded::Serializer` used after `finish` raises `IOError`, not `Error`, with form_urlencoded's message.
- **Breaking:** A backward slice, `url[Position::AfterPath...Position::BeforePath]`, raises `RangeError` with Rust's message, `byte range starts at 21 but ends at 19`, instead of `Error` with the gem's own.
- **Breaking:** A `Serializer` start position inside a character is refused only by `clear`, where form_urlencoded panics, with `ArgumentError` and std's message, `assertion failed: self.is_char_boundary(new_len)`; `for_suffix` and the appends accept it, as form_urlencoded does.
- `Url#socket_addrs` runs the lookup on the calling thread, with the GVL still released, when no lookup thread can start, instead of raising `Error`.

### Removed

- Built without url's `expose_internals` feature, which only adds to the unbound `quirks` module.
- `Position` no longer includes `Comparable`; only `<=>`, which Range needs, remains.
- **Breaking:** `Url#into_string`, which url deprecates, and `Url#check_invariants` and `Quirks` (with `Quirks::InternalComponents`), which url hides with `#[doc(hidden)]`.

### Fixed

- `Url#socket_addrs` no longer hangs, spinning with the GVL held and stalling every Ruby thread, when called with an interrupt pending that Ruby holds back (as inside a custom `Exception#backtrace`): it never waits for the lookup, or runs it, with the GVL held.
- `Url#socket_addrs` applies the block's port to the URL as it was when called, even if the block changes the URL.
- `Url#[]` refuses an inclusive beginless range (`..Position::X`) with `TypeError`, as url implements no `RangeToInclusive` index.
- A frozen `Url`'s native value refuses every change, so private methods can no longer change a frozen or Ractor-shared `Url` through another `Url`.

## [0.1.0.pre.1] - 2026-10-27

### Added

- `Ferro::Url::Url` binding url 2.5.8: `parse`, `parse_with_params`, `from_str`, `try_from`, `options`, `join`, `make_relative`, every getter and setter, `origin`, `socket_addrs`, `from_file_path`, `from_directory_path`, `to_file_path`, slicing by `Position`, `check_invariants`, and the deprecated `into_string`.
- `ParseOptions` with `base_url`, `encoding_override`, `syntax_violation_callback`, and `parse`.
- `Host` with `Domain`, `Ipv4`, and `Ipv6`, `Host.parse`, and `Host.parse_opaque`; `Origin` with `Opaque` and `Tuple`, and `OpaqueOrigin`; `Position`; `SyntaxViolation`.
- `PathSegmentsMut`, `UrlQuery`, and `FormUrlencoded` (form_urlencoded 1.2.2) with `parse`, `byte_serialize`, and `Serializer`.
- `Quirks`, url's WHATWG URL API getters and setters, and `Quirks::InternalComponents`.
- `ParseError` with a subclass per variant, and `Error` for url's `Err(())` results. A panic inside url raises `Error` instead of ending the process.
- Built with url's `serde` and `expose_internals` features.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-url/v0.20.1...HEAD
[0.20.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.20.1
[0.20.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.20.0
[0.19.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.19.1
[0.19.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.19.0
[0.18.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.18.0
[0.17.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.17.1
[0.17.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.17.0
[0.16.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.16.0
[0.15.2]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.15.2
[0.15.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.15.1
[0.15.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.15.0
[0.12.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.12.0
[0.11.4]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.11.4
[0.11.3]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.11.3
[0.11.2]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.11.2
[0.11.1]: https://github.com/setdef/Ferro/commit/8075b19203297636d69d7e2c94f6caa5eee491d2
[0.11.0]: https://github.com/setdef/Ferro/commit/bbf06e9c5c0b08f2c1d4ea7677676a8bba4a30a9
[0.10.2]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.10.2
[0.10.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.10.1
[0.10.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.10.0
[0.9.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.9.1
[0.9.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.9.0
[0.8.0]: https://github.com/setdef/Ferro/commit/5a1ba3a8b2c70d6cb4a9ff5ed2224acd7b536ca9
[0.7.0]: https://github.com/setdef/Ferro/commit/6082b24036e839e07e132536cc473d1fc5323689
[0.6.0]: https://github.com/setdef/Ferro/commit/3ffdd8a9041271005a408d05b75003f4b4228c31
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.5.0
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.4.0
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.3.0
[0.2.0]: https://github.com/setdef/Ferro/commit/97f105f46632af2c7a4fcf5a77530651a7fd8b8b
[0.1.4]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.1.4
[0.1.3]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.1.3
[0.1.2]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.1.2
[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.1.1
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.1.0
[0.1.0.pre.1]: https://github.com/setdef/Ferro/releases/tag/ferro-url/v0.1.0.pre.1
