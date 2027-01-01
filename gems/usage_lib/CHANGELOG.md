<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
SPDX-License-Identifier: CC-BY-4.0
-->

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.15.1] - 2027-01-01

### Changed

- Requires a range of releases of each Ferro gem that only holds a library for the others, such as ferro-std, every one up to the next breaking one, where it required one exact version. So an app can update one of those gems, or this one, and leave the others as they are. Bundler updates the other Ferro gems in an app with it this time, since a release of theirs from before this change requires exact versions.

## [0.15.0] - 2027-01-01

### Changed

- Builds with magnus 0.10.0, where it built with 0.9.4, and requires ferro-magnus's release made together with this one, with the releases of the other Ferro gems on ferro-magnus that it requires, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.
- **Breaking:** Where Ruby has no memory for the object that wraps one of the crate's values, a call that raised `NoMemoryError` fails in another way. A reader of a field, such as `Spec#cmd`, raises `Ferro::UsageLib::Error` (`usage panicked: ...`). Where Ruby itself allocates the object, as in `Spec#dup`, the call may abort the process, which skips every `ensure`. Any other call raises Ruby's uncatchable `fatal`, which ends the process.

## [0.14.2] - 2027-01-01

### Changed

- Requires the releases of ferro-std and the other Ferro gems it runs on that are made together with this one, each at its exact version. A precompiled gem installs with the precompiled gems of those releases, for the same system. Update every Ferro gem in an app together, since a release from before this one requires the versions before.

### Fixed

- On Windows with a Ruby that isn't RubyInstaller's, `require "ferro/usage_lib"` succeeds in a program that has limited where Windows looks for DLLs with `SetDefaultDllDirectories`, as an app built with Fledge has. It raised `LoadError` there.
- On Windows with such a Ruby, loading the gem leaves `PATH` as it was. It put the folders of Ferro's extensions first on `PATH`, where the programs that the process started looked for DLLs too.

## [0.14.1] - 2026-12-30

### Fixed

- `gem install` and Bundler install ferro-usage_lib from RubyGems.org. With 0.14.0, `gem install` stopped with "ferro-usage_lib requires" and the name of a gem, and Bundler raised `APIResponseMismatchError`, because the RubyGems.org index left out some of the gems that 0.14.0 requires. Install this release or a later one.

## [0.14.0] - 2026-12-30

### Added

- ferro-usage_lib carries usage-lib, with the crates only usage-lib uses, as a shared library beside its extension, so another Ferro gem whose Rust is built against that library uses the same copy of the crate. That gem takes and makes a spec, a command, a parse's output, or any other value or error of ferro-usage_lib's as the crate's, and it runs with the features you installed ferro-usage_lib with. Where you have since installed ferro-usage_lib with others, requiring that gem raises `LoadError`, which says to install it again from source.

### Changed

- **Breaking:** Requires ferro-std, ferro-rb_sys, ferro-bytes, ferro-magnus, ferro-libc, ferro-memchr, ferro-regex, ferro-bitflags, ferro-either, ferro-cfg_if, ferro-log, ferro-num_traits, ferro-serde_core, ferro-thiserror, ferro-serde, ferro-winnow, ferro-unicode_width, and ferro-miette, each at one exact version, and loads them before its extension. Each carries one Rust crate as a shared library that every Ferro gem in a process uses, where ferro-usage_lib's extension held a copy of each crate. A precompiled gem installs with the precompiled gems of those eighteen. Update every Ferro gem in an app together, since they require each other at exact versions.
- **Breaking:** Installing from source needs rustc 1.100.1 and libclang, and stops with an error, before it builds anything, for any other rustc, where any rustc from 1.91 on built the gem. On Windows x64 the gem builds for Rust's `x86_64-pc-windows-gnullvm` target, and needs that target's standard library and llvm-mingw 20261202's clang.
- The gem depends on serde 1.0.230, thiserror 2.0.27, memchr 2.8.4, bytes 1.12.2, and, with `validation`, libc 0.2.192, where it depended on 1.0.229, 2.0.21, 2.8.3, 1.12.1, and 0.2.191.

### Fixed

- On Linux with musl, as on Alpine, an install from source succeeds, where it stopped with Cargo's error that the target doesn't support the library types the gem builds. It needs Alpine's `build-base`, `clang-dev`, `lld`, and `rustup` packages.

## [0.13.0] - 2026-12-29

### Fixed

- On a Ruby whose ABI a precompiled gem lacks an extension for, the `LoadError` that `require` raises says to install from source with Bundler, and gives the address of the README that shows how. It said to run `gem install ferro-usage_lib --platform ruby` or to add `force_ruby_platform: true` to the Gemfile. The gem is not on RubyGems.org, so that `gem install` doesn't find it.
- `rbs -r ferro-usage_lib validate` loads the gem's signatures, where it stopped with `RBS::DuplicatedMethodDefinitionError` on `SpecChoices#env`. The method is typed `() -> String?` in every build, and `ri` shows one description of it, for builds with and without `unstable_choices_env`, where it showed two that disagreed.

### Changed

- **Breaking:** each precompiled gem holds its Ruby 4.1 extension compiled for Outfit's build of Ruby 4.1.0 (outfit-rb/builds 1.0.0), where it held one for Ruby 4.1.0-preview1 on Linux and macOS and, on Windows, one for Fledge's build of Ruby's master of 2026-12-08 (commit fa7fcd4952). RubyGems offers each precompiled gem to Ruby 4.0 and 4.1, where it offered it to no Ruby from 4.1.0 on. On a prerelease of Ruby 4.1.0 or a build of Ruby's master, `require` raises `LoadError`, which says to install from source with Bundler, as "Installation" in the README shows. On Windows, the extension passes String and Array lengths as 64-bit numbers, so use it only on Outfit's build: a Ruby 4.1 that takes 32-bit lengths, such as one compiled with GCC from Ruby's source, loads it and then reads wrong lengths.
- Installing the gem with Bundler from its git repository needs `submodules: true` on the Gemfile line, as the README's install line shows, since Bundler builds the extension against magnus from a submodule of the repository. Without it, `bundle install` stops, saying the line needs `submodules: true`.

## [0.12.0] - 2026-12-12

### Removed

- The precompiled gems for Linux with musl, `x86_64-linux-musl` and `aarch64-linux-musl`, are no longer built, so a release has no gem file for either. On Linux with musl, as on Alpine, install the source gem, which compiles the extension and needs Rust and libclang.

## [0.11.0] - 2026-12-11

### Fixed

- `ri` and the HTML reference have entries for `debug`, `description`, and `source` on `Error::UsageErr`, `Error::EnumParseError`, and `Miette::MietteError`, and for `deconstruct`, `to_a`, and `deconstruct_keys` on `Error::EnumParseError` and the variants of `Error::UsageErr`, where they answered "Nothing known about".
- On Windows with a Ruby 4.1 whose String lengths are 32 bits, such as one built with MinGW from Ruby's master, a `String` of `2**31 - 1` bytes, the longest there, given where an error variant takes bytes or a path no longer ends the process.
- On ARM64 Windows, the precompiled gem's extension no longer imports `libunwind.dll`, a DLL Windows doesn't have, so requiring the gem works on a computer without one, where it raised `LoadError`.

### Added

- `Error::UsageErr.from`, usage-lib's `From` impls for `UsageErr`. It takes a `Miette::MietteError`, a `SystemCallError` or `IOError`, an `Error::EnumParseError`, or a binary String that is not UTF-8, and answers the variant that holds it: `UsageErr::Miette`, `IO`, `Strum`, or `FromUtf8Error`. Any other class raises `TypeError`. The impls from Tera's error and from the `#[doc(hidden)]` `KdlError` have no Ruby source, so they stay unbound.
- `max` and `min` on `SpecCommandEffect` and `Framing`, which answer the greater or the lesser of the receiver and the argument as the crate's `Ord::max` and `Ord::min` do. An argument of another class raises `TypeError`.

### Changed

- **Breaking:** `.field_kinds`, `.named_fields?`, and `.variant_class` on `Error::EnumParseError`, `Miette::MietteError`, `Error::UsageErr`, and each of its variants, and `.variants_in_order` on the fieldless enums (`SpecFlagAction`, `WarningKind`, `Go::ValueType`, and the rest), are private. They were the gem's own machinery, which usage-lib has no item for, so a call with an explicit receiver now raises `NoMethodError`.
- **Breaking:** binds usage-lib 7.6.0, where it bound 7.5.0. The zsh script that `Complete.complete` and `Complete.complete_init` write skips inserting the completions' longest common prefix when any completion's insert text holds a quote, where it skipped it only when the text began with one. A script that `Sh.sh` or `Sh.sh_with_env` runs sees `__USAGE` as `7.6.0`.
- **Breaking:** on Windows, each precompiled gem holds its Ruby 4.1 extension compiled for Fledge's build of Ruby's master of 2026-12-08 (commit fa7fcd4952), the Ruby Fledge's Windows apps run on, where it held one for RubyInstaller's head build of 2026-11-10. On that head build, requiring the gem raises `LoadError`, where it loaded. There, install the source gem, which compiles its extension for the Ruby that installs it: `gem install ferro-usage_lib --platform ruby`, or in a Gemfile, `gem "ferro-usage_lib", force_ruby_platform: true`.

## [0.10.4] - 2026-12-06

### Added

- `Miette::NamedSource#read_span`, miette's `SourceCode::read_span`, which usage-lib's `miette` feature implements for `NamedSource<String>`. It answers a Hash of what miette's `SpanContents` holds; a span past the end raises `IndexError`.
- `Error::UsageErr#code`, `#severity`, `#help`, `#url`, `#source_code`, `#labels`, `#related`, and `#diagnostic_source`, miette's `Diagnostic` methods, which usage-lib's `miette` feature implements for `UsageErr`. The feature is built in.
- std's `Error` on `Error::UsageErr`, `Error::EnumParseError`, `Miette::MietteError`, and `Miette::Error`: `source`, which answers the `Miette::MietteError` of a `UsageErr::Miette`, the boxed error's source for a `Miette::Error` (an exception's `cause` for one around another exception), and `nil` otherwise; and `description`, which answers std's default text and warns as deprecated. `cause` stays Ruby's `Exception#cause`.
- Every precompiled gem holds an extension compiled for Ruby 4.0 beside the one for the 4.1 prerelease it held (4.1.0-preview1 on macOS and Linux, RubyInstaller's head build of 2026-11-10 on Windows), and requires Ruby `>= 4.0, < 4.1.0`, so Ruby 4.0 installs and loads it where it compiled the source gem.

### Changed

- A precompiled gem keeps its compiled extension in a folder named for the Ruby ABI it was compiled for (`RbConfig::CONFIG["ruby_version"]`). On a Ruby whose ABI it holds no extension for, requiring the gem raises `LoadError`, which says to install the source gem (`force_ruby_platform: true`), where loading the extension failed (on Windows, with `127: The specified procedure could not be found`).

### Fixed

- Two Ractors that made the first instances of a `Data` class of the gem at once could fail with `TypeError` ("corrupted struct") on Ruby 4.1.0-preview1; the gem now reads the members of each when it loads.

## [0.10.3] - 2026-12-05

### Added

- Precompiled gem for Windows on arm64 (`aarch64-mingw-ucrt`), which installs with no Rust.

### Changed

- The README and CHANGELOG are CC-BY-4.0 instead of CC-BY-SA-4.0, as the gem's code is permissive.

### Fixed

- On Windows, installing from a git source or from the packaged gem under a deep folder (a path past 260 characters) no longer fails to compile with "unable to copy file" from `gcc-ar`: the build uses a short folder of the temporary folder.

## [0.10.2] - 2026-12-04

### Fixed

- A builder made by `Sub.builder` no longer shows `Sub` in `inspect` or `instance_variables`, and a builder subclass that sets its own `@built` no longer raises `TypeError` from `build`.

## [0.10.1] - 2026-12-04

### Added

- Precompiled gems for Linux on x86_64 and arm64 with musl (`x86_64-linux-musl` and `aarch64-linux-musl`), which install with no Rust.

## [0.10.0] - 2026-12-04

### Fixed

- Ractors that each make their first object of a class of the spec, the builders, the parser, or its output at once no longer hang the process.
- An instance of a subclass of a `SpecConfigValue`, `ConfigType`, `SpecConfigType`, `ParseValue`, or `ValueOrigin` variant raised `TypeError` or answered an empty `debug`; it now works wherever its parent's instance does.

### Changed

- **Breaking:** A class method that makes a value (`new`, `default`, `from`, `from_str`, `parse_file` and the other `Spec` readers, `builder`, `Warning.flag`, and the rest) on a subclass answers an instance of that subclass, named or anonymous, where `Spec`, `SpecFlag`, `SpecArg`, the other wrapped classes, the builders, and the renderers answered the parent, and `Warning.flag`, `command`, and `env` answered a `Warning`. `Sub.builder.build` answers a `Sub`. An enum's `default` and `from_str` on a subclass answer the enum's constant where they raised `ArgumentError` or `NameError`, and an error variant's `new` on a subclass answers the subclass with the fields it was given where it raised `TypeError`.

## [0.9.5] - 2026-12-02

### Fixed

- On Windows with Ruby 4.0, a String of `2**31 - 1` bytes, the longest there, no longer ends the process in `Error::FromUtf8Error.new` or raises `ArgumentError` in the constructors that hold a String (`Miette::NamedSource.new`, `Parse::ParseValue::String.new` and `MultiString.new`, `Parse::ValueOrigin::Env.new`, `Spec::Config::SpecConfigValue::String.new`, `Spec::ConfigType::Base::Custom.new`, `Error` variants with text or a path).

## [0.9.4] - 2026-12-02

## [0.9.3] - 2026-12-02

### Fixed

- A spec whose `include` nodes lead back to a file being read, such as a file that includes itself, raises `ArgumentError` naming the files in the cycle, where it ended the process. `Spec.parse_file`, `parse_script`, `parse_script_str`, `parse_str_with_path`, `parse_str_with_path_and_env`, `from_str`, and `parse_spec` check before they read.

## [0.9.2] - 2026-12-02

### Fixed

- A spec nested about 100 `cmd` blocks deep no longer hangs the process when it is read or parsed on a Ruby thread other than the main one, or ends it on Windows. Reading a spec, parsing, rendering, and every other call that walks a spec run on a thread with a 256 MiB stack when the spec nests more than 8 levels, so a spec 16,000 levels deep reads on Linux, macOS, and Windows from any Ruby thread. A spec is freed without recursion.

## [0.9.1] - 2026-12-01

### Fixed

- On Windows with Ruby 4.1, a String of 2 GiB or more, or an Array of `2**31` or more elements, that reaches the gem is read whole, where a length from `2**31` up to `2**32` ended the process and one of `2**32 + N` read as `N`.

## [0.9.0] - 2026-12-01

### Added

- `SpecEnv`, usage's `env` node: an environment variable a command reads that is no flag's or argument's, and `SpecCommand#envs`, which lists them; a spec's root ones are in `spec.cmd.envs`. `Spec::Env` is usage's module `spec::env`.

### Changed

- **Breaking:** `debug` of a `SpecCommand`, and of a `Spec` or `ParseOutput`, which hold commands, lists the field `envs`, as `envs: []`, after `exit_codes`.
- Binds usage-lib 7.5.0, where it bound 7.4.1. A spec reads and writes `env` nodes, at the root and in a command; the man page and Markdown renderers show them, hidden ones left out; `Spec::UnknownEnv.declared_env_names` and `SpecUnknownEnv#unknown` count them as declared; an `include` adds its `env` nodes to the host's instead of replacing them.

## [0.8.1] - 2026-12-01

## [0.8.0] - 2026-12-01

### Added

- `deconstruct_keys` on each `Error::UsageErr` variant with named fields (`InvalidFlag`, `MissingGroup`, `MissingClauseArg`, `VarArgTooFew`, `VarArgTooMany`, `VarFlagTooFew`, `VarFlagTooMany`, `InvalidValue`, and `UnknownEnv`), answering its fields by usage's names, so `in Error::UsageErr::VarArgTooFew(name:, min:)` matches as Rust's `VarArgTooFew { name, min, .. }` does.
- `SpecChoices.run(choices)`, and `SpecChoices.env(choices)` in a build with `unstable_choices_env`, usage's methods `run()` and `env()`, which read the fields `run` and `env`.
- `UsageLib.effective_exit_codes_ref`, `effective_outputs_ref`, and `effective_select_ref`, which usage re-exports at its root.

### Changed

- **Breaking:** `SpecUse` is `Ferro::UsageLib::SpecUse`, as usage re-exports it at its root, where it was `Ferro::UsageLib::Spec::Flagset::SpecUse`. `Spec::Flagset::SpecUse` is still that class, but its `name`, and the text of an instance's `inspect`, are `Ferro::UsageLib::SpecUse`'s.
- **Breaking:** On Unix, the path of `Error::UsageErr::FileError` keeps the bytes of a name that is not UTF-8, in the filesystem's encoding, as the String `Dir` gives for that name, where it held the name's text with U+FFFD for each byte that is not UTF-8.

## [0.7.0] - 2026-12-01

### Changed

- A frozen `Parser` is never used up: `parse`, `explain`, and `explain_refused` read a line at each call, where they raised `FrozenError`, and `Ractor.make_shareable` makes a parser that any Ractor can use. Its setters still raise `FrozenError`.
- A frozen `SpecFlagBuilder`, `SpecArgBuilder`, or `SpecCommandBuilder` is never used up: `build` answers a new value at each call, where it raised `FrozenError`. Its setters still raise `FrozenError`.

### Fixed

- **Breaking:** Sending a `Parser` that is not frozen to another Ractor raises `Ractor::Error` on Ruby 4.1, as usage's `Parser` has no `Clone`; Ruby 4.1 copied it. A frozen `Parser` is still shared.

## [0.6.0] - 2026-11-30

### Added

- Leaving out usage's renderers at install: `--no-default-features` builds none, and `--no-default-features --features=cli-help` keeps the help pages.

### Changed

- **Breaking:** The gem is `ferro-usage_lib`, with `require "ferro/usage_lib"` and the module `Ferro::UsageLib`, where it was `ferro-usage-lib`, with `require "ferro/usage"` and `Ferro::Usage`: the gem takes its name from the crate's package, `usage-lib`, with the underscore RubyGems' naming guide puts between the words of one name. List `ferro-usage_lib` in a Gemfile, with `glob: "gems/usage_lib/*.gemspec"`, choose its features with `bundle config set build.ferro-usage_lib`, and write `Ferro::UsageLib` for `Ferro::Usage`, such as `Ferro::UsageLib::Spec` and `Ferro::UsageLib.spec_flag`; its release tags are `ferro-usage_lib/vX.Y.Z`, and its precompiled gems are named `ferro-usage_lib-X.Y.Z-<platform>.gem`.
- Rendering Markdown releases the GVL, so other threads run during a long render.
- **Breaking:** `FEATURES` lists usage's default features, `docs`, `markdown`, `manpage`, `roff`, and `cli-help`, where they are built, so the default build's is no longer empty.
- **Breaking:** `Parser#parse`, `#explain`, and `#explain_refused` raise `ArgumentError` with usage's panic text for a global flag before a command whose `mount` has a `run` that is not valid shell words, where they raised `Ferro::Usage::Error`.
- **Breaking:** `Docs::Cli.render_help`, `render_help_styled`, and `render_runtime_help` raise `TypeError` for a `long` that is not `true` or `false`, where they rendered the short page.

## [0.5.0] - 2026-11-29

### Added

- `SpecFlag.usage`, `SpecArg.usage`, `SpecCommand.usage`, and `SpecClause.usage`, usage's `usage()` methods, as class methods that take the receiver, since the field of the same name keeps the instance method's place.
- `Ferro::Usage::Miette.miette` and `bail`, usage's `miette!` and `bail!` macros as module functions.
- `Ferro::Usage.bail_parse`, usage's `bail_parse!` macro as a module function over any context that answers `build_err`.

### Changed

- **Breaking:** `ParseValue`, the `Parse::TokenRole` variants, `GoOptions`, `CompleteOptions`, `SdkOptions`, `SdkFile`, and `SdkOutput` compare, `eql?`, and hash by identity, as usage derives no `PartialEq` for them; compare their members or `debug`.
- **Breaking:** `eql?` and `hash` are Ruby's identity for `ValueOrigin::Env` and `DefaultIf`, `SpecConfigValue`, `SpecConfigType` and its `Base::Custom`, `SourceOffset`, `SourceSpan`, `SpecAdmonition`, `SpecChoice`, `SpecChoiceAlias`, `SpecRequiresIf`, `SpecDefaultIf`, `SpecRequiredIfEq`, `Warning`, and `Selector`'s variants, as usage derives no `Hash` for them; `==` still compares by value, so none is a Hash key for its value.
- **Breaking:** `Ferro::Usage::Warn.retain_reached` answers `nil`, as usage's function returns `()`, where it answered the Array it changed.

### Fixed

- The RDoc that RubyGems builds at install includes the spec model in `lib/ferro/usage/spec/` (`SpecArg`, `SpecFlag`, `SpecCommand`, and the rest), which RDoc skipped as a test folder.

## [0.4.0] - 2026-11-29

### Changed

- **Breaking:** `Ferro::Usage.spec_flag` refuses a short flag of one character, a long flag shorter than two bytes, and a long flag whose second byte is inside a character (`"-é"`) with `ArgumentError`, and the text of the panic the macro would raise, where it raised `Ferro::Usage::Error`, `usage panicked: ...`.

## [0.3.0] - 2026-11-29

### Added

- `Ferro::Usage.spec_flag`, `spec_arg`, `spec_cmd`, `defaults`, `shorts`, `longs`, and `aliases`, usage's seven macros as module functions.
- `SpecFlagBuilder.default`, `SpecArgBuilder.default`, and `SpecCommandBuilder.default`, usage's derived `Default` for the builders.

### Fixed

- An unfrozen builder reaches another Ractor as a copy on Ruby 4.1, where it raised `Ractor::Error`.
- `Miette::Error.new` ends a chain of causes where it comes back to an exception already in it, where it looped until memory ran out.
- `Miette::SourceOffset.from`, `Miette::SourceSpan.new`, and `Miette::SourceSpan.from` refuse a number above what a `usize` holds and a String, where they kept both.

## [0.2.0] - 2026-11-29

### Added

- A writer for each public field of the spec model, such as `Spec#name=` and `SpecCommand#flags=`, storing a copy of its argument.
- `.default` for each spec type usage gives `Default`, and `SpecChoice.default` and `SpecChoiceAlias.default`.
- usage's constructors: `Spec::Cmd::SpecExample.new`, `Spec::Cmd::SpecHeading.new`, `SpecExitCode.new`, `SpecChoices.new`, `SpecOutput.new`, `SpecUnknownEnv.new`, `SpecComplete.new`, `SpecGroup.new`, `SpecMount.new`, and `SpecMount.overriding_default`.
- `Spec#restamp`, `Spec#merge`, `Spec#resolve_mount_outputs`, and `Spec.from`, a spec of one command.
- `SpecFlagBuilder`, `SpecArgBuilder`, and `SpecCommandBuilder`, with every builder method usage has, and `SpecFlag.builder`, `SpecArg.builder`, and `SpecCommand.builder`; `build` uses a builder up.
- `Spec#config` and the config model: `Spec::Config::SpecConfig`, `SpecConfigSource`, `SpecConfigFile`, `SpecConfigChoice`, and `SpecConfigProp`, with readers and writers; `SpecConfigFileScope`, `SpecConfigMerge`, and `SpecConfigScope`; `SpecConfigValue` and its variants; and `Spec::ConfigType::Base` and `Spec::ConfigType::SpecConfigType`, with `from_str`, `simplified`, and `is_optional`.
- A writer for each field of `Parse::ParseOutput` and `Parse::TokenBinding`.
- usage-lib's `validation` and `unstable_choices_env` features, chosen at install with `--features`, and `FEATURES`, naming those the extension was built with; with `unstable_choices_env`, `SpecChoices#env=`, `#set_env`, and `SpecArgBuilder#choices_env`.
- `Spec.parse_spec`, which usage deprecates, warning in Ruby's `:deprecated` category.
- usage's builder methods on `SpecExample` (`header`, `help`, `lang`), `SpecComplete` (`run`, `delegate`, `descriptions`), `SpecOutput` (`framing`, `media_type`, `help`, `schema`, `default_output`), and `SpecUnknownEnv` (`allow`), each called with an argument; without one, each reads its field.
- `HelpTemplate::SECTIONS` and `STYLES`, and `HelpTemplate.is_set`, `check`, `substitute`, and `check_style`.
- `Sh.sh` and `Sh.sh_with_env`, which run a `run=` script without holding the GVL.
- `Miette::Error.new`, `msg`, and `from`, which build an error around another.
- `Docs::Markdown::MarkdownRenderer`, with every `with_` method, `config_page`, `config_page_collision`, and `render_spec`, `render_index`, `render_cmd`, `render_arg`, `render_flag`, and `render_config`; `Docs::Markdown::MarkdownTemplate` and `MarkdownTheme`.
- `Docs::Manpage::ManpageRenderer`, with `with_section` and `render`.
- `Complete.complete`, `Complete.complete_init`, and `Complete::CompleteOptions`.
- `Sdk.generate`, `Sdk::Python.generate`, and `Sdk::Typescript.generate`, with `Sdk::SdkLanguage`, `SdkOptions`, `SdkOutput`, and `SdkFile`.
- `Go.generate`, `Go.generate_with_types`, and `Go.is_valid_package`, with `Go::GoOptions` and `Go::ValueType`.

### Changed

- **Breaking:** a spec, flag, argument, parse output, or other model object that a read, a parse, a constructor, or `.default` answers is the caller's own and not frozen; freeze it to share it between Ractors. An unfrozen one reaches another Ractor as a copy, but for a parse output, which usage cannot copy; `dup` of one raises `TypeError`.
- **Breaking:** `dup` and `clone` of a model object copy it, as usage's `Clone` does, where they answered the object itself.
- **Breaking:** every model reader answers a frozen copy, Strings included, so changing what it answers raises `FrozenError`.
- `Parser.new` holds a frozen copy of its spec, so a later change to the spec leaves the parse as it was.

### Fixed

- `Spec#sources` answers each path as UTF-8 text on Windows too, where it was tagged with the filesystem's encoding.

### Removed

- **Breaking:** `Spec#multicall_set`, which usage hides from its API.

## [0.1.0] - 2026-11-29

### Added

- Binds usage-lib 7.4.1.
- `Spec.from_str`, `parse_file`, `parse_script`, `parse_script_str`, `parse_str_with_path`, and `parse_str_with_path_and_env`; `Spec#to_s`, writing the spec as KDL, and `#debug`; `Spec.is_true` and `is_false`.
- `Error::UsageErr`, with a subclass per variant and its fields; `Error::EnumParseError`; and `Error`, raised for a panic inside usage.
- The spec model, frozen and with a reader for each public field: `Spec`'s readers, `is_empty`, `completer`, `for_view`, and `view_for_program`; `SpecCommand` with `find_subcommand`, `all_subcommands`, `effect_of`, and `max_effect`; `SpecFlag` and `SpecArg` with `from_str`, `env_names`, and comparison by name, and `SpecArg.from`; `SpecChoices` with `values`, `matches`, `values_from_run`, and `resolved_values`; `SpecClause`, `SpecComplete`, `Spec::Cmd::SpecExample`, `Spec::Cmd::SpecHeading`, `SpecExitCode`, `SpecGroup`, `SpecMount`, `SpecOutput` with `select_argv`, `SpecUnknownEnv` with `unknown`, `SpecView`, `SpecFlagSet`, and `Spec::Flagset::SpecUse`.
- `SpecAdmonition`, `SpecRequiredIfEq`, `SpecRequiresIf`, `SpecDefaultIf`, `SpecChoice`, `SpecChoiceAlias`, and `Selector::Value` and `Selector::Present` as `Data` values.
- `SpecAdmonitionKind`, `SpecDoubleDashChoices`, `SpecFlagAction`, `SpecCommandEffect`, `Framing`, `UnknownFlags`, and `Spec::DataTypes::SpecDataTypes` as frozen constants.
- `effective_exit_codes`, `effective_outputs`, `effective_select`, `Spec::Output.has_outputs`, and `Spec::UnknownEnv.declared_env_names`, and each `usage::spec` module's path to the classes above.
- `Parser` (also `Parse::Parser`) with `with_env`, `with_mount_outputs`, `without_running_commands`, `parse`, `explain`, and `explain_refused`, each of which uses the parser up; `Parse::Refused`, raised by `explain_refused` with the tokens bound.
- `Parse::ParseOutput`, frozen, with a reader for each public field, `errors`, `is_mounted_flag`, `completion_flags`, `as_env`, and `debug`; `Parse::TokenBinding`; `Parse::TokenRole`, `Parse::ValueOrigin`, and `Parse::ParseValue` and their variants.
- `Ferro::Usage.parse`, `Parse.parse_partial`, `parse_partial_for_completion`, `multicall_basename`, `multicall_applet`, and `available_flags`.
- `Warning` and `WarningKind`, and `Warn.version_reaches`, `compare`, `retain_reached`, and `render`.
- `Docs::Cli.render_help`, `render_help_styled`, and `render_runtime_help`, and `Docs::Cli::Style` with `PLAIN`, `COLOURED`, and `auto`.
- `Miette::Error` (also `Miette::Report`) with `downcast_ref`, `Miette::MietteError`, `Miette::SourceSpan`, `Miette::SourceOffset`, and `Miette::NamedSource`.

[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-usage_lib/v0.15.1...HEAD
[0.15.1]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.15.1
[0.15.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.15.0
[0.14.2]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.14.2
[0.14.1]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.14.1
[0.14.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.14.0
[0.13.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.13.0
[0.12.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.12.0
[0.11.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.11.0
[0.10.4]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.10.4
[0.10.3]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.10.3
[0.10.2]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.10.2
[0.10.1]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.10.1
[0.10.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.10.0
[0.9.5]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.9.5
[0.9.4]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.9.4
[0.9.3]: https://github.com/setdef/Ferro/commit/2ae2faadca5b2759f2ac9ae820a0b29dc4aeac1d
[0.9.2]: https://github.com/setdef/Ferro/commit/a8d0fe0451d4f7f17d52eeb7ae986095f6fb5d35
[0.9.1]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.9.1
[0.9.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.9.0
[0.8.1]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.8.1
[0.8.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.8.0
[0.7.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage_lib/v0.7.0
[0.6.0]: https://github.com/setdef/Ferro/commit/5d05a4b8faea523c539529ce23e6c30d25f23b28
[0.5.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage-lib/v0.5.0
[0.4.0]: https://github.com/setdef/Ferro/commit/c72cc28fdb00038c54f43e3ccd848e52de874fc9
[0.3.0]: https://github.com/setdef/Ferro/commit/b7fe904a018c945317a007b50a6e749a432058b1
[0.2.0]: https://github.com/setdef/Ferro/commit/902d0ab0a9a1da3829f914bb07ca24ed01af56ce
[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-usage-lib/v0.1.0
