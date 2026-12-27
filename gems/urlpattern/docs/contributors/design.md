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
with three functions that take the regular expression type, `parse`,
`pattern_from`, and `parse_constructor_string`, four more that reach
`quirks::EcmaRegexp`, four that reach the `RegExp` impl for
`regex::Regex`, the `parser` module's, `error_std`, which asks the
crate's `Error` for what std's `Error` trait answers, and three wrapped
classes: `Native::Pattern`, which holds a compiled `UrlPattern<regex::Regex>` or
`UrlPattern<EcmaRegexp>`, `Native::CallerPattern`, which holds a
`UrlPattern<Held>` of a caller's own class, and the public
`Quirks::EcmaRegexp`. Each of those three functions takes the regular
expression type by name, `"Regex"` or `"EcmaRegexp"`, and runs the
crate's generic code with that type. `quirks.rs` holds the `quirks_`
functions, which reach the rest of the crate's `quirks` module the same
way: `parse_pattern` and `parse_pattern_as_lib` take the type as those
three functions do, and the `From` conversions take the name Ruby gives
the type a value's regular expressions hold (`Arguments.regexp_kind`).
Values cross as plain Ruby values: an init as the Array of its nine
fields, a component as an Array of its parts, a `quirks` value as the
Array of its fields, and an error as the name of its variant with its
payload, from which `Error.from_native` builds the exception.

`UrlPattern` is a `Data` class of eight `Component`s, as the table's
public-fields row has it (`src/lib.rs:290-300`). A match compiles no
regular expression because each `UrlPattern` holds, in an instance variable
it sets before `Data` freezes it, the `Native::Pattern` or `Native::CallerPattern` it was parsed
into, or one that `Native.pattern_from` builds from its eight components
when a caller made the value by hand or with `with`. The native value is
a cache: it changes nothing a caller can observe, since `exec` runs the
crate's own `UrlPattern::exec` on a value built from the same fields.

A keyword of `new` that carried the cache in would have been public to every
caller, and compiling again what a parse already compiled would have cost
every parse, so `from_native` sets the cache by a private path before
`initialize` (the comment in `from_native` says how).

## The crates

`ext/ferro_urlpattern_dylib` is a Rust `dylib` that depends on urlpattern
from crates.io, re-exports it, and defines the Ruby objects that stand for
its types ("Wrapped types"). `ext/ferro_urlpattern` is the extension Ruby
loads, a `cdylib`, for the reasons ferro-rb_sys's design document gives for
the same pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_urlpattern_core` is the part of the native layer
that calls nothing in Ruby, an rlib: it catches urlpattern's panics, holds
the refusals of the inputs urlpattern panics on, reads the `Debug` text of
the variants no code outside the crate can name, and asks what std's
`Error` answers. Its unit tests drive urlpattern's real panics and errors
in a test binary that links nothing of Ruby's. The extension can't have
such tests, since it links magnus's shared library, which leaves Ruby's C
API for the process to supply (#554). Test hooks, the other way to keep
them, would put code in the extension that no caller of the gem runs.

urlpattern uses url, regex, and icu_properties, whose gems hold them as
shared libraries, so `ferro_urlpattern_dylib` takes each from its gem's
library by depending on that library's crate and referring to it, and the
crates below those come from their gems' libraries through them, as memchr
comes from ferro-memchr's through regex's. serde and
serde_core, which only urlpattern uses, are in this gem's library with it.
`extconf.rb` copies the library crates of every gem `needs.yml` lists into
`ext/`, and the patched magnus into `vendor/magnus_magnus`, and the gem
carries none of their libraries. `lib/ferro/urlpattern.rb` requires those
gems before the extension, on every system.

## Wrapped types

The types behind `Native::Pattern`, `Native::CallerPattern`,
`Native::Call`, and `Quirks::EcmaRegexp` are defined in
`ferro_urlpattern_dylib`, so that a process holds one type record for each,
and every Ferro gem's extension that uses the library takes the values this
gem makes as urlpattern's
([ADR 010](../../../../docs/contributors/adr/010.md)).
`test/test_sharing.rb` builds another extension against the library and
passes a pattern and an `EcmaRegexp` both ways. What a type holds is public
to the crates that link the library; the methods Ruby calls stay in the
extension. `caller.rs` is in the library whole, since `Native::Call` and
`Native::CallerPattern` hold what its `Held` does.

## A Url crosses as itself

ferro-url's library holds url and `NativeUrl`, the wrapped value of a
`Ferro::Url::Url` ([ADR 010](../../../../docs/contributors/adr/010.md)), so
the extension takes the `NativeUrl` a Ruby `Url` holds and copies its `Url`
under the lock ferro-url changes it under, and answers a `Url` as a new
`NativeUrl`. Ruby's half reaches the `NativeUrl`, and puts one into a new
`Url`, by two methods ferro-url keeps private (`Arguments.native_url` and
`url_of`). That is safe only because the gem requires ferro-url at one exact
version. The text of a URL would cross too, since url parses it back, but it
would be a second parse, and no crate's value crosses between gems as text
(#470).

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is
  `@rpath/libferro_urlpattern_dylib.dylib`, and the extension carries an
  rpath of `@loader_path`.
- Windows: `lib/ferro/urlpattern.rb` adds the extension's folder to the DLL
  search, with ferro-std's `DllFolders`, before it requires the extension.

## A gem that uses ferro-urlpattern

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-urlpattern and
without it. Such a gem uses every gem `needs.yml` lists, and does for each
what its design document lists. For urlpattern it:

- holds `ferro_urlpattern_dylib` at `ext/ferro_urlpattern_dylib`, the path
  it has here, since Cargo hashes a path into the names of the wrapped
  types' symbols, copied from the ferro-urlpattern it requires with
  ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_urlpattern_dylib` and refers to it in its code;
- locks urlpattern and every crate below it at the versions this gem's
  `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain; and
- requires ferro-urlpattern at its exact version, and requires
  `ferro/urlpattern` before its extension.

## What the table does not settle, as built

| Construct | Built as | Why |
|---|---|---|
| a field named `hash` | a `Data` member, whose reader is Ruby's `hash`; read with `to_h.fetch(:hash)`; `UrlPattern.hash(pattern)` is the crate's method, told apart from `Class#hash` by arity | Ruby's `Hash`, `Set`, and `uniq` call `hash`, and a member of that name makes them raise `TypeError` |
| `Component#regexp`, a `Result<Regex, Error>` | the reader answers the pattern's text, or raises `Error::RegExp`; `to_h` shows `nil` for the error | the `Result` row, applied to a field; a `regex::Regex` is its pattern, as `Regex::as_str` and `Regex::new` round-trip it, where a Ruby `Regexp` would claim Onigmo's syntax |
| `UrlPatternComponentResult#groups`, a `HashMap` | a `Hash` of the keys the crate's `groups` holds, in the order of the component's `group_name_list` | Rust's `HashMap` has no order, and the pattern's names are the order a reader expects. The crate zips the names with the captures, so a name past the last capture, which a pattern made with `with` can have, is not a key (`src/component.rs:79-91`) |
| `debug` of a `UrlPatternComponentResult`, whose `groups` the crate prints from a `HashMap` | the groups go into a Rust `HashMap` and the crate prints it, so with more than one group the text's order is Rust's and can differ between calls | the translation table's `Debug` row asks for the crate's text exactly; sorting the groups would print text the crate never prints |
| `debug` of each `Error` variant | written in Ruby as the derive prints it, `Tokenizer(InvalidName, 1)`, with Rust formatting each String (`Native.debug_string`); a Rust test pins the layout against the crate's own errors | `TokenizerError`, `ParserError`, and `TokenType` are public in private modules, so no code outside the crate can name a variant to build the value and format it, as the other `debug` methods do |
| `UrlPatternInit#base_url` and `UrlPatternMatchInput::Url`, which hold a `url::Url` | a `Ferro::Url::Url`, which crosses as url's `Url` (see "A Url crosses as itself") | the crate's own API names url's type, so a Rust caller always has url; ferro-url binds it |
| `Error::Url(url::ParseError)` | the payload is the matching `Ferro::Url::ParseError` | the same reason |
| the payloads of `Error::Tokenizer` and `Error::Parser`, public types in the private modules `error` and `tokenizer` | serde's default form: `:InvalidName`, `{InvalidRegex: "..."}`, `{DuplicateName: "a"}`, `{ExpectedToken: [:Close, :End, ""]}`, with `TokenType` as Symbols | the hidden-item row says a value the API hands out is bound by what the gem answers for it; the Rust `Debug` text is the one fact reachable, and `native/lib.rs` parses it |
| std's `Error` on `Error` (`src/error.rs:35`), an empty impl | `description` and `source` on `Error`, which every variant inherits, answered by `Native.error_std` from the crate's own `Error::BaseUrlRequired` | the impl is one for all six variants, and `Tokenizer` and `Parser` hold types that sit in private modules, so no code outside the crate can build one; a Rust test drives all six, the last two as the crate's own refusals, and fails if a release makes one answer differently. `cause` is Ruby's, as the std `Error` row has it |
| serde's `Serialize` and `Deserialize` on `UrlPatternOptions`, `RegexSyntax`, and the `quirks` types | dropped | they reach only Rust's serde, as in ferro-url and ferro-usage_lib |
| `regex::Regex` as a type argument, the default `R` | `String`, the class of the values that stand for a `Regex` | the type-parameter row gives the class whose instances implement the trait, and a `Regex` is its pattern String |
| the `RegExp` impl for `regex::Regex` (`src/regexp.rs:23-47`) | `RegExp`, a module of refinements: `String.syntax` and `String.parse` refine String's singleton class, and `String#matches` and `#pattern_string` refine String, each compiling the text into the crate's `Regex` for each call; text that does not compile raises `ArgumentError`, as a component's does | see "The trait's methods on a String" |
| `quirks::EcmaRegexp`, which has private fields and no `Clone` (`src/quirks.rs:178`) | a frozen `Quirks::EcmaRegexp` that wraps an `Arc<EcmaRegexp>`; the native pattern is a `UrlPattern<Ecma>`, whose `RegExp` methods answer what `EcmaRegexp`'s do | a component Ruby holds and the pattern compiled from it must hold one value, and Rust cannot copy one; no method changes it, so sharing it is not observable, and the pattern holds no Ruby object, so the collector has nothing to find |
| `R` of `Component`, `Matcher`, and `InnerMatcher`, types with no default | no keyword: the `regexp` value is a String or a `Quirks::EcmaRegexp`, and `UrlPattern.new` refuses a component of the wrong type with `TypeError` | a Rust struct literal does not name `R`: Rust infers it from the `regexp` field's value, so in Ruby the value carries it, and the const-generic row gives a type a parameter only where Rust names the type |
| `R` in `UrlPattern.new` and `with` | no keyword: the components' regular expressions give it, `Quirks::EcmaRegexp` if one of them is one, else `String`, and the native layer refuses the other type with `TypeError` | a Rust struct literal and struct update infer `R` from the fields, and `Data#with` calls `new` with the members alone, so it keeps `R` with no code of the gem's |
| `debug` of `Component`, `Matcher`, `InnerMatcher`, and `UrlPattern`, which the crate derives only for an `R` that implements `Debug` (`src/component.rs:18`, `src/matcher.rs:4`, `:14`, `src/lib.rs:289`) | `debug` is defined on each class. A value that holds a `Quirks::EcmaRegexp` or an object of a caller's class answers `false` to `respond_to?(:debug)`, and its `debug` raises the `NoMethodError` Ruby raises for a method an object lacks (`DebugOnRegex`). A value that holds no regular expression, or only a `String`, answers the text of the crate's value with `regex::Regex` for `R` | the const-generic row has a method Rust gives only some parameters exist only on those values, and a Ruby class can't define a method on some of its instances, so `respond_to?` and the raise stand in for the absence, and the RDoc says so as a difference Ruby forces. A value with no regular expression has no `R` but the default, as `Matcher#matches` has it, and a pattern builds the crate's `UrlPattern<Regex>` from its components for each call |
| the items of the `parser` module, `FULL_WILDCARD_REGEXP_VALUE`, `Options`, `PartType`, `PartModifier`, `Part`, and `parse_pattern_string` | named as the crate names them, in `Ferro::Urlpattern`, with no `Parser` module, as `Component` and `Matcher` have none for `component` and `matcher`; `parse_pattern_string` is a function of `Ferro::Urlpattern` | the names row keeps the crate's names, and the gem has one namespace for the public modules it binds |
| the constant and the presets, `FULL_WILDCARD_REGEXP_VALUE`, `Options.default`, `.hostname`, `.pathname`, and `PartModifier#to_s` | read from the crate when the gem loads or when called, never written out in Ruby | a crate release that changes one changes the gem, and a second copy has nothing to drift from |
| `PartType` and `PartModifier`, fieldless enums that derive neither `Clone` nor `Copy` | classes whose four values are frozen constants, as `RegexSyntax`'s two are; `dup`, `clone`, and `Marshal.dump` raise `TypeError` ("can't copy ...: urlpattern's PartType is not Clone") | the no-`Clone` row asks for `dup` and `clone` to raise; `Marshal.dump` raises as it does for ferro-url's values with no `Clone`, since a Marshal copy would be a copy Rust cannot make; the derived `PartialEq` is the identity of a constant |
| the `Fn(&str) -> Result<String, Error>` closure of `parse_pattern_string` | a block or a callable, not both, answering a String; an exception it raises, of any class, a `throw`, or a `break` reaches the caller unchanged once the crate returns | the closure row and the `Result` row. The crate's `Error` cannot hold a Ruby exception, so the first one is kept on the stack and the closure answers the crate an `Err` for it, which stops the crate at its next call; no frame of the crate is unwound |
| the items of the `quirks` module | in `Ferro::Urlpattern::Quirks`, unlike those of `component`, `matcher`, and `parser` | `quirks` repeats the root's names (`UrlPatternInit`, `UrlPattern`, `Matcher`, `InnerMatcher`) for other types, and a Ruby module holds one constant per name |
| `quirks::StringOrInit::String`, a variant named as Ruby's `String` | the class `Quirks::StringOrInit::String`; inside `StringOrInit`, the gem's code and signatures write Ruby's class as `::String` | the names row keeps the crate's names, and the variant's constant hides Ruby's only inside its module |
| `quirks::Inputs`, a type alias of the tuple `(StringOrInit, Option<String>)` | no constant; `process_match_input` answers an Array of the two, and the signatures name the type `Quirks::inputs` | the tuple row makes a tuple an Array, and Ruby has no class for an Array of two things for a constant to name |
| the `From` impls of `UrlPatternComponent`, `quirks::Matcher`, and `quirks::InnerMatcher`, from a value of any `R` | `from` on each, taking the Ruby `Component`, `Matcher`, or `InnerMatcher` of any regular expression type, whose `R` its regular expressions give; the native layer builds the crate's value of that `R` and runs the crate's impl | the From row; a Ruby value holds no `R` but its regular expressions' class, as `UrlPattern.new` takes it, and running the crate's impl keeps which text a failed regular expression becomes, and the call into a caller's `pattern_string`, the crate's |
| `quirks`'s re-exports `pub use crate::Error` and `pub use crate::component::Component` | the constants `Quirks::Error` and `Quirks::Component`, naming the root's classes | a Rust caller can name `urlpattern::quirks::Error`, and a constant that names the same class adds nothing the crate lacks, as ferro-usage_lib's `Report = Error` names its alias |
| a delimiter that is not ASCII, in an `Options` | accepted by `new`; refused with `ArgumentError` by the three calls that reach the crate's assertion (see below) | a Rust caller builds such an `Options` without a panic, and the crate asserts only when it escapes the delimiter |
| `Matcher::matches` on a Ruby `Matcher` | each call makes the crate's `Matcher<R>` from the Ruby matcher's fields, with the `R` its regular expression gives (`String` when it holds none), and a `String` regular expression is compiled again by each call | a Ruby `Matcher` holds the regular expression's text, or the caller's object, where Rust's holds a compiled `Regex`, and a `Matcher` made by hand has no compiled one to reuse |

## The trait's methods on a String

A Rust caller who brings `RegExp` into scope calls its four methods on a
`Regex`, as in `component.regexp?.matches(text)`, and the gem's value for
a `Regex` is a String. `using Ferro::Urlpattern::RegExp` gives String those
methods where the caller asks for them, as the trait row and the
extension-trait row of translation.md have it. The options that lost:

- **A class of the gem's for `Regex`**, which `Component#regexp` would
  answer and `regexp:` would take. Its name would be the regex crate's,
  which the urlpattern crate does not give, and the row for another
  crate's trait gives another crate's type no class; it would also change
  the class of a value 0.1.0 answers, a breaking change.
- **`Quirks::EcmaRegexp` for the default too.** It is another type of the
  crate's, whose methods answer what `EcmaRegexp`'s do: another syntax, no
  check without `force_eval`, and no `Regex` behind it.
- **Ruby's `Regexp`.** The table's `Component#regexp` row gives why a
  `Regex` is not one: Onigmo reads another syntax, so its methods would
  not answer the crate's.
- **Functions of the gem that take the String**, as Rust's fully qualified
  `RegExp::matches(&regex, text)`. They change no core class, but code that
  calls the trait's methods on a value of any regular expression type, as
  the crate's generic code does, would have to tell a String from the rest,
  where with the refinement it calls `matches` on each.
- **Two modules,** one refining String and one its singleton class. A caller
  would write two `using` lines for one `use`, and one module would need a
  name the crate does not have. RBS parity reads a module that refines a
  class and its singleton class by the kind of each refinement
  (`tasks/rbs_parity.rb`), so one module passes it.

The text is compiled on each call because a String holds no compiled
`Regex`, and caching one per String would hold memory for every String a
caller ever matched. The gem's own default path never calls these methods:
a pattern compiled with `String` holds the crate's `Regex` natively, and a
refinement is in force only in the files that use it, so neither the
native layer nor `Arguments` sees it.

## A caller's own class

`ext/ferro_urlpattern_dylib/src/caller.rs` implements the crate's `RegExp` for
`Held`, a caller's object, by calling its Ruby methods. Its comments give
the sources for each step; what follows is why it is shaped this way.

- **The class lives in fiber-local storage.** `syntax` and `parse` have no
  receiver, so they read the class from a `Native::Call` that
  `caller::in_call` stores for the length of the crate call, and puts the
  previous one back after, so a call inside a callback gets its own. A Rust
  `thread_local` would be shared by every fiber on the thread: a caller's
  method that resumes another fiber, as `Enumerator#next` does, could let
  that fiber's call read this one's class, and a fiber collected while
  suspended would leave its entry behind. Ruby code can read and replace
  the key, so nothing in it is trusted for memory: a replaced `Call` can
  only call a different class.
- **A raise leaves the crate by unwinding.** A caller's method runs under
  magnus's `rb_protect`, so its exception, `throw`, or kill comes back as an
  `Error`; the callback keeps it in a `thread_local` and unwinds to
  `crate_call` with a `Raised` payload. No Ruby code runs between the two,
  so no fiber can reach the slot meanwhile, and magnus raises the `Error`,
  or jumps with its tag, once the crate's frames are gone. Answering the
  crate a made-up value instead would let it run on with a regular
  expression that does not exist.
- **The crate borrows copies the pattern owns.** `matches` and
  `pattern_string` answer borrows of the text, and a Ruby method answers a
  new String, so each `Held` keeps the copies it lends, and the one
  `unsafe` block in the crate gives them the borrow's lifetime. A copy in the
  `Call` would not do, since Ruby code can replace the `Call`. `Active`
  counts the calls running on a pattern, and drops the copies when the
  count returns to zero; a slice of the text would not do either, since a
  capture of the caller's need not be part of it.
- **The pattern marks what it holds.** `Native::CallerPattern` marks each
  caller's object, pinned, since the copies the Ruby components hold are not
  the ones the pattern calls once compaction moves them; a test compacts
  the heap and matches. While the crate parses, the `Call` holds every
  object `parse` made, wherever the crate keeps it.
- **A matcher made for one call stays on the stack.** `Matcher#matches` builds
  the crate's `Matcher` with the caller's object in it, and the frame that
  calls the crate keeps it, where the collector finds the object and does not
  move it, since no `CallerPattern` marks this one.
- **The GVL stays held.** Ruby methods need it, and translation.md says why
  releasing it around the crate and taking it back for each callback is not
  sound. Another thread may match the same pattern while a callback has
  released the GVL itself; the crate only reads the pattern.

What it does not do: a fiber that is collected while it waits inside a
callback never ends its call, so the pattern it was matching keeps the
copies it lent until the pattern is collected.

## Ractors

Ruby decides whether a wrapped value may be shared between Ractors by its
type, not by each instance, so a pattern compiled with a caller's class has a
class of its own, `Native::CallerPattern`. It holds the caller's Ruby
objects, which no other Ractor may reach, and a `Cell` that counts the calls
running on it, so it is neither `Send` nor `Sync`, and it is not
`frozen_shareable`. `Native::Pattern` holds a `UrlPattern<regex::Regex>` or a
`UrlPattern<Ecma>`, which are `Send` and `Sync` and not `Clone`, so it is
`frozen_shareable`, as the translation table's Ractor row has it. The build
asserts `Send` and `Sync` for it and for `Ecma`, so a release of urlpattern or
regex that took either away fails the build.

A `UrlPattern` is frozen, and its native value is not, until
`Ractor.make_shareable` freezes it with the rest: the gem adds no hook that
copies one, since a copy would be a pattern the crate has no way to make
(`UrlPattern` derives only `Debug`). So `Ractor.new(pattern)` with no
`make_shareable` first is refused, as the row has it for a value that is not
frozen. `test_ractor.rb` pins each of the three kinds of pattern.

## Inputs urlpattern panics on

Every call into the crate runs under `catch_unwind`, and a panic raises
`Ferro::Urlpattern::Error` as "urlpattern panicked: ...". The suite runs
the crate's own test cases, and no input in them panics. The public
panics known are one assertion, `assert!(input.is_ascii())` in
`Options::escape_regexp_string` (`src/parser.rs:76-78`), reached by three
calls, which the gem refuses first with `ArgumentError` and the
assertion's own text, `assertion failed: input.is_ascii()`:

- `Options#escape_regexp_string`, given text that is not ASCII;
- `Options#generate_segment_wildcard_regexp`, whose delimiter the crate
  escapes with it (`src/parser.rs:108-122`);
- `parse_pattern_string`, which calls the second to build the segment
  wildcard before it reads the pattern string (`src/parser.rs:385`).

The last two panic only for a delimiter that is not ASCII, which `Options`
accepts, as a Rust struct literal does. `parse_pattern_string` refuses it
before it calls the callback. `ferro_urlpattern_core`'s tests drive the
real panic for
each route, and compare the `char::is_ascii` check the gem makes with where
the crate panics. A fuzz of `parse_pattern_string` with 400,000 random
strings of pattern syntax and non-ASCII text, run on macOS against
urlpattern 0.6.0 under the three presets, a non-ASCII prefix, and a prefix
of two characters, found no other panic.

## What the gem does not bind

The gem binds the root of the crate, `Error`, `UrlPatternOptions`,
`UrlPatternInit`, `UrlPattern`, `UrlPatternMatchInput`, `UrlPatternResult`,
and `UrlPatternComponentResult`, and `RegexSyntax`, `Component`, `Matcher`,
and `InnerMatcher` from the public modules `component`, `matcher`, and
`parser`, and `Options`, `PartType`, `PartModifier`, `Part`,
`parse_pattern_string`, and `FULL_WILDCARD_REGEXP_VALUE` from `parser`, and
the `RegExp` trait from `regexp`, for a caller's class and in its impl for
`regex::Regex`, and `EcmaRegexp`, `UrlPatternInit`, `StringOrInit`,
`process_construct_pattern_input`, `Inputs`, `process_match_input`,
`MatchInput`, `parse_match_input`, `UrlPatternComponent`, `Matcher`,
`InnerMatcher`, `UrlPattern`, `parse_pattern`, `parse_pattern_as_lib`,
and the re-exports `Error` and `Component` from `quirks`, with
`regex::Regex`, `EcmaRegexp`, or a caller's own class as `R`, and the
`Debug` text of each type that derives it as `debug`. Serde's `Serialize` and `Deserialize` are dropped, as the table above says.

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
of a file whose license the crate's does not state. It turns each case's
pattern into an init and its input into a match input with the `Quirks`
functions, as the crate's test does.
