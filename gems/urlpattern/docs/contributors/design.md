<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-urlpattern

ferro-urlpattern binds urlpattern 0.6.0. This document holds what spans the
gem's files: how the Ruby and Rust halves share the work, the choices where
the translation table gives no row, and what the gem does not yet bind.
Each function's reasons are in its comments, and the contract a caller
relies on is in `sig/`. Citations are `file:line` in urlpattern 0.6.0.

## How the halves divide the work

Ruby holds the public API, and the extension a private `Native` module
with three functions, `parse`, `pattern_from`, and
`parse_constructor_string`, four more that reach `quirks::EcmaRegexp`, and
two wrapped classes: `Native::Pattern`, which holds a compiled
`UrlPattern<regex::Regex>` or `UrlPattern<EcmaRegexp>`, and the public
`Quirks::EcmaRegexp`. Each of the three takes the regular expression type
by name, `"Regex"` or `"EcmaRegexp"`, and runs the crate's generic code
with that type. Values cross as plain Ruby values: an init as the Array
of its nine fields, a component as an Array of its parts, and an error as
the name of its variant with its payload, from which `Error.from_native`
builds the exception.

`UrlPattern` is a `Data` class of eight `Component`s, as the table's
public-fields row has it (`src/lib.rs:290-300`). A match compiles no
regular expression because each `UrlPattern` holds, in an instance variable
it sets before `Data` freezes it, the `Native::Pattern` it was parsed
into, or one that `Native.pattern_from` builds from its eight components
when a caller made the value by hand or with `with`. The native value is
a cache: it changes nothing a caller can observe, since `exec` runs the
crate's own `UrlPattern::exec` on a value built from the same fields.

## What the table does not settle, as built

| Construct | Built as | Why |
|---|---|---|
| a field named `hash` | a `Data` member, whose reader is Ruby's `hash`; read with `to_h.fetch(:hash)`; `UrlPattern.hash(pattern)` is the crate's method, told apart from `Class#hash` by arity | Ruby's `Hash`, `Set`, and `uniq` call `hash`, and a member of that name makes them raise `TypeError` |
| `Component#regexp`, a `Result<Regex, Error>` | the reader answers the pattern's text, or raises `Error::RegExp`; `to_h` shows `nil` for the error | the `Result` row, applied to a field; a `regex::Regex` is its pattern, as `Regex::as_str` and `Regex::new` round-trip it, where a Ruby `Regexp` would claim Onigmo's syntax |
| `UrlPatternComponentResult#groups`, a `HashMap` | a `Hash` in the order of the component's `group_name_list` | Rust's `HashMap` has no order, and the pattern's names are the order a reader expects |
| `UrlPatternInit#base_url` and `UrlPatternMatchInput::Url`, which hold a `url::Url` | a `Ferro::Url::Url`, recognized by its class's name and crossing as its text; the gem depends on ferro-url, and a test fails when the two lock different versions of url | the crate's own API names url's type, so a Rust caller always has url; ferro-url binds it |
| `Error::Url(url::ParseError)` | the payload is the matching `Ferro::Url::ParseError` | the same reason |
| the payloads of `Error::Tokenizer` and `Error::Parser`, public types in the private modules `error` and `tokenizer` | serde's default form: `:InvalidName`, `{InvalidRegex: "..."}`, `{DuplicateName: "a"}`, `{ExpectedToken: [:Close, :End, ""]}`, with `TokenType` as Symbols | the hidden-item row says a value the API hands out is bound by what the gem answers for it; the Rust `Debug` text is the one fact reachable, and `native/lib.rs` parses it |
| serde's `Serialize` and `Deserialize` on `UrlPatternOptions`, `RegexSyntax`, and the `quirks` types | dropped | they reach only Rust's serde, as in ferro-url and ferro-usage_lib |
| `regex::Regex` as a type argument, the default `R` | `String`, the class of the values that stand for a `Regex` | the type-parameter row asks for the class whose instances implement the trait, and a `Regex` is its pattern String |
| `quirks::EcmaRegexp`, which has private fields and no `Clone` (`src/quirks.rs:178`) | a frozen `Quirks::EcmaRegexp` that wraps an `Arc<EcmaRegexp>`; the native pattern is a `UrlPattern<Ecma>`, whose `RegExp` methods answer what `EcmaRegexp`'s do | a component Ruby holds and the pattern compiled from it must hold one value, and Rust cannot copy one; no method changes it, so sharing it is not observable, and the pattern holds no Ruby object, so the collector has nothing to find |
| `R` of `Component`, `Matcher`, and `InnerMatcher`, types with no default | no keyword: the `regexp` value is a String or a `Quirks::EcmaRegexp`, and `UrlPattern.new` refuses a component of the wrong type with `TypeError` | a Rust struct literal does not name `R`: Rust infers it from the `regexp` field's value, so in Ruby the value carries it, and the const-generic row gives a type a parameter only where Rust names the type |
| `R` in `UrlPattern.new` and `with` | no keyword: the components' regular expressions give it, `Quirks::EcmaRegexp` if one of them is one, else `String`, and the native layer refuses the other type with `TypeError` | a Rust struct literal and struct update infer `R` from the fields, and `Data#with` calls `new` with the members alone, so it keeps `R` with no code of the gem's |

## Inputs urlpattern panics on

Every call into the crate runs under `catch_unwind`, and a panic raises
`Ferro::Urlpattern::Error` as "urlpattern panicked: ...". The suite runs
the crate's own test cases, and no input in them panics. The one public
panic known is `Options::escape_regexp_string` on text that is not ASCII
(`src/parser.rs:76-78`), which the gem does not bind.

## What the gem does not yet bind

The gem binds the root of the crate, `Error`, `UrlPatternOptions`,
`UrlPatternInit`, `UrlPattern`, `UrlPatternMatchInput`, `UrlPatternResult`,
and `UrlPatternComponentResult`, and `RegexSyntax`, `Component`, `Matcher`,
and `InnerMatcher` from the public modules `component`, `matcher`, and
`parser`, and `EcmaRegexp` from `quirks`, with `regex::Regex` and
`EcmaRegexp` as `R`. These public items of urlpattern 0.6.0 remain unbound, as
unfinished work, and each has an issue:

| Item | Citation |
|---|---|
| the `RegExp` trait for a caller's own class, as `regexp:` and the leading class argument | `src/regexp.rs:3-24` |
| the rest of the `quirks` module: `UrlPatternInit`, `StringOrInit`, `process_construct_pattern_input`, `UrlPattern`, `UrlPatternComponent`, `Matcher`, `InnerMatcher`, `parse_pattern` and `parse_pattern_as_lib` with their leading class argument, `Inputs`, `process_match_input`, `MatchInput`, `parse_match_input` | `src/quirks.rs:9-176`, `:207-310` |
| the `parser` module: `FULL_WILDCARD_REGEXP_VALUE`, `Options` and its methods, `PartType`, `PartModifier`, `Part`, `parse_pattern_string` | `src/parser.rs:12-420` |
| `Matcher#matches` | `src/matcher.rs:44-95` |
| `debug`, the crate's `Debug` text, for each type that derives it | the derives of each type |
| `Error::BaseUrlWithInit`, which only the `quirks` functions raise | `src/quirks.rs:50-55` |

The public functions of the private modules `canonicalize_and_process`,
`constructor_parser`, and `tokenizer` are not part of the crate's public
API: no caller outside the crate can reach them.

## Cargo features

urlpattern has no features (`Cargo.toml`, no `[features]` table).

## Tests

`test_conformance.rb` runs the crate's own cases, its
`src/testdata/urlpatterntestdata.json`, which it takes from the URLPattern
standard's web platform tests, as the crate's `test_cases` does
(`src/lib.rs:872-1033`). It reads the file from the crate's source in
Cargo's registry, found with `cargo metadata`, so the gem carries no copy
of a file whose license the crate's does not state. Its Ruby counterparts
of the `quirks` steps that turn a String into an init or a match input stand
in the test, since `quirks` is unbound.
