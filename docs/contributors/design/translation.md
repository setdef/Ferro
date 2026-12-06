<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Translating a Crate to Ruby

A Ferro gem mirrors its crate one to one
([`repository.md`](repository.md)). Fidelity to the crate comes first,
then what Ruby the language can express, then Ruby culture, as
AGENTS.md's design precedence orders them. A gem differs from its crate
only where Ruby cannot do what Rust does, and it translates each Rust
construct that has no Ruby meaning, never ports it. This document holds
the translations every gem makes, so that each gem makes them the same
way. Read it before you bind an item or change how one is bound.

The crate's rustdoc, examples, and tests are the answer key. Tests run
against the real crate, never a stub. A case the table does not cover is
a design decision: write it in the gem's design document and in the RDoc
a user reads.

## The table

The table comes in groups by subject. Other documents, code comments,
and tests cite a row by the subject in its left column ("the
consumed-value row", "the `Copy` row"). The prose under a group gives the reasons and
examples that a row's rule rests on.

### Names

| Rust | Ruby |
|---|---|
| crate `arboard` | gem `ferro-arboard`, `require "ferro/arboard"`, module `Ferro::Arboard` |
| crate with a hyphen, `notify-rust` | gem `ferro-notify_rust`, with folder, task names, and commit scope `notify_rust`; `require "ferro/notify_rust"`, module `Ferro::NotifyRust` |
| crate whose package and library names differ, `usage-lib` with `[lib] name = "usage"` | named after the package: gem `ferro-usage_lib`, with folder, task names, and commit scope `usage_lib`; `require "ferro/usage_lib"`, module `Ferro::UsageLib` |
| type, method, and variant names | kept: `Clipboard#get_text`, `ImageData`, `Error::ContentNotAvailable` |

A crate's hyphen becomes an underscore in the gem's name, as Cargo turns
it into one for the name Rust code imports: `notify-rust` is imported as
`notify_rust`, and its gem is `ferro-notify_rust`. RubyGems' [naming
guide](https://guides.rubygems.org/name-your-gem/) joins the words of
one name with an underscore and marks an extension with a dash, which
the require path writes as a `/` and the module as `::`. A Ferro gem's
name is that of an extension of `ferro`, so `Bundler.require` loads
`ferro/notify_rust` with no `require:` option, where a hyphen kept from
the crate would have it look for `ferro/notify/rust`, a nesting the
crate lacks ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md), "Names"). The part
of the name after `ferro-` is the gem's folder, task names, and commit
scope, and its tags are its name and version, as
`ferro-notify_rust/vX.Y.Z`.

The gem takes its name from the package, not the library, and so do its
require path, module, and extension. usage-lib's library is
`usage`, which Rust code imports, but crates.io and docs.rs list the
crate as `usage-lib`, the name a dependency on it gives, and `usage` is
another crate's package, whose gem would be `ferro-usage`. So the gem is
`ferro-usage_lib`, with `require "ferro/usage_lib"` and the module
`Ferro::UsageLib` ([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Names").

### Values

| Rust | Ruby |
|---|---|
| `Result<T, E>` | returns `T`, or raises |
| `Option<T>` | `T` or `nil` |
| a tuple (the `(String, String)` pair form_urlencoded's `Parse` yields, the `(i32, Month, u8)` time's `Date::to_calendar_date` answers) | an `Array` of its items in order, each as the row for its type has it, made anew for each value and not frozen. A `Result` inside one is the value, not a raise (idna's `(String, Result<(), Errors>)` is `[text, nil]` or `[text, errors]`). Where a function takes one (url's pairs for `Url.parse_with_params`), the argument is an `Array` of that length, and another length raises `ArgumentError` |
| `String`, `&str`, `Cow<str>`, `impl Into<Cow<str>>` | `String` |
| a parameter `impl Into<T>` for a type `T` of the crate's (kdl's `impl Into<KdlValue>`, and `impl Into<SourceSpan>`, which is miette's) | exactly the Ruby values that `T`'s `From` impls stand for, converted as `T.from` converts them, and `TypeError` for any other class; `T` itself is one of them, by Rust's `From<T> for T`. Another of the crate's types is accepted only where a `From` impl converts it |
| a trait of another crate that the crate implements for types it defines, whose methods take or answer that crate's types (miette's `Diagnostic` on kdl's `KdlError`, `KdlDiagnostic`, and `de::Error`, and on usage-lib's `UsageErr`, and `SourceCode` on usage-lib's `NamedSource`; serde's `de::Error` on kdl's `de::Error`) | each method of the trait is a method of the gem's class, under its name, answering what the crate's impl answers, or the trait's default where the impl keeps it; no module is named for the trait. Each answer takes the row for its type: a boxed `Display` is the `String` it writes, an `Option` `nil`, an iterator an `Enumerator`, and a trait object (`&dyn SourceCode`, `&dyn Diagnostic`) the Ruby counterpart of the value the crate hands over behind it (its input `String`, or the gem's `NamedSource` where the source has a name; a `KdlDiagnostic`, or, where the value's type is hidden and has no class, a `Hash` of what the trait's methods answer for it, keyed by their names, with `message` for its `Display` text). A type of the other crate that no row covers is the value Ruby already has for what it holds, never a class named for it, and a parameter of that type takes the same value: a span of bytes is a `Range`, a fieldless enum the `Symbol` of its variant's name, a struct a `Hash` of its fields by name (miette's `LabeledSpan` as `{label:, span:, primary:}`), and an enum whose variants hold data each variant as serde's own formats write one, the `Symbol` of its name for a variant that holds nothing and a `Hash` of one pair from that `Symbol` to what it holds for one that holds a value (serde's `Unexpected`, which `invalid_type` takes, as `:Seq` or `{Bool: true}`). A method with the name of a public field is the class method the field-and-method row gives (`KdlDiagnostic.help`). A method whose answer no Ruby value can hold is impossible to bind |
| `Vec<u8>`, `&[u8]`, `Cow<[u8]>` | binary `String` |
| `PathBuf`, `&Path`, `impl AsRef<Path>` | `String` |
| `Display` | `to_s` |
| `Debug` | `debug`, which answers the crate's `Debug` text exactly, formatted by Rust so it cannot drift; `inspect` stays Ruby's, naming the class |
| a fieldless enum's integer value (`Urgency::Low as u8`) | `to_i` |
| std's `Instant` | a `Numeric` number of seconds on the monotonic clock, the number `Process.clock_gettime(Process::CLOCK_MONOTONIC)` answers |
| std's `Duration` | in, any `Numeric` number of seconds; out, a `Rational` number of seconds, exact to the nanosecond |
| a `W: io::Write` parameter (time's `format_into`) | an object that answers `write`, or a `String`, which stands for a `Vec<u8>` and is appended to. An exception the object's `write` raises is the crate's `io::Error`: an `IOError` or `SystemCallError` stands for it as it is, and any other `StandardError` becomes an `IOError` |
| a `W: fmt::Write` parameter (idna's `Uts46::process`) | an object that answers `write`, or a `String`, which is appended to. It is given each piece of text the crate wrote, as a `String`. An exception the object's `write` raises is the crate's `fmt::Error`, which carries nothing, so any `StandardError` stands for it, whatever its class, and the exception is the `cause` of the error the crate's `Err` becomes (idna's `ProcessingError::SinkError`) |
| `char`, `Vec<char>`, `&[char]` | a one-character `String`, and an `Array` of them for a sequence, wherever one crosses: idna's `Punycode.decode` answers one, `Punycode.encode` takes one, and the callback's label and TLD are one each |
| lifetimes, `Send`/`Sync` bounds | dropped; documented where they change behavior |
| a method that only turns a borrowing type into an owning one (`to_owned` on url's `Host<&str>`, time's `FormatDescriptionV3`; form_urlencoded's `Parse::into_owned`) | bound. It answers the receiver itself where its type is the same in Ruby (`Host#to_owned`, `FormatDescriptionV3#to_owned`), and the Ruby counterpart of the owning iterator type where that is another type (`Parse#into_owned` answers an `Enumerator` of the pairs `ParseIntoOwned` yields) |

Ruby has no tuple, and an `Array` is what multiple assignment takes
apart, so `year, month, day = date.to_calendar_date` reads as Rust's
`let (year, month, day) = date.to_calendar_date();`. A tuple is not a
tuple variant: a variant's fields are positional on the variant's class
(the tuple-variant row), and a tuple has no class of the crate's to hold
them, so the gem adds none.

`inspect` stays Ruby's because Rubyists rely on what it shows. `to_i` is
Ruby's conversion to an Integer, and Rust's `as` has no name to
keep.

An `Instant` is a reading of the monotonic clock that means nothing
alone, and a `Numeric` reading of that clock is exactly that, as
ferro-arboard's `Instant` parameters take it; a Ruby class for it would
add what the crate lacks. Having no Ruby class for a Rust type is a
reason to choose a value Ruby has for it, never a reason to leave the
items that use it unbound. A `Duration` comes out as a `Rational`, as
Ruby's `Time#subsec` and `Time#to_r` do, and never as
`ActiveSupport::Duration`, whose calendar arithmetic is not a
`Duration`'s and whose gem a non-Rails app should not need.

Ruby has no trait for a byte sink, so any object that answers `write`
(an IO, a StringIO) stands for an `io::Write`, and a failed `write` is the
`io::Error` that the paragraph after the errors table gives
([ferro-time's design](../../../gems/time/docs/contributors/design.md), "Formatting and parsing" and
"io::Error"). It stands for a `fmt::Write`, a sink of text, the same way,
and the pieces it is given are Strings; a failed `write` is the
`fmt::Error`, which holds nothing, so the exception is kept as the
`cause` of the error the crate's `Err` becomes
([ferro-idna's design](../../../gems/idna/docs/contributors/design.md), "Sinks"). A Ruby sink is given what
the crate wrote only after the crate returns, in both gems.

A parameter `impl Into<T>` accepts the types that have a `From` impl for
`T`, which Rust checks when it compiles. Ruby checks when the call runs,
so a value of any other class raises `TypeError` instead of being coerced
by a guess. The alternative, taking only `T` itself, would make a Ruby
caller write the conversion that Rust's generic signature leaves implicit,
a difference Ruby does not force. A type of the crate's that has no `From`
impl into `T` is no more accepted in Ruby than in Rust: kdl's
`KdlIdentifier` is not `Into<NodeKey>`, so the gem's `NodeKey.from`
refuses it, and `NodeKey::Key.new(identifier)` is Rust's
`NodeKey::Key(identifier)`. Where `T` has a class in Ruby the conversion is
its `from`, so `KdlValue.from` is what an `impl Into<KdlValue>` parameter
takes. Where it has none (miette's `SourceSpan`, which kdl does not
re-export), the conversion is a private helper of the gem
([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Conversions").

Code written against a trait works with every type that implements it:
miette's handlers render a report for any value whose type implements
`Diagnostic`, and a Rust caller of kdl calls `labels` or `related` on
kdl's errors with miette's trait in scope. The impl is the crate's, in the
crate's source, so its methods are part of what the gem binds. Ruby has no
traits, and Ruby code asks a value for a method by its name, so each
method of the trait is a method of the class, as an inherent method is,
and no module stands for the trait, which is the other crate's to name.
Each answers what the crate's impl answers, read from the crate's value,
so where the impl keeps the trait's default the method answers that:
`code` is `nil` for every kdl error, as it is for a Rust caller.

The trait's methods answer the other crate's types, which the crate does
not re-export, and the gem gives none of them a class, as it gives none to
miette's `SourceSpan` and `Severity`
([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Errors"). A class
`Ferro::Kdl::LabeledSpan` would claim a name kdl does not have, and a
second gem whose crate implements the same trait would need a second class
for the same type, so Ruby code that reads both gems' reports could not
take their values alike. A value Ruby already has, holding what the type's
public methods read, stands for it instead. A struct is a `Hash` keyed by
its fields' names, as `Etc.uname` answers C's `utsname` and as miette's
`serde` impl writes a `LabeledSpan`, a map of `label`, `span`, and
`primary`. A trait object hides the type behind it, which only the crate's
source names, and Rust code reaches the value through the trait's methods
alone; the gem answers the Ruby counterpart of that value, which holds
everything those methods read: the text a `&dyn SourceCode` reads lines
from, the `KdlDiagnostic` behind each `&dyn Diagnostic` kdl's `related`
yields ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md),
"Diagnostic"), and, where the type behind the trait has no class, a Hash of
the trait's answers, as for the hidden diagnostics that usage-lib's
`related` yields
([ferro-usage_lib's design](../../../gems/usage_lib/docs/contributors/design.md),
"Diagnostic"). Such a value keeps Ruby's equality and order, as a `Symbol` for `Severity` does not
order as the variants do, and the RDoc says so where it matters.

An enum of the other crate whose variants hold data has no such value in
Ruby, and Ruby has no sum type to hold one. serde's default form for an enum,
which serde_derive calls externally tagged (serde_derive 1.0.229
`src/de/enum_externally.rs`), writes a variant by its name, alone for a
variant that holds nothing and as the one key of a map for one that holds
something, and serde_json writes the two as `"Seq"` and `{"Bool": true}`
(serde_json 1.0.145 `src/ser.rs:214-221`, `:233-265`). So a Ruby caller writes serde's `Unexpected` the
same way, with a `Symbol` for the name, as a fieldless enum's variant is
one: `:Seq`, and `{Bool: true}`. Each value is the class the row for its type
gives, so `{Char: "x"}` is a one-character String, and a value of another
class raises `TypeError`, as Rust's field takes only its own type
([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "De::Error"). A class for each
variant, as the gem's own enums have, lost: it would name another
crate's type at the gem's path, as a class for `LabeledSpan` would. So did
an `Array` of the name and the value, which gives a variant's one value a
position.

The row for an impl that converts into another crate's type differs:
there the answer is a value of the other crate's type, which only a gem
binding that crate could hold, while here each answer is data a Ruby value
already holds. A trait method whose answer is a type with behavior no
Ruby value has, such as a handle that only the other crate's functions
take, would be impossible to bind, and its RDoc and the gem's design
document would say so.

A Ruby String is always owned, so a method that only makes a borrowing
type owning changes nothing in Ruby; it is bound all the same, because a
method the crate has stays ([ferro-url's design](../../../gems/url/docs/contributors/design.md),
"Conversions").

### Errors

| Rust | Ruby |
|---|---|
| an error enum | an exception class per variant under the crate's `Error < StandardError`, with the crate's `Display` text as the message |
| `Result<T, ()>`, an error with no value and no text | raises the gem's base `Error`, whose message gives the crate function's name (`url::Url::set_port returned Err(())`), since `()` has nothing to show |
| `Result<T, String>`, an error that is only a message | raises `RuntimeError` with the message, as Ruby's `raise "text"` does |
| an error type from Rust's standard library (`ParseIntError`) | raises the built-in class Ruby raises for the same failure (`ArgumentError`, as `Integer("x")` does) with Rust's `Display` text |
| an error type the crate re-exports from another crate's tree (notify-rust's `MacOsError`) | the crate's own tree of classes, as the error-enum row makes it, not folded into a neighbor's |
| an error type of another crate that the crate does not re-export, returned by a trait method the gem binds (miette's `MietteError` from `SourceCode::read_span`) | the built-in class Ruby raises for the same failure, with the type's `Display` text, as the row for an error type from Rust's standard library has it (`OutOfBounds` as `IndexError`); a variant that holds an `io::Error` raises what the `io::Error` rule gives. The gem names no class for the other crate's type, as it names none for that crate's data types |
| std's `Error` trait on a type the crate defines (kdl's `KdlError`, time's `Error`, url's `ParseError`) | `source` is a method answering the Ruby counterpart of what the crate's `source()` returns, by the row for the type of the error it holds, and `nil` where it returns `None`. `description` and `cause` are `#[deprecated]` trait methods, so each is bound and marked deprecated as the gem marks every deprecated item. `description` answers what the crate's impl answers, std's default text where the impl keeps the default (`"description() is deprecated; use Display"` at Rust 1.99.1). On an exception class, Rust's `cause` is Ruby's own `Exception#cause`, which the gem does not override. On a type that is not an exception (a `Data` class), `cause` is a method answering what `source` answers. Each answer comes from the crate's value, through the native layer |

On Unix, an `io::Error` with an OS code raises the `Errno` class of that
code, as `File.open` does, and its message is Ruby's. Elsewhere, and
with no code, it raises `IOError` with Rust's text, since Windows' codes
are not `errno` values.

A trait method of another crate can return that crate's error type, which
the crate does not re-export. The gem has no class for another crate's
types, as the row for a trait of another crate says of its data types. A
class named for `MietteError` would claim a name that usage-lib does not
have, and usage-lib's own `Miette::MietteError` is another type, which
holds only a message. The error is raised as the class Ruby already has
for the failure
([ferro-usage_lib's design](../../../gems/usage_lib/docs/contributors/design.md),
"SourceCode").

Every type a crate defines that implements std's `Error` has these
methods, and so has every class a gem builds for one of its variants. A
Rust caller reaches them through the trait, with `std::error::Error` in
scope or through `dyn Error`, and logs `source` to walk an error's chain,
so they are part of what the crate has. `source` takes no deprecation:
Ruby has no method of that name, and `Exception#cause` is another idea,
the error that was being handled when this one was raised, which Ruby sets
and the crate's `source` does not. A type whose impl keeps the default
answers `nil`, and a type that holds another error answers that error as
the crate's impl gives it (a thiserror derive's `#[source]`, `#[from]`,
and `#[error(transparent)]` among them), by the row for the type the
value has: the exception for one of the crate's own error types, the
built-in class for a standard-library error, and, for the value behind a
`&dyn Error`, the counterpart of the type behind it, as the row for a trait
object has it.

`description` is deprecated since Rust 1.42.0 with the note "use the
Display impl or to_string()", and `cause` since 1.33.0 with the note
"replaced by Error::source, which can support downcasting" (std's
`library/core/src/error.rs`). Each is bound and marked as every
deprecated item is, so a caller who finds one in Rust finds it in Ruby,
with the warning the gem's design document gives. Rust's `Display` is
`to_s` here, which is where the note's advice leads. `description`
answers what the crate's impl answers, and where the impl keeps the
default, std's text, which the native layer reads from the crate's value
so that a crate release that overrides it changes the gem's answer. `cause`
defaults to `source()`, and the native layer reads it from the value too.

Ruby's `Exception#cause` means the error that led to this one: the
exception being handled when this one was raised. That is the meaning of
Rust's `cause`, so the translation of `cause` on an exception class is
Ruby's method, and the gem adds nothing. A gem that defined its own would
change what every `raise` inside a `rescue` sets, and what error reporters
read. A type that is not an exception, a `Data` class such as kdl's
`KdlDiagnostic`, has no `Exception#cause`, so it gets the crate's method,
answering what `source` answers, deprecated. `provide`, which std has not
stabilized (the `error_generic_member_access` feature), is out of reach of
a Rust caller on a stable compiler, and no gem binds it.

A crate that gives an error no type gets no invented one from the gem
([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Errors that are only a
message"). How an error type compares is in the equality rows, and which
errors a gem raises where its crate would not is [the error
rule](#the-error-rule).

### Structs, enums, and builders

| Rust | Ruby |
|---|---|
| a struct with public fields | `Data.define`, with `==`, `eql?`, and `hash` as the equality rows allow |
| a struct that is `#[non_exhaustive]` or has a private field, and that the crate takes back into itself (usage's `Spec`, `SpecFlag`, `SpecCommand`) | a class that wraps the native value, with a reader and a writer (`name=`) per public field. A struct that is `Copy` (time's format-description modifiers) is a frozen `Data` class instead, as the `Copy` row has it: a reader per public field and no writer, and Ruby code changes a field with `Data#with`, which answers a new value and leaves the receiver as it was, since Rust's write to a field of a `Copy` value changes only that copy |
| a tuple variant's fields (`AlreadyRegistered(HotKey)`) | positional, as Rust leaves them: `deconstruct` and `to_a`, so `in AlreadyRegistered[hotkey]` reads as Rust's pattern does; no reader names the crate does not give |
| a variant's fields with names (arboard's `Error::Unknown { description }`) | by name, as Rust's pattern gives them: `deconstruct_keys` answering a Hash of the crate's field names, and a reader for each, so `in Unknown(description:)` reads as Rust's pattern does. An exception class or other class defines no `deconstruct`, since Rust's pattern with names has no position; a `Data` class (ferro-time's `Iso8601::TimePrecision`) keeps the positional `deconstruct` that `Data` gives ([ferro-time's design](../../../gems/time/docs/contributors/design.md), "Errors") |
| a method answering `&mut` into an enum variant's payload (usage's `ParseValue::try_as_bool_mut`) | impossible; Ruby code stores a new variant instead |
| a method that takes `&mut self` and changes the receiver in place (kdl's `set_name`, `clear_format`, `autoformat`) | changes the receiver and answers `nil` for the crate's `()`, or what the crate answers otherwise, by the row for its type; a frozen receiver raises `FrozenError`, and nothing a reader answered or a `dup` made changes with it ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Changes") |
| a method answering `&mut` into a value the gem wraps in a class, or into a `Vec` (kdl's `KdlNode::name_mut`, `entries_mut`, `entry_mut`) | takes a block, the reference's scope, and yields a copy that is the caller's, unfrozen (an `Array` of copies for a `Vec`); when the block ends, however it ends, the copy is stored in the place and frozen. A receiver the block froze refuses the store with `FrozenError`, as `Array#map!` does, unless the block is already raising, and a copy that is not stored is not frozen. The loan ends once, however the block ends, an asynchronous exception included. Where Rust answers `None`, it answers `nil` and yields nothing. Without a block it answers a frozen copy, as a reader does, so a chain that would change a lost copy raises `FrozenError`. With a block it answers what the block answers ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Borrows") |
| a method answering `&mut` into a place Ruby holds as a frozen value: an enum value whole, a `Data` class, or an `Option<T>` the crate lends whole (kdl's `KdlEntry::value_mut`, `KdlNode::format_mut`, `KdlNode::ty_mut`) | takes a block, yields the frozen value (`nil` for `None`), and stores what the block answers, which must be of the place's class, or `nil` for `None` in an `Option`, and raises `TypeError` otherwise. Without a block it answers the value. With a block it answers what the block answers |
| a borrowing builder (`clipboard.get().text()`) | an object that holds its clipboard: `clipboard.get.text` |
| an owning builder (`SpecFlag::builder().long("verbose").build()`), each method taking `mut self` and answering `Self` | an object whose methods change it and answer it, so a chain reads as Rust's; the terminal method that takes `self` and answers another type (`build`) uses the builder up, as the consumed-value row has it. A builder that is `Copy` (url's `ParseOptions`) is a frozen value instead, as the `Copy` row has it: each method answers a new one and leaves the receiver as it was, and its terminal method (`parse`) uses nothing up |
| a builder method and a public field of one name (usage's `SpecExample::header`) | one method, told apart by arity: no argument reads the field, one argument is the builder; where both take none, the field wins and the builder's whole effect is the writer |
| a method and a public field of one name that both take no argument (usage's `SpecFlag::usage`) | the field keeps the name on the instance; the method is a class method that takes the receiver, as Rust's fully qualified call `SpecFlag::usage(&flag)` spells it |
| `Default` | `Klass.default`, a value of the caller's own; `new` only where the crate has `new` |
| a `From` impl (`X::from(v)`) or `FromIterator` (`X::from_iter(iter)`) | class methods `X.from` and `X.from_iter`; `from_iter` takes anything that answers `each`, as Rust's takes any `IntoIterator` |
| a `From` impl into a type of Rust's standard library (url's `From<Url> for String`, rfd's `From<FileHandle> for PathBuf`) | the conversion method Ruby's protocols call for that type, on the value converted: `to_s` for a `String`, `to_path` for a path, `to_i` for an integer (url's `Url#to_s`, rfd's `FileHandle#to_path`); it consumes nothing, since the Ruby value it returns is a copy |
| `FromStr` (`X::from_str(s)`) or `TryFrom<T>` (`X::try_from(v)`) | class methods `X.from_str(s)` and `X.try_from(value)`, each answering the value, or raising the crate's error as the error rows have it where Rust returns `Err`; `try_from` takes the Ruby value for `T`, so `TryFrom<&str>` and `TryFrom<String>` are one method that takes a `String` |
| a const generic parameter (time's `Iso8601<CONFIG>`, time-core's `Second<N>`, `parse_borrowed::<VERSION>`) | on a function, a leading positional argument (`parse_borrowed(3, s)`); on a type, a value the Ruby object holds, given where Rust code names the type (`Iso8601.new(config)`, or `Unit::Second[60]` where the type's Ruby counterpart is a value and not a class), the parameter's default being the plain constant. Values of different parameters are different types: `==` is false and `<=>` `nil` between them, and a method Rust gives only some parameters (`per` on `Second<1>`) exists only on those values |
| a class method that makes a value (`new`, `parse`, `from`, `from_str`, `try_from`, `from_iter`, `[]`, and `default` on a value type), on a class that holds a value or on a `Data` class | answers an instance of its receiver, so `Sub.new` answers a `Sub`, named or anonymous, and the value is wrapped in the receiver's class. No constructor raises an error that names something unrelated to the call, such as a class looked up by the receiver's name |
| a class method that looks up one of a closed enum's predefined values (`from_str`, `from`, `try_from`, and `default` on an enum-like class) | answers that value whatever the receiver, since Rust's enum has no other values |
| a method that derives a value from an instance: a copy with some fields changed (`with` on a `Data` class, the methods of a frozen value's builder such as url's `ParseOptions` and idna's `Config`, `to_owned` where it answers the receiver), or a value the crate computes from the instance (time's arithmetic, `replace_*`, and `truncate_to_*`; url's `Url#join`; usage's `Spec#for_view`) | a copy answers an instance of the receiver's class, as `Data#with`, `dup`, and `clone` do; a computed value answers the crate's type, as `Array#flatten` and `String#*` do |

Ruby's own classes make a value in the receiver's class: `Class#new`,
`Data`'s `new` and `[]`, `Time.at`, and `Array.[]` each answer an
instance of a subclass that calls them, where `Encoding.find` answers the
predefined `Encoding` whatever its receiver. Ruby's methods that derive a
value from an instance differ: `Data#with`, `dup`, and `clone` copy the
receiver with some fields changed, and answer an instance of its class,
where Ruby 3.0 made `Array#flatten` and `String#*` compute a value from
the receiver and answer the base class (Bug #6087, #10845). The gems'
methods follow the same split, as the third row has it: a copy keeps the
receiver's class, and a computed value is the crate's type, since the
subclass's own state, if any, has no meaning for it. No document states a rule for class
methods on a subclass, so the first two rows follow what Ruby's classes
do ([setdef/Ferro#281](https://github.com/setdef/Ferro/issues/281)).
A caller who does not subclass sees no difference.

`Data` gives `==`, `eql?`, and `hash` by value, which the equality rows
allow only where the crate derives what they follow. So a `Data` class
whose crate derives no `PartialEq` defines all three as Ruby's identity
(`equal?`, and `Kernel#hash`). One whose crate derives `PartialEq`
without `Hash` (or without `Eq`) keeps `Data`'s `==` and defines `eql?`
and `hash` as Ruby's identity. A `Data` class that follows the crate's
`PartialEq`, `Eq`, and `Hash` adds nothing.

A struct the crate takes back into itself, with hidden state, is not a
`Data` class, because `Data.define` would drop the hidden state and give
it `with` and a constructor from its fields, which Rust code outside the
crate cannot write. Its wrapping class keeps Rust's ownership rules
([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Owned values"):

- An object a function, a constructor, or `Default` answers is the
  caller's own and not frozen, as Rust's owned value is.
- A reader answers a frozen copy, deeply, so Ruby code that reads like
  Rust's place expression (`spec.cmd.help = x`) raises `FrozenError`
  where it would otherwise change a copy and lose the change. The caller
  copies with `dup`, changes the copy, and writes it back.
- A writer stores a copy of its argument, since Rust's move leaves
  nothing Rust code can see aliased.
- `dup` and `clone` copy the value as the crate's `Clone` does, and the
  value compares as the crate's impl compares (`PartialEq` and `Hash`, or
  Ruby's identity where the crate has none).

Ruby holds every enum variant as a value that does not change (the
tuple-variant row), so a mutable reference into one, whatever its payload
(a `bool`, a `String`, a `Vec`), has nothing in Ruby to point at
([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "ParseValue").

Rust compiles a type for each value of a const parameter, and Ruby has
one class, so the parameter becomes what the class's instances hold, as
ferro-time's `Iso8601` holds its `Config`. Rust compares only values of
one parameter, even where no method reads it, so a Ruby value of another
parameter is as unrelated as a value of another class
([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md), "Units"). A unit whose Ruby counterpart
is a frozen value takes its parameter with `[]`, since it has no `new`,
and `[]` reads as Rust's turbofish.

Builders and fields of one name are in
[`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Builders" and "A field and a
method of one name". A method and a field that both take no argument
cannot share a Ruby name, and the class method keeps the crate's name, so
nothing is invented. `Default` and `new` are in
[`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Default, new, and
constructors".

`X::from(v)` and `X::from_iter(iter)` are associated functions, which
Ruby spells as class methods, so the gem keeps their names
(notify-rust's `InterruptionLevel.from`, global-hotkey's
`Modifiers.from_iter`). Rust's `from_iter` takes any `IntoIterator`, and
Ruby's counterpart of that bound is an object that answers `each`, so
`from_iter` takes an `Array`, a `Set`, an `Enumerator`, or any other
`Enumerable`, and a method that calls `each` on its argument is all it
needs.

A `From` impl into a type of Rust's standard library has no class of
the gem's to hold its `from`: `String.from(url)` would add a method to a
core class, which only a refinement could do. Each gem with such an impl
would need one, and in a file that activates two refinements of
`String.from`, the last one replaces the other,
since Ruby gives independent libraries no way to share one class method
by the type of its argument. Ruby's conversion protocols already call a
method for each such type on the value converted, as `String()`,
`File.open`, and `Integer()` do, so the gem binds the impl
as that method: url's `From<Url> for String` is `Url#to_s`, and rfd's
`From<FileHandle> for PathBuf` is `FileHandle#to_path`. Rust's impl
moves its argument, but the Ruby method consumes nothing, since a Ruby
String is a copy the caller owns and the value converted stays whole.

`X::from_str(s)` and `X::try_from(v)` are associated functions too, so
the gem keeps their names (url's `Url.from_str` and `Url.try_from`,
global-hotkey's `HotKey.from_str` and `Code.from_str`, usage's
`SpecFlag.from_str`, time's `Month.try_from`). Rust's `Err` becomes a
raise, as the error rows give it, so a Ruby caller never gets a `nil` or
a result object back. A crate may implement `TryFrom<&str>` and
`TryFrom<String>` for one type, since Rust tells a borrowed string from
an owned one. Ruby has one string class, so the gem binds the pair as one
`try_from` that takes a `String`.

### Equality and copies

| Rust | Ruby |
|---|---|
| a type's `==`, whatever the type is (an enum, a struct, an error, a `Data` class) | follows the crate's `PartialEq`: two values are equal where the derive finds them equal, by variant and fields, and no hidden state, message, or backtrace enters. Where the crate has no `PartialEq` (url's `Position`), `==` is Ruby's identity |
| a type's `eql?` and `hash` | follow the crate only where it derives `Hash` as well as `Eq`, and stay Ruby's identity otherwise |
| a type that derives `PartialOrd` and `Ord`, or implements both (global-hotkey's `HotKeyState`, `GlobalHotKeyEvent`, and `Code`, url's `Host`) | `include Comparable`, with `<=>` following the crate's order (declaration order for an enum, field order for a struct) and answering `nil` for a value of another class. `Comparable` defines `==` through `<=>`, so a type whose `==` is not its order's equality defines `==` itself, as the `==` row has it. A type with `PartialEq` and no `Ord` (time's `Weekday`) is not `Comparable` |
| a type that implements `PartialOrd` and not `Ord` (kdl's `KdlValue`, whose floats may be NaN) | `<=>` answering what `partial_cmp` answers, `nil` where it answers `None` and for a value of another class, and `<`, `<=`, `>`, `>=` answering what Rust's `lt`, `le`, `gt`, `ge` answer, each a call into the crate, with no `Comparable`: a pair with no order answers `false` where `Comparable` would raise `ArgumentError`, and `clamp` and `between?`, which need `Ord`, do not exist. A value of another class raises `ArgumentError` from the four operators, as Ruby's own raise |
| an error type that derives `PartialEq` (url's `ParseError`, idna's `ProcessingError`) | `==` compares as the derive does, by class and fields, not as `Exception#==`, which also compares messages and backtraces; `eql?` and `hash` as the row above. An error type that derives no `PartialEq` keeps `Exception#==`, Ruby's own `==` for an exception, and its `eql?` and `hash` stay Ruby's |
| a `Copy` type's value | `dup` and `clone` answer the value itself, as for an `Integer`, so a copy stays frozen, shareable, and equal to its original; `clone(freeze: false)` raises `ArgumentError`, since the value cannot be unfrozen (ferro-idna's option enums, ferro-time's `Copy` types) |
| a value of a type that implements neither `Copy` nor `Clone` that is not an exception class or a `Data` class | `dup` and `clone` raise `TypeError`, as Ruby raises for an object it cannot copy, whatever `freeze:` says (url's `ByteSerialize`, time's ISO 8601 `Config`) |

A `PartialOrd` that is not an `Ord` has pairs with no order, and
`Comparable` cannot say so: its `<` raises `ArgumentError` for a `<=>` that
answers `nil`, where Rust's `lt` answers `false`. So the type keeps the
crate's four methods as methods, and `include Comparable` is left out,
which also leaves `clamp` and `between?` out, since Rust's `clamp` and
`Ord::max` need `Ord`. A type whose `PartialEq` normalizes what its
`PartialOrd` does not (kdl's `KdlValue` equals NaN to NaN and orders it
nowhere) keeps both as the crate has them, so `==` is true where `<=>` is
`nil` ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Values").

Every Ruby object has identity equality, and a gem adds no equality the
crate lacks, so where the crate has no `PartialEq`, two values built
alike, a `dup`, and a `Marshal` copy all differ. Ruby requires objects
that are `eql?` to hash alike, and a type that derives `Eq` without
`Hash`, or `PartialEq` without `Eq`, has no crate hash for `hash` to
follow.

No Rust caller outside the crate can copy a value of a type with neither
`Copy` nor `Clone`: it names the value's constructor or constant again, and
Ruby code reads the constant or calls the constructor again. A Ruby copy
would be a second value that Rust has no way to make, with an identity of
its own, and Ruby's `Object#dup` would make it unfrozen even where the
original is frozen. Two kinds of value keep Ruby's copies: an exception
class, as the `Copy` row's second exception has it, and a `Data` class for a
struct with public fields, since a Rust caller builds another from the
fields (usage's `SdkFile`, notify-rust's `ServerInformation`).

The `Copy` row has three exceptions:

- A `Copy` type bound as a `Data.define` class keeps `Data`'s `dup` and
  `clone`, which answer a frozen, shareable copy, equal to its original
  where the crate's `PartialEq` makes it so; `clone(freeze: false)`
  answers it frozen too, as Ruby's `Data` does.
- An exception class keeps Ruby's `dup` and `clone`, since `raise` sets
  an exception's backtrace and one instance cannot be shared (url's
  `ParseError`, idna's `ProcessingError`).
- A `Copy` type the gem holds as a mutable value, such as
  form_urlencoded's `Parse` iterator, copies its state where it stands,
  as Rust's copy of it is independent state. `Parse` is an `Enumerator`
  subclass, so its `initialize_copy` copies the native iterator and
  re-creates the copy's generator, since `Enumerator`'s copy keeps the
  original's generator, which walks the original.

### Functions, closures, and iterators

| Rust | Ruby |
|---|---|
| a closure argument (`Fn`, `FnMut`, `FnOnce`) | a callable, an object that answers `call`, else `TypeError`. A method whose closure is its last parameter takes a block in its place; giving both raises `ArgumentError`, as does giving neither where Rust requires the closure |
| a closure answering `Ordering` (kdl's `KdlNode::sort_by`), or a key that is `Ord` (`sort_by_key`) | a callable answering what `Array#sort`'s block answers, read as `Array#sort` reads it, through Ruby's `rb_cmpint`: an Integer by its sign, any other object by whether it is `> 0` or `< 0`, and `nil` raising `ArgumentError`, in the words `Array#sort` uses on the Ruby that runs it. Keys compare by `<=>`, whose answer is read the same way, as `Array#sort_by` reads it ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Editing entries") |
| a method that consumes `self` | a block form wherever Rust ties something to the end of a scope, as `File.open` takes a block; without a block, a consumed value raises on further use, as a closed `IO` does. A frozen, shareable value is not consumed |
| a method returning `impl Iterator`, an iterator type from Rust's standard library (url's `path_segments` answers std's `str::Split`), or one the crate defines that the next two rows do not cover | an `Enumerator`, or a class with Rust's `next` (`nil` at the end, by the `Option` row), `each`, and `Enumerable`; never an `Array` |
| an iterator type the crate defines, with an inherent method or a `Debug` of its own (bitflags' `IterNames`, crossbeam's `Iter`) | a subclass of `Enumerator` named for the type, adding only those methods, so it keeps `peek`, `rewind`, and `StopIteration`. It keeps the crate's trait methods that Enumerable does not stand for (`DoubleEndedIterator::next_back`), each answering `nil` where Rust answers `None`; only `next` and `peek` raise `StopIteration`. A mutable iterator the crate lends for a block's life (kdl's `EntryIterMut`) yields each item once, so its `rewind` raises `TypeError` rather than lend an item a second time |
| an iterator type the crate defines, with neither `Copy` nor `Clone`, and no inherent method or `Debug` of its own (form_urlencoded's `ParseIntoOwned`) | a subclass of `Enumerator` named for the type, adding no method, whose `dup` and `clone` raise `TypeError`, as the row for a value of a type with neither does |
| a public macro that builds a value (usage's `spec_flag!`) | a module function named for the macro, `UsageLib.spec_flag`, taking what the macro takes as Ruby positional and keyword arguments, where a literal is a String and a `key = value` pair is a keyword, and answering what it expands to, through the builder calls the gem binds |

An iterator type whose methods go beyond `Iterator`, such as `remaining`
or its own `Debug` text, is a subclass of `Enumerator`, so that the
methods Ruby code expects of an enumerator (`peek`, `rewind`, and
`StopIteration` at the end) are still there, except that `rewind` of a
mutable iterator the crate lends for a block's life raises `TypeError`,
since going back would lend an item a second time
([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Iterating with a loan"). The subclass adds only the
methods and the `debug` text the crate's type has, and nothing else. An
iterator type without `Clone` is such a subclass even when it has neither,
so that its `dup` raises `TypeError`: a plain `Enumerator`'s `dup` makes one,
which no Rust caller can make of the type.

The two subclass rows cover the iterator types the bound crate defines,
which are part of its API. An iterator type from Rust's standard library,
such as `str::Split`, takes its Ruby counterpart, the plain `Enumerator`,
whatever `Debug` or `Clone` it has, as a Ruby `String` stands for std's
`String`
([ferro-url's design](../../../gems/url/docs/contributors/design.md), "Iterators").

idna's `to_user_interface` and global-hotkey's `set_event_handler` take
a block in place of their last parameter. Rust also calls
`set_event_handler` with `None`, so it takes `nil`. Two kinds of method
take one form only. A method that exists to hand a value to its closure
(notify-rust's `wait_for_action`) takes the block alone. A builder setter
that stores the closure (url's `encoding_override` and
`syntax_violation_callback`) takes the callable alone.

Rust's `Ordering` has three values and Ruby has no type for it: Ruby
code answers a comparison as `<=>` does, and `Array#sort`, `min`, and
`max` read a block's answer through `rb_cmpint`, which takes an Integer
of any size, a Float, a Rational, or any object that compares with 0.
Taking only an Integer would refuse a block `Array#sort` takes, and
reading the answer through `rb_cmpint` itself, rather than repeating its
rules, keeps the words of the Ruby that runs it for a refusal: Ruby
4.1.0-preview1 gives the reason, `comparator returned nil`, and Ruby
4.0.10 gives none (`bignum.c`, `rb_cmpint`).

A frozen, shareable value is not consumed because Rust's move of a value
nothing can change cannot be told from a copy, and a frozen object cannot
record that it was used up without changing
([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md), "Formatting and parsing").

An `Array` loses an iterator's laziness and cannot hold an endless
iterator.

A macro has no Ruby meaning, but what it builds does, and leaving it
unbound would leave something Ruby can match. An input on which an
expression of the expansion panics is refused first, as [the error
rule](#the-error-rule) says.

### serde's data model

| Rust | Ruby |
|---|---|
| a function generic over a type that implements serde's `Deserialize` or `Serialize`, in a crate that is a serde format (kdl's `de::from_str::<T>`, `se::to_string::<T>`) | the function, taking `T` as a leading argument, a description of the type in serde's data model, and with the other arguments alone reading or writing Ruby's data as a self-describing value. The description writes each of serde's kinds in serde's words: a Symbol for a kind without parts (`:bool`, `:i8` to `:u128`, `:f32`, `:f64`, `:char`, `:string`, `:bytes`, `:unit`, `:ignored_any`, and `:any` for Ruby's data), and an Array of the kind and its parts for the rest (`[:option, t]`, `[:seq, t]`, `[:tuple, t, ...]`, `[:map, k, v]`, `[:unit_struct, Klass]`, `[:newtype_struct, "Name", t]`, `[:tuple_struct, "Name", t, ...]`, `[:struct, Klass, {member: t}]`, and `[:enum, "Name", {Variant: v}]`, whose variants are `:unit`, `[:newtype, t]`, `[:tuple, t, ...]`, and `[:struct, Klass, {member: t}]`). A struct's description holds a `Data` class, whose members are the fields, in their order, and whose name is the struct's; a type that holds itself is an Array that holds itself. A description serde lacks raises `ArgumentError` or `TypeError` |
| a value of each of serde's kinds, which the function reads or writes for `T` | the Ruby value the row for the Rust type has: `true` or `false`; an Integer, which converts to its width; a Float; a one-character String for a `char`, a String for a string, and a String's bytes for a byte array; `nil` for the unit and for `None`, and the value for `Some`; an Array for a sequence, a tuple, and a tuple struct; a Hash for a map; an instance of its `Data` class for a struct and a unit struct; the value it wraps for a newtype struct; and an enum's variant as serde's default form writes one, the Symbol of its name for a unit variant, and a Hash of one pair from that Symbol to what it holds for any other (`{Variant: value}`, `{Variant: [a, b]}`, `{Variant: instance}`). What a type does with the values a format hands it is what serde's derive and serde's impls do for the Rust type the description stands for |

A serde format's functions are generic over the caller's type, and most
of what the format does is reached only through what that type asks
serde for: kdl reads the special field names `#0` and `#@port` from the
field names a struct passes to `deserialize_struct`, and writes a unit
variant only when a value calls `serialize_unit_variant`. A Ruby caller
has no Rust type, but has values that stand for each of serde's kinds, and
the type is a parameter of the function, which the const-generic row
already turns into a leading argument. So the type is a leading argument,
written in serde's data model, the vocabulary every serde format and type
already share and serde's documentation lists, so a gem invents no
schema. With no type, the function reads and writes Ruby's data as the
self-describing value it already was, so adding the type changes nothing
a caller had.

Each kind takes the Ruby value its row elsewhere in this table gives the
Rust type, so a struct is a `Data` class, as a struct with public fields
is, and a field named `#0` is a member named `:"\#0"`. Ruby has no sum
type, so an enum's variant takes the form serde's default representation
gives it, which serde_derive calls externally tagged and serde_json writes
as `"Variant"` and `{"Variant": value}` (serde_json 1.0.145
`src/ser.rs:214-221`, `:233-265`), with a Symbol for the name, as a
fieldless enum's variant is one; serde's `Unexpected`, which the trait
row covers, is written the same way. The description says which kind a
Hash of one pair is, a newtype variant that holds an Array or a tuple
variant, which no value could say alone.

A gem supplies the `Deserialize` that the described type lacks, and it is
what a Rust caller of the format writes: serde's derive for a struct, an
enum, and the struct kinds, and serde's impls for the rest, with their
texts and their checks, so a missing field, an unknown variant, and a
number outside its width raise as they would for the Rust type. serde
takes names as `&'static str`, so a name is a static Symbol's, which Ruby
keeps, and a list of field names, which serde takes as `&'static [&'static
str]`, is kept once for each distinct list
([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "serde's data model", which
also records the options that lost: Ruby's data alone, a `Data` class
alone, Ruby's `Struct`, a class per variant, a keyword argument, and a
schema the gem invents).

### Sending to another Ractor

| Rust | Ruby |
|---|---|
| a value that implements `Send` and is not frozen | another Ractor gets a copy of it, as a Rust caller hands a copy to another thread; on Ruby 4.0 an `Enumerator` subclass is refused with `Ractor::Error`, since Ruby 4.0 copies no Enumerator |
| a value that implements `Send` and `Sync` and not `Clone`, and is not frozen | another Ractor is refused it, with `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1; a frozen one is shareable, and another Ractor gets the object itself (arboard's `Clipboard`, global-hotkey's `GlobalHotKeyManager` on Linux and macOS) |
| a value whose type is not `Send`, or is `Send` and not `Sync` (global-hotkey's `GlobalHotKeyManager` on Windows, which holds an `HWND`) | another Ractor is refused it, frozen or not, since Ruby cannot make the object shareable: `Ractor.make_shareable` raises `Ractor::Error`, and an unfrozen send is refused as the row above has it |

A frozen object is shared: every Ractor that has it uses it at once, which
is what `Sync` allows and `Send` alone does not. So a gem declares a type
shareable only where it is `Sync` as well as `Send`, and asserts that when
it compiles, so a crate release that took `Sync` away fails the build.
Rust moves a value that is `Send` and not `Sync` to another thread and
cannot share it, and Ruby moves no typed object, so such a value has no
Ruby counterpart across Ractors and is refused as a value that is not
`Send` is.

A crate's `Sync` can be a promise its platform's API does not keep.
global-hotkey asserts it for its macOS manager, though Carbon's
`RegisterEventHotKey` is not thread safe and the crate calls it before it
takes its mutex. arboard asserts it for its `Clipboard`, though on macOS
and Windows two calls that reach the system's clipboard at once, through
separate `Clipboard`s, crash the process. A Rust author chooses where to share such a value, and a
frozen one in Ruby lets a second Ractor in, since Ruby's lock no longer
keeps the calls one at a time. The gem then serializes the calls that
reach the platform with a lock of its own, and a second Ractor waits its
turn, as the error rule has it
([ferro-global_hotkey's design](../../../gems/global_hotkey/docs/contributors/design.md), "Carbon's lock").
ferro-arboard's one lock, which every `Clipboard` in the process shares,
does it for arboard ([its design](../../../gems/arboard/docs/contributors/design.md), "The system's lock").
A gem can also hold a crate's `Send` type behind a lock the gem adds, which
makes the gem's type `Sync`, so the rule above holds of it. The future rfd
answers is `Send` alone, and ferro-rfd's `Future` holds it behind a `Mutex`
(`Sync` for what is `Send`), so a frozen one is shared and each waiter
takes the lock for one poll ([ferro-rfd's design](../../../gems/rfd/docs/contributors/design.md),
"Ractors").

Ruby 4.0 makes the copy with `clone`, which runs `initialize_copy`. Ruby
4.1 copies a typed data object only through a Marshal hook, so the class
answers private `_dump_data` and `_load_data` around a frozen, shareable
snapshot of the value, which Ruby hands to the receiver as it is
([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md), "Copies between Ractors").

A plain object (not typed data) is another case on Ruby 4.1.
4.1.0-preview1 asks it for a Marshal hook too, so its private
`marshal_dump` runs for the copy. Ruby's master, which RubyInstaller
builds for Windows, asks only typed data and other non-plain objects for
a hook, and copies a plain object field by field (`ractor.c`,
`courier_capture`). So on that Ruby, whatever hooks a plain object
defines, Ruby copies it, and a hook can neither shape the copy nor
make Ruby refuse the send. A plain object that is frozen and holds only
shareable objects is shareable, so another Ractor gets the object itself
and Ruby asks for no hook. Every value the gems give Marshal hooks is
such an object (arboard's `ImageData`, idna's enum values, notify-rust's
and rfd's tuple and unit variants, rfd's `FileHandle`), so its hooks
serve Marshal alone. A plain object that must be refused holds a typed data field with
no hook, which Ruby 4.1 refuses with `Ractor::Error` (`Native::NoClone`
in url, arboard, rfd, and usage-lib; [ferro-url's design](../../../gems/url/docs/contributors/design.md),
"Builders that borrow a Url").

A Rust caller can move a value without `Clone` to another thread but
cannot copy it, so no copy exists for a hook to give, and a hook that
made a second value (a second clipboard) would invent behavior the crate
lacks ([ferro-arboard's design](../../../gems/arboard/docs/contributors/design.md), "Ractors", and
[ferro-rfd's design](../../../gems/rfd/docs/contributors/design.md), "Ractors").

### Platforms, features, and the host

| Rust | Ruby |
|---|---|
| a Cargo feature | built in when Ruby reaches it; dropped when only Rust can; offered at install, by Cargo's own `--features` and `--no-default-features`, when it changes behavior, excludes another, or needs what not every machine has ([cargo-features.md](cargo-features.md)) |
| an item a Cargo feature gates | defined only when that feature is built; `FEATURES` lists the built ones |
| a `#[cfg(target_os)]` item or platform trait | defined only on that platform, so `respond_to?` answers |
| something the crate needs from the host application, which a Rust program supplies and Ruby's executable cannot (rfd's `common-controls-v6`, which needs the application's manifest to select Common Controls 6) | the gem supplies the equivalent (a manifest in rfd's extension that selects Common Controls 6), as the translation of that requirement, and documents it as a difference Ruby forces, in the gem's design document and in the RDoc a user reads |
| a raw pointer the crate follows, which a Ruby Integer cannot keep valid (rfd's AppKit `ns_view`) | a number the system looks up instead (the window's `windowNumber`), so no wrong Integer becomes memory corruption; where the system has no such number (a Wayland surface with its display), the input is refused where the crate would read through it ([`repository.md`](repository.md), "Window handles between gems") |

Supplying what the crate assumes the application has adds nothing the
crate lacks. Leaving the feature unoffered because `ruby.exe` carries no
manifest would leave the crate's item unbound for a reason Ruby can
answer.

### Core Ruby classes

| Rust | Ruby |
|---|---|
| an extension trait on a type the crate does not own (time's `ext::NumericalDuration`) | a refinement of the Ruby class, in a module named for the trait, brought into scope with `using` as Rust's is with `use`; nothing outside that scope changes |
| an item that would change a core Ruby class (`::Time`, `Array`, `Integer`) | a refinement, in a module named for what it adds, brought into scope with `using`, as the extension-trait row has it; never a monkey patch |

A monkey patch would change the class for every gem in the process.
ferro-time binds its `ext` traits as refinements. A binding that could
only be written by changing a core class is written as a refinement, and
is not deferred for that reason.

### Deprecated, hidden, and private items

| Rust | Ruby |
|---|---|
| a `#[deprecated]` item | bound, as every public item of the bound version is, and marked deprecated in Ruby the way the gem's RDoc and Ruby's deprecation warnings allow |
| a `#[doc(hidden)]` item, a Cargo feature that only exposes one (url's `expose_internals`) or only changes one (notify-rust's `debug_namespace`), a macro-support helper (`__*_unchecked`, `__private`) | unbound, and recorded in the gem's design document as outside the crate's public API, never as a deferral; a native layer may call one to build what the crate's macro builds, binding nothing from it (ferro-time's `format_description!`) |
| an item whose type is `pub(crate)`, or `pub` inside a private module that the crate does not re-export | unbound, and recorded in the gem's design document as outside the crate's public API, never as a deferral. A value of such a type that the public API hands out (notify-rust's `SPEC_VERSION`) is bound by what the gem's Ruby answers for it |
| an impl converting into or from a type of another crate that the crate does not re-export (url's `From<idna::Errors> for ParseError`, arboard's `TryInto<wl_clipboard_rs::…::ClipboardType>`, kdl's `From<kdlv1::KdlDocument>`) | where a Ferro gem binds the other crate's version, bound: the method takes or answers that gem's value through the gem's public Ruby interface, as an ordinary Ruby value, with no dependency between the gems' native layers, since a gem's Rust cannot take another gem's wrapped value (ADR 003). url's `ParseError.from` is the example, and takes ferro-idna's `Errors`. Where no Ferro gem binds that crate's version, as none binds wl-clipboard-rs, or kdl 4.7.1, which is not kdl's latest release, no Ruby value can hold the type, so the impl is impossible to bind, and the RDoc gives the crate's method that composes the conversion, where there is one (kdl's `parse_v1`) |

Each gem's design document (`gems/<folder>/docs/contributors/design.md`)
says how it marks a deprecated item, and a gem does it one way
throughout. Deprecated is the crate's word for "prefer another item",
and the item stays in the crate's public API at that version, so an
audit that finds it unbound has found something Ruby could match
([CONTRIBUTING.md](../../../CONTRIBUTING.md), "What the project is").

A hidden item is no part of what the gem binds, because the crate's
authors tell its users not to call it. It is not "impossible to bind",
and no project's need for it changes that, because the crate is the only
answer key. No code outside the crate can name a `pub(crate)` type or
one in a private module, so its items are no part of what the gem binds
either. [notify-rust's design](../../../gems/notify_rust/docs/contributors/design.md), "What the gem does
not bind", lists its `HintMessage`, `TimeoutMessage`, `ImageMessage`,
and handle conversions as the example.

An impl that converts into or from a type of another crate, one the crate
does not re-export, is bound where a Ferro gem binds that crate's version.
The impl's counterpart is a method of the gem that binds the crate with
the type, and a Rust caller finds it there: url's `From<idna::Errors>
for ParseError` is `ParseError.from`, which takes the `Errors` that
ferro-idna binds (idna is the crate url parses hosts with, which url does
not re-export). The method takes or answers the other gem's value as the
Ruby value that gem's public interface gives, because magnus refuses a
wrapped object that another extension made ([ADR 003](../adr/003.md)), so
no gem's Rust can take another gem's value, and the two gems' native layers
depend on each other not at all. ferro-url recognizes the `Errors` by the
name of its class or of an ancestor, `Ferro::Idna::Errors`, as ferro-rfd
recognizes a window handle ([`repository.md`](repository.md), "Window
handles between gems"), and raises `TypeError` for any other value. It
reads nothing from it, because url's impl drops the `Errors` and answers
`IdnaError`, since an `Errors` has no detail for the answer to carry
([ferro-url's design](../../../gems/url/docs/contributors/design.md),
"ParseError"). A conversion that read the other value would read it through
the other gem's public methods, never through its native layer.

Where no Ferro gem binds the other crate's version, as none binds
wl-clipboard-rs, or kdl 4.7.1 (kdl's `kdlv1`, which is not kdl's latest
release), no Ruby value can hold the type and the impl is impossible to
bind. The RDoc says what a Rust caller has there, so a reader who finds the
impl in the crate learns where the Ruby code goes instead, and gives the
crate's method that composes the conversion, where it has one: a Rust
caller of kdl converts a kdl 4.7.1 document with `From<kdlv1::KdlDocument>`,
and `KdlDocument.parse_v1` is the parse of KDL 1 text and that conversion in
one call.

## The error rule

Errors a gem raises where its crate would not follow one rule. Each
gem's design document records its cases.

- A crate's error classes are raised only for what the crate returns.
- An input the crate would panic on is refused first, as AGENTS.md
  requires, with the crate's own variant, or with `ArgumentError` or
  `RangeError` and the panic's text verbatim. Where the panic is for an
  index or a key the receiver does not have, the refusal raises the class
  Ruby raises for the same failure, as `Array#fetch` and `Hash#fetch` do:
  `IndexError` for an index out of range and `KeyError` for a missing key,
  with the panic's text (kdl's `KdlNode#[]`, [ferro-kdl's
  design](../../../gems/kdl/docs/contributors/design.md), "Index"). A Rust test that drives the real panic
  pins each such refusal.
- An input on which the crate recurses without end, so that no stack is
  large enough and the call would end the process, is refused with
  `ArgumentError`, naming what the cycle holds: first, where a check
  before the call can find it (usage-lib's `include` of a file that
  includes itself, `gems/usage_lib/docs/contributors/design.md`, "Include
  cycles"), and otherwise as the call runs, where the gem's code takes
  part in each level and the stack the gem started runs short
  (ferro-kdl's typed reads, [its
  design's](../../../gems/kdl/docs/contributors/design.md) "The stack
  guard"). Input the crate would recurse through deeper than that stack
  holds, through the gem's code, is refused the same way.
- Where no check before the call can find such an input, as with usage's
  mount `run` (`gems/usage_lib/docs/contributors/design.md`, "Inputs refused when usage panics"),
  the caught panic, known by its whole message, raises that class and
  text instead.
- A call the crate panics on because it comes from the wrong thread, as
  rfd does for a macOS dialog started on a thread AppKit cannot show it
  from, is refused first when a check before the call can find it, and
  otherwise its caught panic is raised, with `ThreadError`, Ruby's class
  for a call from the wrong thread, and the panic's text.
- Any other caught panic raises the gem's base `Error` as
  "<crate> panicked: ...".
- A method the crate makes panic with `unimplemented!` for the receiver
  it is given, as notify-rust's async methods do on a handle dbus-rs
  made, is refused first with `NotImplementedError`, Ruby's class for an
  operation that is not implemented, and the panic's text.
- A breach of Ruby's own rules (a wrong type, a missing block, a frozen
  receiver, a consumed value, allocation) raises the built-in class Ruby
  itself raises for it, never a crate class.
- A change to a value while it lends a place to the block of a `&mut`
  accessor, which Rust's borrow checker refuses when it compiles, raises
  `RuntimeError`, from any thread, as Ruby's `Hash` raises one for a key
  added during its iteration, rather than letting the store at the
  block's end lose it (kdl's `KdlNode#entries_mut`, [ferro-kdl's
  design](../../../gems/kdl/docs/contributors/design.md), "Borrows").
- The gem's own machinery is not a source of errors. It waits rather
  than refuses, as Ruby's `Mutex` makes a second thread wait, never runs
  blocking work with the GVL held, and falls back to the crate's own
  behavior when a helper cannot start. Where a wait could never finish,
  such as a thread re-entering work it already holds, the gem raises the
  built-in class Ruby raises for that (`ThreadError`), documented and
  tested.

One kind of call stands outside "never runs blocking work with the GVL
held": a crate's run loop that calls back into Ruby, as tao's
`EventLoop::run` does. Such a loop keeps the GVL, and hands it to the
Ruby threads waiting for it once in each turn, so what the rule is for
still holds: other threads run while the loop waits. Releasing the GVL
around the loop and taking it back for each callback is not sound, for
the reasons Tokra's
[ADR 012](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/adr/012.md)
records.

## Platform items

The native layer reports the platform it was built for, so the gem's
Ruby defines a platform trait's module exactly where the crate compiles
the trait, as the table's `#[cfg(target_os)]` row has it.

## Ractors

Ferro adds no Ractor design beyond the table's rows for sending a value
to another Ractor. A gem exposes the crate's types as plain Ruby
objects. It marks the extension Ractor-safe only where the crate's types
allow calls from any thread, and it freezes and shares objects only
where the crate's types are `Sync`. Tokra's Ractor rules stay in
Tokra's plugins, which decide where a Ferro object lives. `unsafe`
beyond what magnus wrapping needs, such as marking an extension
Ractor-safe or releasing the GVL, carries what AGENTS.md asks of it.

magnus finds the Ruby class of each type a gem wraps the first time Ruby
wraps one, with `Module#const_get` under a `OnceLock`. Ractors that each
make their first object at once leave one to look the class up, which may
wait at a GC barrier, while the rest wait in the lock without joining it,
and the process hangs ([ferro-arboard's design](../../../gems/arboard/docs/contributors/design.md),
"Ractors"). So `Init_` resolves that lookup for every type a gem wraps,
on the main Ractor, and each gem's test helper calls
`ClassLookups.watch` (`tasks/class_lookups.rb`), which fails a test in
which magnus looks a class up.

Ruby copies the members of a `Data` class onto a subclass the first time
anything reads them: `Data.members` writes `__members__`, and the first
`Data#initialize` with keywords writes `__back_members__`
(`struct_ivar_get` and `struct_member_pos`, `struct.c` lines 39-57 and
149-160, the same in Ruby 4.1.0-preview1 and 4.0.10). Two Ractors that make
the first instances of a subclass at once can read one of the two half
written, and `Data#initialize` raises `TypeError`, "corrupted struct"
(setdef/Ferro#262). So a gem that defines `class X < Data.define(...)`
ends its load with `DataMembers.resolve`, which makes both reads on the
main Ractor for every `Data` subclass named under the gem's module, so no
Ractor makes the first write. Each gem carries its own copy
(`lib/ferro/<name>/internal/data_members.rb`): an installed gem holds only
its own files, and no gem depends on another. Each gem's test helper calls
`DataMembers.watch` (`tasks/data_members.rb`), which adds a test that
fails for each subclass whose members the load left unread, found by
reading them again and seeing the class change. The suite does not race
Ractors at the subclasses: a race fails only by chance, and not at all on
a Ruby without the fault, so it would be slow and would pass without the
fix in a gem with few subclasses, where the test fails every time.

### Ruby 4.0's Ractor barrier on Windows

On Windows, Ruby 4.0 can hang a process in which a Ractor starts a
garbage collection, with or without any gem loaded. A GC inside a
Ractor starts the VM barrier, and `rb_ractor_sched_barrier_start` (Ruby
v4.0.9 `thread_win32.c:932-963`) waits until every Ractor counts as
blocking. A Ractor counts as blocking only when all its threads are in
blocking regions (`ractor.c:781-790`, called from `thread.c:1535`).
`Ractor#value` waits in `rb_nogvl` (`ractor_sync.c:950-960`), so the
main thread counts, but `sleep` and `Queue#pop` wait through
`native_sleep`'s `THREAD_BLOCKING_BEGIN` (`thread_win32.c:341-370`,
`thread.c:170-178`), which does not. The barrier interrupts the main
Ractor's running thread once (`ractor.c:813-828`), and that thread
sleeps in `rb_nogvl`, which a barrier interrupt does not wake, so the
main Ractor joins only when one of its threads next takes the VM lock.
POSIX counts running threads instead (`thread_pthread.c:1439-1444`). A
sleeping thread, then `Ractor.new { GC.start }.value`, hangs on Windows
with no gem loaded. Ruby replaced the Windows scheduler with the POSIX
one in commit 90e729c9bc, first released in 4.1.0-preview1.

Minitest's executor threads and the test watchdog keep threads asleep in
a test process, and a child process has only its main thread. So each
gem's Ractor tests run their scripts in a child Ruby on Windows, and in
the test process elsewhere, and each gem's README warns Windows users on
Ruby 4.0.

## Ruby's `Time` and `Date`

ferro-time binds the time crate as the module `Ferro::Time`, with the
crate's `Date` as `Ferro::Time::Date` ([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md),
"Names"). Every Ferro gemspec loads its `version.rb`, so wherever
ferro-time is in a bundle, `Ferro::Time` exists, and a bare `Time`
written anywhere inside `module Ferro` resolves to it instead of Ruby's
class.

So code inside `module Ferro`, in every gem but ferro-time, writes
`::Time` and `::Date` for Ruby's classes, in `lib/` and in `sig/` alike;
ferro-time's `Time` and `Date` are the crate's types and stay bare
there. RuboCop's `Lint/ConstantResolution`, limited to `Time` and `Date`
and to `gems/*/lib` outside ferro-time, refuses a bare one in Ruby, and
a tooling test (`test/tasks/test_top_level_constants.rb`) refuses one in
the signatures, which RuboCop does not read. A later gem whose module
name shadows another core constant adds that name to both.
