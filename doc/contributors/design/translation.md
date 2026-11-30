<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Translating a Crate to Ruby

A Ferro gem mirrors its crate one to one ([`repository.md`](repository.md)).
Fidelity to the crate comes first, then what Ruby the language can
express, then Ruby culture, as AGENTS.md's design precedence orders them.
A gem differs from its crate only where Ruby cannot do what Rust does:
Rust constructs with no Ruby meaning are translated, never ported. This document holds the
translations every gem makes, so that each gem makes them the same way.

## The table

| Rust | Ruby |
|---|---|
| crate `arboard` | gem `ferro-arboard`, `require "ferro/arboard"`, module `Ferro::Arboard` |
| crate with a hyphen, `notify-rust` | gem `ferro-notify-rust`, `require "ferro/notify_rust"`, module `Ferro::NotifyRust`: the require path and module follow Cargo's library name, `notify_rust`, not RubyGems' hyphen-to-slash habit, which would invent a nesting the crate lacks ([`notify-rust.md`](gems/notify-rust.md), "Names") |
| crate whose package and library names differ, `usage-lib` with `[lib] name = "usage"` | gem `ferro-usage-lib`, folder, task names, commit scope, and tags `usage-lib`, as the package is named; `require "ferro/usage"`, module `Ferro::Usage`, and extension `ferro_usage`, as Rust code names the library ([`gems/usage-lib.md`](gems/usage-lib.md), "Names") |
| type, method, and variant names | kept: `Clipboard#get_text`, `ImageData`, `Error::ContentNotAvailable` |
| `Result<T, E>` | returns `T`, or raises |
| `Result<T, String>`, an error that is only a message | raises `RuntimeError` with the message, as Ruby's `raise "text"` does: the crate gives the error no type, so the gem invents none ([`gems/usage-lib.md`](gems/usage-lib.md), "Errors that are only a message") |
| an error enum | an exception class per variant under the crate's `Error < StandardError`, with the crate's `Display` text as the message |
| an error type that derives `PartialEq` (url's `ParseError`, idna's `ProcessingError`) | the equality rows below govern it. `==` compares as the derive does, by class and fields, not as `Exception#==`, which also compares messages and backtraces. An error type that derives no `PartialEq` keeps `Exception#==`, which is Ruby's own `==` for an exception, and its `eql?` and `hash` stay Ruby's |
| `Option<T>` | `T` or `nil` |
| `String`, `&str`, `Cow<str>`, `impl Into<Cow<str>>` | `String` |
| `Vec<u8>`, `&[u8]`, `Cow<[u8]>` | binary `String` |
| `PathBuf`, `&Path`, `impl AsRef<Path>` | `String` |
| a struct with public fields | `Data.define`. `Data` gives `==`, `eql?`, and `hash` by value, which the equality rows below allow only where the crate derives what they follow, so a class whose crate derives no `PartialEq` defines all three as Ruby's identity (`equal?`, and `Kernel#hash`), and one whose crate derives `PartialEq` without `Hash` (or without `Eq`) keeps `Data`'s `==` and defines `eql?` and `hash` as Ruby's identity. A `Data` class that follows the crate's `PartialEq`, `Eq`, and `Hash` adds nothing |
| a struct that is `#[non_exhaustive]` or has a private field, and that the crate takes back into itself (usage's `Spec`, `SpecFlag`, `SpecCommand`) | a class that wraps the native value, with a reader and a writer (`name=`) per public field. An object a function, a constructor, or `Default` answers is the caller's own and not frozen, as Rust's owned value is. A reader answers a frozen copy, deeply, so Ruby code that reads like Rust's place expression (`spec.cmd.help = x`) raises `FrozenError` where it would otherwise change a copy and lose the change; the caller copies with `dup`, changes the copy, and writes it back. A writer stores a copy of its argument, since Rust's move leaves nothing Rust code can see aliased. `dup` and `clone` copy the value as the crate's `Clone` does; it compares as the crate's impl compares (`PartialEq` and `Hash`, or Ruby's identity where the crate has none). `Data.define` would drop the hidden state and give it `with` and a constructor from its fields, which Rust code outside the crate cannot write ([`gems/usage-lib.md`](gems/usage-lib.md), "Owned values") |
| a borrowing builder (`clipboard.get().text()`) | an object that holds its clipboard: `clipboard.get.text` |
| an owning builder (`SpecFlag::builder().long("verbose").build()`), each method taking `mut self` and answering `Self` | an object whose methods change it and answer it, so a chain reads as Rust's; the terminal method that takes `self` and answers another type (`build`) uses the builder up, as the consumed-value row has it ([`gems/usage-lib.md`](gems/usage-lib.md), "Builders") |
| a builder method and a public field of one name (usage's `SpecExample::header`) | one method, told apart by arity: no argument reads the field, one argument is the builder; where both take none, the field wins and the builder's whole effect is the writer ([`gems/usage-lib.md`](gems/usage-lib.md), "A field and a method of one name") |
| a method and a public field of one name that both take no argument (usage's `SpecFlag::usage`) | the field keeps the name on the instance; the method is a class method that takes the receiver, as Rust's fully qualified call `SpecFlag::usage(&flag)` spells it, so the crate's name stays and nothing is invented |
| `Default` | `Klass.default`, a value of the caller's own; `new` only where the crate has `new` ([`gems/usage-lib.md`](gems/usage-lib.md), "Default, new, and constructors") |
| lifetimes, `Send`/`Sync` bounds | dropped; documented where they change behavior |
| a method that only turns a borrowing type into an owning one (`to_owned` on url's `Host<&str>`, time's `FormatDescriptionV3`; form_urlencoded's `Parse::into_owned`) | bound, answering the receiver itself where its type is the same in Ruby (`Host#to_owned`, `FormatDescriptionV3#to_owned`), and the owning iterator type's Ruby counterpart where it is another type (`Parse#into_owned` answers an `Enumerator` of the pairs `ParseIntoOwned` yields): a Ruby String is always owned, and a method the crate has stays ([ferro-url's design](gems/url.md), "Conversions") |
| a Cargo feature | built in when Ruby reaches it; dropped when only Rust can; offered at install, by Cargo's own `--features` and `--no-default-features`, when it changes behavior, excludes another, or needs what not every machine has ([cargo-features.md](cargo-features.md)) |
| an item a Cargo feature gates | defined only when that feature is built; `FEATURES` names the built ones |
| a `#[cfg(target_os)]` item or platform trait | defined only on that platform, so `respond_to?` answers |
| `Display` | `to_s` |
| `Debug` | `debug`, which answers the crate's `Debug` text exactly, formatted by Rust so it cannot drift; `inspect` stays Ruby's, naming the class, because Rubyists rely on what `inspect` shows |
| a closure argument (`Fn`, `FnMut`, `FnOnce`) | a callable, an object that answers `call`, else `TypeError`; a method whose closure is its last parameter takes a block in its place, and giving both raises `ArgumentError`, as does giving neither where Rust requires the closure (idna's `to_user_interface`, global-hotkey's `set_event_handler`, which Rust also calls with `None`, and so takes `nil`). A method that exists to hand a value to its closure (notify-rust's `wait_for_action`) takes the block alone, and a builder setter that stores the closure (url's `encoding_override` and `syntax_violation_callback`) takes the callable alone |
| a method that consumes `self` | a block form wherever Rust ties something to the end of a scope, as `File.open` takes a block, and without a block a consumed value raises on further use, as a closed `IO` does; a frozen, shareable value is not consumed, because Rust's move of a value nothing can change cannot be told from a copy, and a frozen object cannot record that it was used up without changing ([`gems/time.md`](gems/time.md), "Formatting and parsing") |
| a `Copy` type's value | `dup` and `clone` answer the value itself, as for an `Integer`, so a copy stays frozen, shareable, and equal to its original; `clone(freeze: false)` raises `ArgumentError`, since the value cannot be unfrozen (ferro-idna's option enums, ferro-time's `Copy` types). A `Copy` type bound as a `Data.define` class keeps `Data`'s `dup` and `clone`, which answer a frozen, shareable copy, equal to its original where the crate's `PartialEq` makes it so, and `clone(freeze: false)` answers it frozen too, as Ruby's `Data` does. An exception class keeps Ruby's `dup` and `clone`, since `raise` sets an exception's backtrace and one instance cannot be shared (url's `ParseError`, idna's `ProcessingError`). A `Copy` type the gem holds as a mutable value, such as form_urlencoded's `Parse` iterator, copies its state where it stands, as Rust's copy of it is independent state |
| a type's `==`, whatever the type is (an enum, a struct, an error, a `Data` class) | follows the crate's `PartialEq`: two values are equal where the derive finds them equal, by variant and fields, and no hidden state, message, or backtrace enters. Where the crate has no `PartialEq` (url's `Position`), `==` is Ruby's identity, which every Ruby object has; the gem adds no equality the crate lacks, so two values built alike, a `dup`, and a `Marshal` copy differ |
| a type's `eql?` and `hash` | follow the crate only where it derives `Hash` as well as `Eq`, and stay Ruby's identity otherwise, since Ruby requires objects that are `eql?` to hash alike, and a type that derives `Eq` without `Hash`, or `PartialEq` without `Eq`, has no crate hash for `hash` to follow |
| a value that implements `Send` and is not frozen | another Ractor gets a copy of it, as a Rust caller hands a copy to another thread. Ruby 4.0 makes the copy with `clone`, which runs `initialize_copy`. Ruby 4.1 makes it only through a Marshal hook, so the class answers private `_dump_data` and `_load_data` around a frozen, shareable snapshot of the value, which Ruby hands to the receiver as it is ([`gems/time.md`](gems/time.md), "Copies between Ractors"; a type without `Clone` is the next row's case, [ferro-arboard's design](gems/arboard.md), "Ractors", and [ferro-rfd's design](gems/rfd.md), "Ractors", 2026-11-29) |
| a value that implements `Send` and not `Clone`, and is not frozen | another Ractor is refused it, with `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1, because a Rust caller can move such a value to another thread but cannot copy it, so no copy exists for a hook to give, and one that made a second value (a second clipboard) would invent behavior the crate lacks; a frozen one is shareable and another Ractor gets the object itself (arboard's `Clipboard`, rfd's `Future`) |
| a method returning `impl Iterator`, or an iterator type | an `Enumerator`, or a class with Rust's `next` (+nil+ at the end, by the `Option` row), `each`, and `Enumerable`; never an `Array`, which loses laziness and cannot hold an endless iterator |
| std's `Instant` | a `Numeric` number of seconds on the monotonic clock, the number `Process.clock_gettime(Process::CLOCK_MONOTONIC)` answers, as ferro-arboard's `Instant` parameters take it; an `Instant` is a reading of that clock that means nothing alone, which is what a `Numeric` reading of it is, so a Ruby class for it would add what the crate lacks. Having no Ruby class for a Rust type is a reason to choose Ruby's own value for it, never a reason to leave the items that use it unbound |
| std's `Duration` | in, any `Numeric` number of seconds; out, a `Rational` number of seconds, exact to the nanosecond, as Ruby's own `Time#subsec` and `Time#to_r` are; never `ActiveSupport::Duration`, whose calendar arithmetic is not a `Duration`'s and whose gem a non-Rails app should not need |
| a `#[deprecated]` item | bound, as every public item of the bound version is, and marked deprecated in Ruby the way the gem's RDoc and Ruby's own deprecation warnings allow; each gem's design document (`doc/contributors/design/gems/<folder>.md`) says how, and a gem does it one way throughout. Deprecated is the crate's word for "prefer another item", and the item stays in the crate's public API at that version, so an audit that finds it unbound has found something Ruby could match ([CONTRIBUTING.md](../../../CONTRIBUTING.md), "What the project is") |
| a `#[doc(hidden)]` item, a Cargo feature that only exposes one (url's `expose_internals`) or only changes one (notify-rust's `debug_namespace`), a macro-support helper (`__*_unchecked`, `__private`) | unbound, and recorded in the gem's design document as outside the crate's public API, never as a deferral: the crate's authors tell its users not to call it, so it is no part of what the gem binds. A hidden item is not "impossible to bind", and no project's need for it changes that, because the crate is the only answer key |
| an item whose type is `pub(crate)`, or `pub` inside a private module that the crate does not re-export | unbound, and recorded in the gem's design document as outside the crate's public API, never as a deferral: no code outside the crate can name the type, so its items are no part of what the gem binds. A value of such a type that the public API hands out (notify-rust's `SPEC_VERSION`) is bound by what the gem's Ruby answers for it. [notify-rust's design](gems/notify-rust.md), "What the gem does not bind", lists its `HintMessage`, `TimeoutMessage`, `ImageMessage`, and handle conversions as the example |
| a public macro that builds a value (usage's `spec_flag!`) | a module function named for the macro, `Usage.spec_flag`, taking what the macro takes as Ruby positional and keyword arguments, where a literal is a String and a `key = value` pair is a keyword, and answering what it expands to, through the builder calls the gem binds; an input on which an expression of the expansion panics is refused first, as the error rule says. A macro has no Ruby meaning, but what it builds does, and leaving it unbound would leave something Ruby can match |
| a tuple variant's fields (`AlreadyRegistered(HotKey)`) | positional, as Rust leaves them: `deconstruct` and `to_a`, so `in AlreadyRegistered[hotkey]` reads as Rust's pattern does; no reader names the crate does not give |
| a method answering `&mut` into an enum variant's payload (usage's `ParseValue::try_as_bool_mut`) | impossible: Ruby holds every enum variant as a value that does not change (the tuple and struct variant rows), so a mutable reference into one, whatever its payload (a `bool`, a `String`, a `Vec`), has nothing in Ruby to point at; Ruby code stores a new variant instead ([`gems/usage-lib.md`](gems/usage-lib.md), "ParseValue") |
| a fieldless enum's integer value (`Urgency::Low as u8`) | `to_i`, Ruby's own conversion to an Integer, since Rust's `as` has no name to keep |
| an extension trait on a type the crate does not own (time's `ext::NumericalDuration`) | a refinement of the Ruby class, in a module named for the trait, brought into scope with `using` as Rust's is with `use`; nothing outside that scope changes |
| an item that would change a core Ruby class (`::Time`, `Array`, `Integer`) | a refinement, in a module named for what it adds, brought into scope with `using`, as the extension-trait row has it; never a monkey patch, which would change the class for every gem in the process. ferro-time binds its `ext` traits this way. A binding that could only be written by changing a core class is written as a refinement, and is not deferred for that reason |
| something the crate needs from the host application, which a Rust program supplies and Ruby's executable cannot (rfd's `common-controls-v6`, which needs the application's manifest to select Common Controls 6) | the gem supplies the equivalent (a manifest in rfd's extension that selects Common Controls 6), as the translation of that requirement, and documents it as a difference Ruby forces, in the gem's design document and in the RDoc a user reads. Supplying what the crate assumes the application has adds nothing the crate lacks, and leaving the feature unoffered because `ruby.exe` carries no manifest would leave the crate's item unbound for a reason Ruby can answer |
| a raw pointer the crate follows, which a Ruby Integer cannot keep valid (rfd's AppKit `ns_view`) | a number the system looks up instead (the window's `windowNumber`), so no wrong Integer becomes memory corruption; where the system has no such number (a Wayland surface with its display), the input is refused where the crate would read through it ([`repository.md`](repository.md), "Window handles between gems") |
| an error type the crate re-exports from another crate's tree (notify-rust's `MacOsError`) | the crate's own tree of classes, as the error row above makes it, not folded into a neighbor's |

The crate's rustdoc, examples, and tests are the answer key. Tests run
against the real crate, never a stub. A case the table does not cover is a
design decision: write it in the gem's design document and in the RDoc a user reads.

## The error rule

Errors a gem raises where its crate would not follow one rule. A crate's
error classes are raised only for what the crate returns. An input the
crate would panic on is refused first, as AGENTS.md requires, with the
crate's own variant, or with `ArgumentError` or `RangeError` and the
panic's text verbatim, each pinned by a Rust test that drives the real
panic; any other caught panic raises the gem's base `Error` as "<crate>
panicked: ...". A method the crate makes panic with `unimplemented!` for the receiver it is given, as notify-rust's async methods do on a handle dbus-rs made, is refused first with `NotImplementedError` and the panic's text, Ruby's class for an operation that is not implemented. A breach of Ruby's own rules (a wrong type, a missing
block, a frozen receiver, a consumed value, allocation) raises the
built-in class Ruby itself raises for it, never a crate class. The gem's
own machinery is not a source of errors: it waits rather than refuses, as
Ruby's `Mutex` makes a second thread wait, never runs blocking work with
the GVL held, and falls back to the crate's own behavior when a helper
cannot start. Where a wait could never finish, such as a thread re-entering
work it already holds, the gem raises the built-in Ruby raises for that
(`ThreadError`), documented and tested. Each gem's design document records its
cases.

One kind of call stands outside "never runs blocking work with the GVL
held": a crate's run loop that calls back into Ruby, as tao's
`EventLoop::run` does. Such a loop keeps the GVL, and hands it to the Ruby
threads waiting for it once in each turn, so what the rule is for still
holds: other threads run while the loop waits. Releasing the GVL around
the loop and taking it back for each callback is not sound, for the
reasons Tokra's
[ADR 012](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/adr/012.md)
records. That record moves to Ferro with the code it describes.

## Platform items

The native layer reports the platform it was built for, so the Ruby side
defines a platform trait's module exactly where the crate compiles the
trait, as the table's `#[cfg(target_os)]` row has it.

## Ractors

Ferro owns no Ractor design. A gem exposes the crate's types as plain Ruby
objects. It marks the extension Ractor-safe only where the crate's types
allow calls from any thread, and it freezes and shares objects only where
the crate's types are `Sync`. Tokra's Ractor rules stay in Tokra's
plugins, which decide where a Ferro object lives. `unsafe` beyond what
magnus wrapping needs, such as marking an extension Ractor-safe or
releasing the GVL, carries what AGENTS.md asks of it.

## Ruby's `Time` and `Date`

ferro-time binds the time crate, whose module is `Ferro::Time` and which
holds its own `Ferro::Time::Date` ([`gems/time.md`](gems/time.md), "Names"). Every
Ferro gemspec loads its `version.rb`, so wherever ferro-time is in a
bundle, `Ferro::Time` exists, and a bare `Time` written anywhere inside
`module Ferro` names it instead of Ruby's class.

So code inside `module Ferro`, in every gem but ferro-time, writes `::Time`
and `::Date` for Ruby's classes, in `lib/` and in `sig/` alike; ferro-time's
own `Time` and `Date` are the crate's types and stay bare there. RuboCop's
`Lint/ConstantResolution`, limited to `Time` and `Date` and to
`gems/*/lib` outside ferro-time, refuses a bare one in Ruby, and a tooling
test (`test/tasks/test_top_level_constants.rb`) refuses one in the
signatures, which RuboCop does not read. A later gem whose module name
shadows another core constant adds that name to both.
