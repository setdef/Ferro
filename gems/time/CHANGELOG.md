<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.8.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.8.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, the call raises Ruby's uncatchable `fatal`, which ends the process, where it raised `NoMemoryError`. Where Ruby itself allocates the object, as in `Parsing::Parsed.new`, the call may abort the process instead, which skips every `ensure`.

## [0.7.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/time"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.7.1] - 2026-12-30

### Added

- Precompiled gems, which install without Rust or libclang: Linux on x86_64 and arm64 with glibc 2.28 or newer, macOS on arm64, and Windows on x64 and arm64, each holding an extension for Ruby 4.0 and one for Ruby 4.1, compiled with Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), with time's shared library beside each. They are built without `large-dates`, which needs an install from source. Each installs with the precompiled gems of the gems it requires, for the same system, of the versions it requires.

### Changed

- Requires the releases of ferro-rb_sys, and of the other Ferro gems it runs on, that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.7.0] - 2026-12-29

### Changed

- Requires ferro-std 0.1.0, ferro-rb_sys 0.1.0, ferro-bytes 0.1.0, ferro-magnus 0.1.0, ferro-unicode_ident 0.1.0, ferro-proc_macro2 0.1.0, and ferro-libc 0.1.0, each at that exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses.
- ferro-time carries time, with the crates only time uses, as a shared library beside its extension, and its values are of that library's types, so another Ferro gem whose Rust is built against the library takes and makes them as time's.
- **Breaking:** Installing needs rustc 1.100.1, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.88 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- **Breaking:** Installing the gem with Bundler from its git repository needs the gems it requires in one `git` block, with `submodules: true`, as the README's Gemfile lines show, since Bundler builds the gem against time-macros, and ferro-magnus against magnus, from submodules of the repository. Without `submodules: true`, `bundle install` stops, saying the line needs it.

### Fixed

- A copy the gem makes of your data raises `NoMemoryError` when memory runs out, as Ruby's own copies do, where it ended the process: the `input` that `Parsing::Parsed.parse_literal`, `Parsed#parse_item`, `#parse_items`, `#parse_component`, and each type's `parse_with_defaults` copy, the String the `Parsed` methods return, the String a `Literal` or `StringLiteral` keeps, the String `format` returns, the pieces `format_into` hands its sink, the `input` of `parse`, of the `FormatDescription` parsers, and of the macro functions (`Ferro::Time.date` and the others), the text of `Month.from_str` and `Weekday.from_str`, the texts and bytes of a format item, the Strings and Arrays a format description answers, and the text of every `debug`, `to_s`, and error `description`. Those methods hold one copy of `input` where they held two, and one copy of what they return where they held two; `format` and `format_into` hold one copy of the output where they held two.
- `max` and `min` on `Date`, `Month`, `OffsetDateTime`, `PlainDateTime`, `SignedDuration`, `Time`, `Timestamp`, `UtcDateTime`, and `UtcOffset` answer for a value of any class, as the crate's `Ord::max` and `Ord::min` do, where they raised `TypeError` when the receiver was an instance of a subclass and the argument was a plain value of the class, or an instance of another subclass. An argument of another type still raises `TypeError`.

## [0.6.3] - 2026-12-11

### Added

- `max` and `min` on `Date`, `Month`, `OffsetDateTime`, `PlainDateTime`, `SignedDuration`, `Time`, `Timestamp`, `UtcDateTime`, `UtcOffset`, the units (`Unit::Second`, `Unit::Second[60]`, and the rest), and the variants of `Unit::Unit`, which answer the greater or the lesser of the receiver and the argument as the crate's `Ord::max` and `Ord::min` do: one of the two objects, and on a tie the argument for `max` and the receiver for `min`, where `[a, b].max` answers `a`. The difference shows for an `OffsetDateTime`, which compares instants: 12:00 at +00:00 and 13:00 at +01:00 are equal, and `max` answers the second. An argument of another class raises `TypeError`, even one that `<=>` compares with. Two units of one kind and `N` are equal, so `max` answers the argument and `min` the receiver; a different unit, a different `N`, or a `Unit::Unit` variant beside a unit is another type, as it is in Rust, and raises `TypeError` though `<=>` compares some of them.

### Fixed

- On Windows with a Ruby whose String lengths are 32 bits, such as Ruby 4.0 or one built with MinGW from Ruby's master, a `String` of `2**31 - 1` bytes, the longest there, no longer ends the process where the gem copies it: a `Literal` or `StringLiteral`, a `format_into` whose output is the longest `String` or is written in pieces from one, and a `String` argument that is a subclass's instance or has instance variables.
- On Windows, a `::Time` after the year 30828 raises `RangeError` with std's message where ferro-time takes one, and so does converting a date past that year, which only the `large-dates` build holds, to a `::Time`, because a Windows `SystemTime` ends there. The API contract promised these conversions through the end of time's range, and now gives that end.

## [0.6.2] - 2026-12-06

### Added

- std's `Error::description` on every error class: it answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.

### Fixed

- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; they no longer do.

## [0.6.1] - 2026-12-05

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.6.0] - 2026-12-04

### Fixed

- Ractors that each make their first value of a time type, an iterator, a parsed value, or a format description at once no longer hang the process.
- A `Component` variant's constructor and `Iso8601::Config#set_time_precision` refused an instance of a subclass of the modifier or precision they take; they now accept it.

### Changed

- **Breaking:** A class method that makes a value (`new`, `parse`, `from`, `try_from`, `default`, `from_hms`, `now`, `seconds`, and the rest) on a subclass of `Date`, `Time`, `PlainDateTime`, `UtcDateTime`, `OffsetDateTime`, `Timestamp`, `UtcOffset`, `SignedDuration`, or one of the format description's modifier classes, such as `Modifier::Day`, answers an instance of that subclass, where it answered an instance of the class itself. `new` on a subclass of a `Component` variant, such as `Component::Day`, answers an instance of the subclass, where it raised `KeyError`. `try_from` on a subclass of `Error::ComponentRange`, `ConversionRange`, `IndeterminateOffset`, `DifferentVariant`, or `InvalidVariant` answers an instance of the subclass, where it answered the argument.

## [0.5.3] - 2026-12-02

### Fixed

- On Windows with Ruby 4.0, a `Literal` or `StringLiteral` of `2**31 - 1` bytes, the longest String there, is built, compared, and formatted into a sink, and `format_into` writes that many bytes into a String, where each ended the process or raised.

## [0.5.2] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.5.1] - 2026-12-01

## [0.5.0] - 2026-12-01

### Added

- `deconstruct_keys` on each `Error::InvalidFormatDescription` variant, answering its fields by time's names, so `in Error::InvalidFormatDescription::InvalidModifier(value:, index:)` matches as Rust's `InvalidModifier { value, index, .. }` does.
- `format_into` takes any object that answers `write`, such as an IO or a StringIO, as well as a String, and calls `write` with a binary String for each piece time writes, as Rust's `W: io::Write` receives them. An exception the sink's `write` raises ends the formatting and raises `Error::Format::StdIo`, which holds it: an IOError or SystemCallError as it is, and any other StandardError as an IOError of its message. What the sink took before stays taken.

### Fixed

- **Breaking:** `format_into` appends the bytes time wrote to its String as they are and leaves the String's encoding as it was, where it used `<<`, which raised `Encoding::CompatibilityError` for bytes that are not ASCII after text that is not ASCII, and made a String that held only ASCII, an empty one included, binary when the bytes were not ASCII.

## [0.4.0] - 2026-12-01

### Added

- `Error.from(error)`, time's `From<T> for Error`, answering the error itself, or for an `Error::Parse`, the `Error::TryFromParsed` or `Error::ParseFromDescription` holding what it holds.
- `try_from(error)` on `Error::ConversionRange`, `Error::Format`, `Error::IndeterminateOffset`, `Error::InvalidFormatDescription`, `Error::Parse`, `Error::DifferentVariant`, and `Error::InvalidVariant`, time's `TryFrom<Error>` for each, answering the error or raising `Error::DifferentVariant` for another kind; `Error::Parse.try_from` also takes an `Error::TryFromParsed` or `Error::ParseFromDescription` into the `Error::Parse` variant holding it.
- `[]` on each unit of time and each `Unit::Unit` variant, time-core's const `N`: `Unit::Second[60]` is Rust's `Second::<60>`, a unit of exactly 60 seconds, which compares only with units and variants of the same `N`; only a unit whose `N` is 1, as every constant's is, has `per` and `per_t`.
- `Ferro::Time.date`, `time`, `offset`, `datetime`, `utc_datetime`, and `timestamp`, time's `date!`, `time!`, `offset!`, `datetime!`, `utc_datetime!`, and `timestamp!`, each taking the macro's input as a String and answering what the macro builds; what the macro refuses raises `ArgumentError` with its message.
- `Ferro::Time.format_description(text, version: 1)`, time's `format_description!`, answering what the macro builds: for versions 1 and 2 a frozen Array of `BorrowedFormatItem`, nested `optional` and `first` items included, and for version 3 a `FormatDescriptionV3`; a binary String is a byte string literal, and what the macro refuses raises `ArgumentError` with its message.
- `peek`, `next_values`, `peek_values`, and `rewind` on `DateIter`, `MonthIter`, `WeekdayIter`, and `Rev`: `peek` answers what `next` will without moving the iterator, and `rewind` takes it back to where it stood when it was made or copied.

### Changed

- **Breaking:** the constructor of an error class with fields (`Error::ComponentRange`, `Error::Format::InvalidComponent`, the `ComponentRange` and `InvalidComponent` variants, and each `Error::InvalidFormatDescription` variant) raises `TypeError` for a name that is not a String, a flag that is not `true` or `false`, or an index that is not an Integer, and `RangeError` for an index outside 0 to `2**64 - 1`, as Rust's `&'static str`, `bool`, and `usize` hold only those, where it took any value.
- `eql?` and `hash` of a format item (`BorrowedFormatItem`, `OwnedFormatItem`), a `Component`, a modifier, and an `Iso8601::TimePrecision` variant are Ruby's identity, as time derives `PartialEq` and `Eq` for them and no `Hash`; `==` still compares by value, so none is a Hash key for its value.
- **Breaking:** `dup` and `clone` of a unit of time (`Unit::Second` and the rest, whatever its `N`) and of a `Unit::Unit` variant answer the value itself, as for time's other `Copy` values, and `clone(freeze: false)` raises `ArgumentError`, where each answered a copy, unfrozen for `clone(freeze: false)`.
- **Breaking:** `dup` and `clone` of a `Month`, a `Weekday`, a modifier enum's variant (`Padding::Zero` and the rest), an ISO 8601 `FormattedComponents`, `DateKind`, or `OffsetPrecision` variant, and an `Iso8601` answer the value itself, as for time's other `Copy` values, and `clone(freeze: false)` raises `ArgumentError`, where each answered a second instance, unfrozen for `clone(freeze: false)`.
- **Breaking:** `dup` and `clone` of an `Iso8601::Config` raise `TypeError`, as time's `Config` is neither `Copy` nor `Clone`, where each answered a second `Config`, unfrozen for `clone(freeze: false)`.
- **Breaking:** a Float, a Rational, or another number that is not an Integer, given where time takes an integer (`Date.from_calendar_date(2019.7, ...)`, `Duration.seconds(1.9)`, `Parsed#set_day(1.5)`), raises `TypeError` ("no implicit conversion of Float into Integer"), as Rust's compiler refuses it, where the gem cut it toward zero and raised `FloatDomainError` for a NaN.
- **Breaking:** `all` and `any` on a `MonthIter`, a `WeekdayIter`, and a `Rev` take time's closure as a callable `f` or as a block in its place, as the gem's other closures do; giving neither raises `ArgumentError` where it raised `LocalJumpError`, giving both raises `ArgumentError`, and an `f` that does not answer `call` raises `TypeError`.
- **Breaking:** `dup` and `clone` of the classes `FormatDescription::WellKnown::Rfc2822`, `Rfc3339`, and `Iso8601`, which stand for time's unit-struct values, answer the class itself, which every format takes, and `clone(freeze: false)` raises `ArgumentError`, where each made a new class that `format` and `parse` refused with `TypeError`.
- **Breaking:** `DateIter`, `MonthIter`, `WeekdayIter`, and `Rev` are subclasses of `Enumerator`: `DateIter#next` raises `StopIteration` at the end where it answered `nil` (`next_back`, `nth`, and `nth_back` still answer `nil`), `size` is `len` or `Float::INFINITY`, `each` without a block answers the iterator itself, `inspect` is Enumerator's, `allocate` makes an uninitialized enumerator whose methods raise `ArgumentError`, `peek` and `rewind` on a frozen iterator raise `FrozenError`, and on Ruby 4.0 an iterator passed to another Ractor raises `Ractor::Error`, since Ruby 4.0 copies no Enumerator.

## [0.3.0] - 2026-11-29

### Added

- time's deprecated `Convert` module, `FormatDescription.parse`, and `Util.days_in_year_month`, bound again. Naming `Convert` or calling either method warns when Ruby's deprecation warnings are on (`ruby -W:deprecated`), with time's note on what to use instead.
- time's deprecated format items, bound again: the `Literal` variants of `BorrowedFormatItem` and `OwnedFormatItem`, holding raw bytes and equal to a `StringLiteral` of the same bytes; the `Month`, `Weekday`, `WeekNumber`, `Hour`, `UnixTimestamp`, and `Year` components; and the modifiers and modifier enums only they use. Each formats and parses as time does, and naming one warns when Ruby's deprecation warnings are on.
- `Ferro::Time::SystemTimeArithmetic`, a refinement of Ruby's `::Time` binding time's impls with `SystemTime` on the left: under `using`, `time + duration` and `time - duration` take a `SignedDuration`, and `time - other` takes an `OffsetDateTime`, `UtcDateTime`, or `Timestamp` and answers the `SignedDuration` between them.
- `Ferro::Time::FormatDescription::SliceConversions` and `SliceEquality`, refinements of `Array` binding time's `TryFrom` from a format item to a slice or `Vec`, and its `PartialEq` between them: under `using`, `Array.try_from(compound)` answers a `Compound`'s items, and `array == compound` compares them.
- `Error::Format.from` takes Ruby's `IOError` or `SystemCallError`, which stand for Rust's `std::io::Error`, and answers an `Error::Format::StdIo` holding it, as time's `From<std::io::Error> for Format` does.
- `Ferro::Time::Error::Format::IoErrorConversion`, a refinement giving `IOError` and `SystemCallError` time's `TryFrom<Format> for std::io::Error`: under `using`, `SystemCallError.try_from(format)` answers the error a `StdIo` holds.
- `Ferro::Time::Ext::InstantExt`, time's `InstantExt`, refining `Numeric`, which stands for std's `Instant` as seconds on the monotonic clock (`Process.clock_gettime(Process::CLOCK_MONOTONIC)`): `add_signed`, `sub_signed`, `checked_add_signed`, `checked_sub_signed`, and `signed_duration_since`.
- `Error::UnexpectedTrailingCharacters` and `Error::Parse::UnexpectedTrailingCharacters`, time's deprecated variants that no value can have: classes with no instances, for `rescue` and pattern matching, which warn when named.

### Changed

- **Breaking:** `Error::Format::StdIo` holds the `IOError` or `SystemCallError` it stands for, which `source`, `to_a`, and `deconstruct` answer where they answered `nil`, and its message is that error's. A String given to `new`, as `raise` passes one, becomes the message of an `IOError` it holds.

## [0.2.0] - 2026-11-29

### Added

- `debug` on every error, answering time's `Debug` text for the error value it stands for, as Rust formats it, whether time raised it or Ruby built it; `nil` where no time value stands behind it, such as a panic or `Error::Format::StdIo`.
- `eql?` and `hash` on `Error::ComponentRange`, the one error type time derives `Hash` on.
- time's `large-dates` feature, chosen at install with Cargo's flag: `gem install ferro-time -- --features=large-dates`, or Bundler's `build.ferro-time` setting. Years then run from -999,999 to 999,999. `--features` without a list fails the install with a message saying how to write it.
- `Ferro::Time::FEATURES`, the Cargo features the extension was built with: `[]` by default, `["large-dates"]` with it.

### Changed

- **Breaking:** `==` on an error of a type time derives `PartialEq` on (every one but `Error` itself and `Error::Format`) compares the value, as time does, so two raised `Error::ComponentRange`s for the same component are equal whatever their messages and backtraces.
- **Breaking:** `TimePrecision::Hour`, `Minute`, and `Second` refuse a `decimal_digits` that Rust's `Option<NonZero<u8>>` cannot hold when made, with magnus's `RangeError` or `TypeError`, where `Config#set_time_precision` refused it later in words of the gem's own.

- **Breaking:** an iterator's `rev`, `count`, `last`, `max`, `min`, and `is_sorted`, which take the iterator by value in Rust, use it up: any later use of it, `dup` and `==` included, raises `IOError` naming the method that used it, as a closed IO does. `count` and `last` on a never-ending iterator use it up before they raise `RangeError`. Enumerable's `count`, `max`, and `min` with a block or an argument still walk a copy.
- **Breaking:** the format items (`BorrowedFormatItem` and `OwnedFormatItem` variants) and the `Component` variants hold their one field by position, as Rust's tuple variants do: `deconstruct` and `to_a` give it, so `in Component::Day[modifier]` reads as Rust's pattern does. They are no longer `Data` classes, so the readers `literal`, `component`, `compound`, `item`, `items`, and `modifier` are gone, with keyword `new`, `to_h`, `with`, and `deconstruct_keys`. Rust's `TryFrom` from an item to a slice or `Vec` is the pattern `in Compound[items]`.

### Removed

- **Breaking:** time's deprecated items, which Ferro's translation rules leave unbound: `FormatDescription.parse` (use `parse_borrowed(1, ...)`), `Util.days_in_year_month` (use `days_in_month`), `Convert` (use `Unit`), `FormatDescription::FormatItem` (use `BorrowedFormatItem`), the `Literal` variants of `BorrowedFormatItem` and `OwnedFormatItem` (use `StringLiteral`), the `Month`, `Weekday`, `WeekNumber`, `Hour`, `UnixTimestamp`, and `Year` components, and the modifiers and modifier enums only they used. time's parsers never returned any of them.

### Fixed

- On Windows with Ruby 4.1, where RubyInstaller makes Ruby's lengths and indices 64 bits and `long` 32, the extension passes them at their own width, through a patched magnus 0.9.3 the gem ships; it passed them as 32 bits.
- On Ruby 4.1, a `Parsing::Parsed` or an iterator passed to another Ractor arrives there as its own copy, as on Ruby 4.0, where Ruby 4.1 raised `Ractor::Error` ("can not copy").

## [0.1.0] - 2026-11-05

### Added

- `SignedDuration#to_s(precision)`, time's concise `Display` with a precision (Rust's `{:.3}`); a precision from 65,536 up to `usize`'s maximum raises `RangeError` ("Formatting argument out of range"), as Rust's formatter panics, and one from `2**64` up raises Ruby's own `RangeError`.
- The conversions between time's error types: `Error::ComponentRange.try_from`, `Error::TryFromParsed.try_from` and `.from`, `Error::ParseFromDescription.try_from`, `Error::Parse.from`, and `Error::Format.from`, raising `Error::DifferentVariant` for another variant.
- `Error#source`, the error one holds, as time's `Error::source` answers it: a parse error's `Error::TryFromParsed` or `Error::ParseFromDescription` twin, and a nested `ComponentRange`'s `Error::ComponentRange`.
- time's operations with std's `Duration`, which takes any Numeric number of seconds and answers a Rational: `SignedDuration.try_from(seconds)`, `#to_r`, `#unsigned_abs`, `+` and `-` with seconds on either side, `seconds / duration`, and `==` and `<=>` with seconds both ways; `Date#checked_add_std` and `#checked_sub_std`; and `+` and `-` with seconds on `Date`, `Time`, `PlainDateTime`, `UtcDateTime`, `OffsetDateTime`, and `Timestamp`, raising `RangeError` with time's message where Rust panics.
- `Ferro::Time::Ext::NumericalDuration`, `NumericalStdDuration`, and `SystemTimeExt`, time's extension traits as refinements brought in with `using`: `5.seconds`, `1.5.std_minutes`, and `::Time#signed_duration_since`.
- `debug` on every value, iterator, `Parsed`, format item, component, modifier, enum constant, unit, ISO 8601 configuration and enum, and on `Rfc2822` and `Rfc3339`, answering time's `Debug` text as Rust formats it.
- `Weekday#to_i` and `to_i` on the ISO 8601 `FormattedComponents`, `DateKind`, and `OffsetPrecision` variants and on `Modifier::TrailingInput`, Rust's `as` on a fieldless enum.
- `deconstruct` and `to_a` on time's tuple variants, giving the field Rust leaves positional: the name on `Error::Format::InvalidComponent` and `Error::ParseFromDescription::InvalidComponent`, the held `Error::ComponentRange` on `Error::Format::ComponentRange` and `Error::TryFromParsed::ComponentRange`, `nil` on `Error::Format::StdIo`, and the held twin on every error under `Error::Parse::TryFromParsed` and `Error::Parse::ParseFromDescription`, so `in Parse::TryFromParsed[TryFromParsed::ComponentRange[range]]` reads as Rust's pattern does.

### Changed

- **Breaking:** `inspect` is Ruby's own on every class; time's `Debug` text, which `inspect` answered and the constants imitated with their constant paths, moved to `debug`.
- **Breaking:** `SignedDuration#==` and `#<=>` compare with a Numeric as a std `Duration` of that many seconds, as time's `PartialEq` and `PartialOrd` with std's `Duration` do, so `Duration::MINUTE == 60`; and a number on the left of `+`, `-`, `/`, or a comparison now reaches time's std impls instead of raising.
- **Breaking:** integer division of a `SignedDuration` by zero raises `RangeError` ("attempt to divide by zero"), Rust's panic text, instead of `ZeroDivisionError`.
- time's `serde-human-readable` and `serde-well-known` features are no longer built, as ADR 002 drops them; neither reached Ruby.

### Removed

- **Breaking:** `Error::Format::InvalidComponent#component` and `ParseFromDescription::InvalidComponent#name`, readers time never names; use `to_a` or a pattern.
- **Breaking:** `name` and `is_conditional` on `Error::Format::ComponentRange`, `Error::TryFromParsed::ComponentRange`, and `Error::Parse::TryFromParsed::ComponentRange`, readers time gives only the `ComponentRange` they hold; use `source`, `to_a`, or a pattern.

## [0.1.0.pre.4] - 2026-11-02

### Added

- `Iter::DateIter`, `Iter::MonthIter`, `Iter::WeekdayIter`, and `Iter::Rev`, time's iterators, with `Date#iter_to`, `Month.iter_from`, and `Weekday.iter_from`; each includes Enumerable over a copy, and `DateIter#reverse_each` walks back through `next_back`.
- `Unit`, time's units of time, with `per`, `per_t`, ordering, and the `Unit::Unit` enum; the deprecated `Convert` is the same module.

## [0.1.0.pre.3] - 2026-11-01

### Added

- `Timestamp`, time's seconds-and-nanoseconds instant, whole: `new`, `from_seconds` to `from_nanoseconds`, `now`, `MIN`, `MAX`, `UNIX_EPOCH`, every reader and `replace_*`, `checked_` and `saturating_` arithmetic, `+` and `-`, `to_offset`, `to_utc`, `format`, `format_into`, `parse`, `parse_with_defaults`, and `try_from(parsed)`.
- `Timestamp` converts to and from `UtcDateTime`, `OffsetDateTime`, and Ruby's `::Time`, and compares and subtracts with all three.

### Fixed

- An error's arguments could be freed by Ruby's garbage collector before the exception read them, crashing Ruby with a segmentation fault when many errors were raised.

## [0.1.0.pre.2] - 2026-11-01

### Added

- `FormatDescription.parse_borrowed` and `parse_owned` with versions 1 and 2, `parse_strftime_borrowed`, `parse_strftime_owned`, and the deprecated `parse`, returning time's format items.
- `FormatDescription::BorrowedFormatItem` and `OwnedFormatItem` with their variants, `Component` with its 43 variants, and `Modifier` with its modifiers and enums, as frozen values with time's builders, conversions, equality, and `Debug`; time's deprecated items warn.
- `format`, `format_into`, and `parse` take a format item or an Array of them.
- `Parsing::Parsed` with time's getters, setters, builders, `parse_item`, `parse_items`, `parse_literal`, and `parse_component`.
- `try_from(parsed)` and `parse_with_defaults` on `Date`, `Time`, `UtcOffset`, `PlainDateTime`, `UtcDateTime`, and `OffsetDateTime`.

### Fixed

- `UtcDateTime.parse` of a local date and time whose UTC instant leaves the year range raises `RangeError` with time's "local datetime out of valid range" instead of `Error` with "time panicked".

### Changed

- `FormatDescription.parse_borrowed` and `parse_owned` raise `TypeError` with time's "invalid version provided" only for versions other than 1, 2, and 3; versions 1 and 2 no longer raise `ArgumentError`.

## [0.1.0.pre.1] - 2026-10-27

### Added

- `Ferro::Time` binding time 0.3.55, with `large-dates` off: `Date`, `Time`, `PlainDateTime` (also `PrimitiveDateTime`), `UtcDateTime`, `OffsetDateTime`, `UtcOffset`, and `SignedDuration` (also `Duration`), frozen values with time's constructors, readers, `replace_*`, `truncate_*`, checked, saturating, and operator arithmetic, equality, ordering, and hashing.
- `Month` and `Weekday` constants with time's methods, `from_str`, `try_from`, and `to_i`.
- `format`, `format_into`, and `parse` on every type with version 3 `FormatDescription` descriptions, `WellKnown::Rfc2822`, `WellKnown::Rfc3339`, and `WellKnown::Iso8601` with any `Config`.
- `OffsetDateTime.from`, `UtcDateTime.from`, `#to_time`, and comparisons with Ruby's `::Time`, as time's `SystemTime` impls.
- `UtcOffset.current_local_offset`, `.local_offset_at`, `OffsetDateTime.now_local`, and `Util` with `refresh_tz`.
- `Error` with a class for each of time's error types and variants, and time's messages. Inputs time panics on raise `RangeError` with time's message instead of ending the process.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-time/v0.8.1...HEAD
[0.8.1]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.8.1
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.8.0
[0.7.2]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.7.2
[0.7.1]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.7.1
[0.7.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.7.0
[0.6.3]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.6.3
[0.6.2]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.6.2
[0.6.1]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.6.1
[0.6.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.6.0
[0.5.3]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.5.3
[0.5.2]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.5.2
[0.5.1]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.5.1
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.5.0
[0.4.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.4.0
[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.3.0
[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.2.0
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.1.0
[0.1.0.pre.4]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.1.0.pre.4
[0.1.0.pre.3]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.1.0.pre.3
[0.1.0.pre.2]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.1.0.pre.2
[0.1.0.pre.1]: https://github.com/setdef/Ferro/releases/tag/ferro-time/v0.1.0.pre.1
