# Translating a Crate to Ruby

A Ferro gem mirrors its crate one to one
([`repository.md`](repository.md)), and translates each Rust construct
that has no Ruby meaning rather than porting it, in the order
[ADR 006](../adr/006.md) records. This document holds the translations
every gem makes, so that each gem makes them the same way, with the reason
for each where a reader would not guess it.

## The table

The table comes in groups by subject. Other documents, code comments,
and tests cite a row by the subject in its left column ("the
consumed-value row", "the `Copy` row").

### Names

| Rust | Ruby |
|---|---|
| crate `arboard` | gem `ferro-arboard`, `require "ferro/arboard"`, module `Ferro::Arboard` |
| crate with a hyphen, `notify-rust` | gem `ferro-notify_rust`, with folder, task names, and commit scope `notify_rust`; `require "ferro/notify_rust"`, module `Ferro::NotifyRust` |
| crate whose package and library names differ, `usage-lib` with `[lib] name = "usage"` | named after the package: gem `ferro-usage_lib`, `require "ferro/usage_lib"`, module `Ferro::UsageLib` |
| type, method, and variant names | kept: `Clipboard#get_text`, `ImageData`, `Error::ContentNotAvailable` |

A hyphen becomes an underscore, as Cargo makes it one for the name Rust
code imports. RubyGems' [naming
guide](https://guides.rubygems.org/name-your-gem/) joins the words of
one name with an underscore and marks an extension with a dash, so
`Bundler.require` loads `ferro/notify_rust` with no `require:` option,
where a kept hyphen would have it look for `ferro/notify/rust`. The gem
takes the package's name because crates.io, docs.rs, and a dependency
use it, and a library's name can be another crate's package, as `usage`
is.

### Values

| Rust | Ruby |
|---|---|
| `Result<T, E>` | returns `T`, or raises |
| `Option<T>` | `T` or `nil` |
| a tuple | a new, unfrozen `Array` of its items in order, each by the row for its type; a `Result` inside one is the value, not a raise. A tuple parameter takes an `Array` of that length, and raises `ArgumentError` for another |
| `String`, `&str`, `Cow<str>`, `impl Into<Cow<str>>` | `String` |
| a parameter `impl Into<T>` for a type `T` of the crate's | exactly the Ruby values that `T`'s `From` impls stand for, converted as `T.from` converts them, and `TypeError` for any other class |
| a trait of another crate that the crate implements for its types (miette's `Diagnostic`, serde's `de::Error`) | each trait method is a method of the gem's class, under its name, answering what the crate's impl answers, or the trait's default; no module is named for the trait. A type of the other crate that no row covers is the value Ruby already has for what it holds, never a class: a span is a `Range`, a fieldless enum a `Symbol`, a struct a `Hash` of its fields by name, a data-holding enum as serde's default form writes it (`:Seq`, `{Bool: true}`), and a trait object the Ruby counterpart of the value behind it, or a `Hash` of the trait's answers, keyed by method name with `message` for its `Display` text, where that type has no class. A parameter of such a type takes the same value. A method with a public field's name is the class method the field-and-method row gives. A method whose answer no Ruby value can hold is impossible to bind |
| a trait the crate defines for a caller to implement (urlpattern's `RegExp`) | any Ruby object that answers the trait's methods, under their names; no module is named for the trait for a caller's class to include. A crate's own implementation of it, for a type of its own or of another crate, is bound with the rest: a concrete implementation, such as urlpattern's `quirks::EcmaRegexp`, is its own class, and one for a type that Ruby holds as a core class, as a `String` holds urlpattern's default, `regex::Regex`, is a refinement of that class, as the extension-trait row has it, in a module named for the trait (`using Ferro::Urlpattern::RegExp`), which refines the class's singleton class with the trait's functions that take no receiver and the class with its methods. A Ruby object that a native value holds stays reachable by the garbage collector, as ADR 009's consequence on magnus has it, and a panic or a Ruby exception inside one of its methods follows [the error rule](#the-error-rule). Where a trait method answers `Result<_, ()>`, the gem's base `Error`, or a subclass, raised from the Ruby method is the crate's `Err(())`; any other exception, and any exception from a method that has no `Err` to answer, propagates as itself |
| `Vec<u8>`, `&[u8]`, `Cow<[u8]>` | binary `String` |
| `PathBuf`, `&Path`, `impl AsRef<Path>` | `String` |
| `Display` | `to_s` |
| `Debug` | `debug`, the crate's `Debug` text exactly; `inspect` stays Ruby's |
| a fieldless enum's integer value (`Urgency::Low as u8`) | `to_i` |
| std's `Instant` | a `Numeric` number of seconds on the monotonic clock, as `Process.clock_gettime(Process::CLOCK_MONOTONIC)` answers |
| std's `Duration` | in, any `Numeric` number of seconds; out, a `Rational` number of seconds |
| a `W: io::Write` parameter | an object that answers `write`, or a `String`, appended to. An `IOError` or `SystemCallError` its `write` raises is the crate's `io::Error`, and any other `StandardError` becomes an `IOError` |
| a `W: fmt::Write` parameter | an object that answers `write`, or a `String`, appended to, given each piece of text as a `String`. Any `StandardError` its `write` raises is the crate's `fmt::Error`, and is the `cause` of the error the crate's `Err` becomes |
| `char`, `Vec<char>`, `&[char]` | a one-character `String`, and an `Array` of them for a sequence |
| lifetimes, `Send`/`Sync` bounds | dropped; documented where they change behavior |
| a method that only turns a borrowing type into an owning one (`to_owned`, `into_owned`) | bound. It answers the receiver where its type is the same in Ruby, and the counterpart of the owning type otherwise |

Ruby has no tuple, and multiple assignment takes an `Array` apart, so
`year, month, day = date.to_calendar_date` reads as Rust's `let`.

`inspect` stays Ruby's because Rubyists rely on what it shows.

A `Duration` comes out as a `Rational`, as `Time#subsec` does, never as
`ActiveSupport::Duration`, whose calendar arithmetic is not a
`Duration`'s and whose gem a non-Rails app should not need. Having no
Ruby class for a Rust type is a reason to choose a value Ruby has for it,
never a reason to leave the items that use it unbound.

Rust checks an `impl Into<T>` when it compiles and Ruby when the call
runs, so a value of any other class raises `TypeError` rather than being
coerced by a guess. Taking only `T` would make a Ruby caller write a
conversion that Rust leaves implicit.

A trait's impl is in the crate's source, so its methods are part of what
the gem binds, and Ruby code asks a value for a method by name, so the
methods go on the class. The other crate's types get no class, because a
class would claim a name the crate does not have, and a second gem whose
crate implements the same trait would need a second class for the same
type, so Ruby code could not take both gems' values alike. serde's
default form for an enum (serde_derive's externally tagged form) is the
one every serde format already writes. A trait method whose answer has
behavior no Ruby value has, such as a handle only the other crate takes,
is impossible to bind.

A caller's method signals the crate's `Err(())` by raising the gem's
`Error`, the class the gem raises for an `Err(())` it answers, so a class
that delegates to the gem's own implementation, such as
`Quirks::EcmaRegexp.parse`, passes the error back unchanged. Any other
`StandardError` would have done as well, but then a bug inside the
caller's method, such as a `NoMethodError`, would become the crate's
error; and a Ruby method does not report a failed constructor by
answering `nil` or `false`.

A crate's implementation of its trait for a type of another crate is
part of what a Rust caller reaches by bringing the trait into scope
(`use urlpattern::regexp::RegExp`), so it is bound. Where Ruby holds that
type as a core class, giving it the trait's methods changes the core
class, which the core-class rows make a refinement, and `using` its
module reads as Rust's `use`. A class of the gem's for the type would
claim a name the crate does not have, as the row for another crate's
trait says, and functions that take the String would make code that
calls the trait's methods on any regular expression type tell a String
from the rest. ferro-urlpattern's design records the options that lost.

A method that only makes a borrowing type owning changes nothing in
Ruby, where a String is always owned; it is bound all the same, because
a method the crate has stays.

### Errors

| Rust | Ruby |
|---|---|
| an error enum | an exception class per variant under the crate's `Error < StandardError`, with the crate's `Display` text as the message |
| `Result<T, ()>` | raises the gem's base `Error`, whose message gives the crate function (`url::Url::set_port returned Err(())`), since `()` has nothing to show |
| `Result<T, String>` | raises `RuntimeError` with the message, as `raise "text"` does |
| an error type from Rust's standard library (`ParseIntError`) | raises the built-in class Ruby raises for the same failure (`ArgumentError`, as `Integer("x")` does), with Rust's `Display` text |
| an error type the crate re-exports from another crate | the crate's tree of classes, as the error-enum row makes it |
| an error type of another crate that the crate does not re-export, from a trait method the gem binds (miette's `MietteError`) | the built-in class Ruby raises for the same failure, with the type's `Display` text (`OutOfBounds` as `IndexError`), as for a standard-library error |
| std's `Error` trait on a type the crate defines | `source` answers the Ruby counterpart of what the crate's `source()` returns, or `nil`. `description` and `cause` are bound and marked deprecated, as the crate's trait marks them; on an exception class, `cause` is Ruby's own `Exception#cause`, which the gem does not override |
| a public field whose type is `Result<T, E>` | the reader answers `T`, or raises `E`'s class, as the `Result` row has it for a method; `to_h` and `deconstruct_keys` show the stored value, with `nil` for an `Err` that carries nothing |

On Unix, an `io::Error` with an OS code raises the `Errno` class of that
code, as `File.open` does, and its message is Ruby's. Elsewhere, and
with no code, it raises `IOError` with Rust's text, since Windows' codes
are not `errno` values.

A Rust caller reaches `source` through the trait and walks an error's
chain with it, so it is part of what the crate has. It is not Ruby's
`Exception#cause`, which Ruby sets to the error being handled when this
one was raised. Rust's deprecated `cause` means that same thing, so on an
exception class the translation is Ruby's method; a gem that defined its
own would change what every `raise` inside a `rescue` sets. A `Data`
class has no `Exception#cause`, so it gets the crate's method.

A crate that gives an error no type gets no invented one from the gem,
not even for the error rule's catch-all for a panic. Which errors a gem
raises where its crate would not is [the error rule](#the-error-rule).

### Structs, enums, and builders

| Rust | Ruby |
|---|---|
| a struct with public fields | `Data.define`, with `==`, `eql?`, and `hash` as the equality rows allow |
| a struct that is `#[non_exhaustive]` or has a private field, and that the crate takes back into itself | a class that wraps the native value, with a reader and a writer per public field. A `Copy` one is a frozen `Data` class instead, changed with `Data#with` |
| a tuple variant's fields (`AlreadyRegistered(HotKey)`) | positional: `deconstruct` and `to_a`, so `in AlreadyRegistered[hotkey]` reads as Rust's pattern does; no reader names the crate does not give |
| a variant's fields with names (`Error::Unknown { description }`) | `deconstruct_keys` and a reader for each, so `in Unknown(description:)` reads as Rust's pattern does, and no `deconstruct` except the one `Data` gives |
| a method answering `&mut` into an enum variant's payload | impossible; Ruby code stores a new variant instead |
| a method that takes `&mut self` and changes the receiver | changes the receiver and answers `nil` for `()`, or what the crate answers; a frozen receiver raises `FrozenError`, and nothing a reader answered or a `dup` made changes with it |
| a method answering `&mut` into a value the gem wraps in a class, or into a `Vec` | takes a block, the reference's scope, and yields a copy that is the caller's (an `Array` of copies for a `Vec`); when the block ends, however it ends, an asynchronous exception included, the copy is stored and frozen, once. A receiver the block froze refuses the store with `FrozenError` unless the block is already raising, and a copy not stored is not frozen. With a block it answers what the block answers; without one, a frozen copy, so a chain that would change a lost copy raises. A `None` answers `nil` and yields nothing |
| a method answering `&mut` into a place Ruby holds as a frozen value (an enum value, a `Data` class, an `Option` lent whole) | takes a block, yields the frozen value, and stores what the block answers, which must be of the place's class, or `nil` for `None`, else `TypeError`. With a block it answers what the block answers; without one, the value |
| a borrowing builder (`clipboard.get().text()`) | an object that holds its receiver: `clipboard.get.text` |
| an owning builder, each method taking `mut self` and answering `Self` | an object whose methods change it and answer it; the terminal method uses the builder up, as the consumed-value row has it. A `Copy` builder is a frozen value, whose methods answer new ones |
| a builder method and a public field of one name | one method, told apart by arity: no argument reads the field, one argument is the builder |
| a method and a public field of one name that both take no argument | the field keeps the name on the instance; the method is a class method that takes the receiver, as Rust's fully qualified call spells it |
| `Default` | `Klass.default`; `new` only where the crate has `new` |
| `From` (`X::from(v)`) and `FromIterator` | class methods `X.from` and `X.from_iter`; `from_iter` takes anything that answers `each` |
| a `From` impl into a type of Rust's standard library (`From<Url> for String`) | the conversion method Ruby's protocols call for that type, on the value converted: `to_s`, `to_path`, `to_i`; it consumes nothing |
| `FromStr` and `TryFrom<T>` | class methods `X.from_str(s)` and `X.try_from(value)`, raising where Rust returns `Err`; `TryFrom<&str>` and `TryFrom<String>` are one method |
| a const generic parameter | on a function, a leading positional argument; on a type, a value the Ruby object holds, given where Rust names the type (`Iso8601.new(config)`, `Unit::Second[60]`), the parameter's default being the plain constant. Values of different parameters are different types: `==` is false and `<=>` `nil` between them, and a method Rust gives only some parameters exists only on those values |
| a type parameter bounded by a trait of the row above | follows the const-generic row: on a function where Rust gives it no default (`parse_constructor_string::<R>`), a leading positional argument, the class whose instances implement the trait; on a type with a default (`UrlPattern<R = regex::Regex>`), a `regexp:` keyword that defaults to the crate's default. `Data`'s `[]` is taken, so the turbofish spelling is not available, and the RDoc says so as a difference Ruby forces. The default path stays native, so that only a caller's own class pays for calls into Ruby |
| a field or a method whose name is one that Ruby's own protocols call (`hash`, `eql?`, `==`, `class`, `object_id`, `send`) | that method stays Ruby's. A field stays a member, reachable through `new`, `with`, `to_h`, and pattern matching, and its reader is Ruby's method. A method of the crate's that takes an argument Ruby's does not is told apart by arity (`UrlPattern.hash(pattern)` is the crate's, and `UrlPattern.hash` with no argument is `Class#hash`). The RDoc says so where the reader will look |
| a class method that makes a value, on a class that holds a value or a `Data` class | answers an instance of its receiver, so `Sub.new` answers a `Sub` |
| a class method that looks up one of a closed enum's predefined values | answers that value whatever the receiver |
| a method that derives a value from an instance | a copy (`with`, a frozen builder's methods) answers an instance of the receiver's class; a value the crate computes answers the crate's type |

The last three rows follow Ruby's own classes: `Class#new`, `Data.[]`,
and `Array.[]` answer an instance of the subclass that calls them, while
`Encoding.find` answers the predefined value; `dup` and `Data#with` keep
the receiver's class, while Ruby 3.0 made `Array#flatten` and `String#*`
answer the base class (Bug #6087, #10845). No document states a rule
for these, so the rows follow what Ruby does
([setdef/Ferro#281](https://github.com/setdef/Ferro/issues/281)).

A struct the crate takes back into itself has hidden state, which
`Data.define` would drop, and `Data` would give it a constructor from its
fields that Rust code outside the crate cannot write. So it is a
wrapping class that keeps Rust's ownership rules: an object a function
answers is the caller's and unfrozen; a reader answers a frozen copy,
deeply, so `spec.cmd.help = x`, which reads like Rust's place
expression, raises `FrozenError` instead of changing a copy and losing
the change; a writer stores a copy, since Rust's move leaves nothing
aliased.

Ruby holds every enum variant as a value that does not change, so a
mutable reference into one has nothing in Ruby to point at. A block is
the closest Ruby has to the scope of a mutable borrow, which is why the
`&mut` rows take one, and store at its end.

A method and a field that both take no argument cannot share a Ruby
name, and the class method keeps the crate's name, so nothing is
invented.

A `From` impl into a standard-library type has no class of the gem's to
hold its `from`: `String.from(url)` would need a refinement of a core
class, and two gems' refinements of `String.from` replace each other.
Ruby's conversion protocols already call a method for each such type on
the value converted, so the gem binds the impl as that method.

Rust compiles a type for each value of a const parameter, and Ruby has
one class, so the parameter becomes what the instances hold. A unit
whose Ruby counterpart is a frozen value takes its parameter with `[]`,
which reads as Rust's turbofish.

### Equality and copies

| Rust | Ruby |
|---|---|
| a type's `==` | follows the crate's `PartialEq`, by variant and fields, with no hidden state, message, or backtrace; where the crate has none, Ruby's identity |
| a type's `eql?` and `hash` | follow the crate only where it derives `Hash` as well as `Eq`, and stay Ruby's identity otherwise |
| a type with `PartialOrd` and `Ord` | `include Comparable`, with `<=>` following the crate's order and answering `nil` for another class; a type whose `==` is not its order's equality defines `==` itself; and `max(other)` and `min(other)`, which answer the receiver or `other` itself, as `Ord::max` and `Ord::min` do, so that on a tie `max` answers `other` and `min` the receiver (where `[a, b].max` and `[a, b].min` answer `a`), and which raise `TypeError` for an `other` that is not of the receiver's type (all the variants of an enum are one type, and the values of different const parameters are different types) |
| a type with `PartialOrd` and not `Ord` | `<=>` answering what `partial_cmp` answers, and `<`, `<=`, `>`, `>=` answering what Rust's `lt`, `le`, `gt`, `ge` answer, with no `Comparable`; another class raises `ArgumentError` from the four operators |
| an error type that derives `PartialEq` | `==` compares as the derive does, not as `Exception#==`, which also compares messages and backtraces |
| a `Copy` type's value | `dup` and `clone` answer the value itself, as for an `Integer`; `clone(freeze: false)` raises `ArgumentError` |
| a value of a type with neither `Copy` nor `Clone`, not an exception or `Data` class | `dup` and `clone` raise `TypeError` |

A gem adds no equality the crate lacks, so where the crate has no
`PartialEq`, two values built alike, a `dup`, and a `Marshal` copy all
differ. Ruby requires `eql?` objects to hash alike, and a type with no
derived `Hash` has no crate hash to follow, so a `Data` class drops
`Data`'s value equality wherever the crate lacks the derive it follows.

`Comparable` has no `max` or `min`, and Ruby's `[a, b].max` answers `a`
on a tie, where `Ord::max` answers `b`. A type's own `max` and `min` are
bound so that a caller who reads the crate's documentation gets the
crate's answer, and the difference shows only when two values compare
equal without being the same object. `Ord::max` takes `Self`, so a type
that `<=>` compares with other types, by `PartialOrd<Other>`, still
refuses them there: a unit of time with another const parameter, and
`Unit::Second` beside the variant it equals, are other types, as the
const-generic row says, and raise `TypeError`.

`Comparable` cannot say that a pair has no order: its `<` raises where
Rust's `lt` answers `false`. So a `PartialOrd` without `Ord` keeps the
crate's four methods, and `clamp` and `between?`, which need `Ord` in
Rust, do not exist. A type whose `PartialEq` and `PartialOrd` disagree,
as kdl's `KdlValue` equals NaN to NaN and orders it nowhere, keeps both
as the crate has them.

No Rust caller outside the crate can copy a value with neither `Copy` nor
`Clone`, so a Ruby copy would be a value Rust has no way to make. An
exception class keeps Ruby's copies, since `raise` sets a backtrace on
the instance, and so does a `Data` class, since a Rust caller builds
another from the public fields.

The `Copy` row has three exceptions: a `Data` class keeps `Data`'s
`dup` and `clone`, which answer a frozen copy; an exception class keeps
Ruby's, since one instance cannot be shared once raised; and a `Copy`
type the gem holds as a mutable value, such as form_urlencoded's `Parse`
iterator, copies its state where it stands, as Rust's copy is
independent.

### Functions, closures, and iterators

| Rust | Ruby |
|---|---|
| a closure argument (`Fn`, `FnMut`, `FnOnce`) | a callable, else `TypeError`. A closure that is the last parameter is a block in its place; giving both raises `ArgumentError`, as does giving neither where Rust requires one |
| a closure answering `Ordering`, or an `Ord` key | a callable answering what `Array#sort`'s block answers, read through Ruby's `rb_cmpint`, so a `nil` raises in the words `Array#sort` uses on that Ruby |
| a method that consumes `self` | a block form wherever Rust ties something to the end of a scope, as `File.open` takes a block; without one, a consumed value raises on further use, as a closed `IO` does. A frozen, shareable value is not consumed |
| a method returning `impl Iterator` or a standard-library iterator, or a crate iterator the next two rows do not cover | an `Enumerator`, or a class with Rust's `next`, `each`, and `Enumerable`; never an `Array` |
| an iterator type the crate defines, with an inherent method or its own `Debug` | a subclass of `Enumerator` named for the type, adding only those methods and the crate's trait methods Enumerable does not stand for (`next_back`), which answer `nil` at the end; only `next` and `peek` raise `StopIteration`. A mutable iterator lent for a block's life raises `TypeError` from `rewind` |
| an iterator type the crate defines, with neither `Clone` nor an inherent method or `Debug` | a subclass of `Enumerator` named for the type, whose `dup` and `clone` raise `TypeError` |
| a public macro that builds a value (`spec_flag!`) | a module function named for the macro, taking what it takes as positional and keyword arguments and answering what it expands to |

An `Array` loses an iterator's laziness and cannot hold an endless one.
A subclass of `Enumerator` keeps `peek`, `rewind`, and `StopIteration`
that Ruby code expects, except that a mutable iterator cannot go back
without lending an item twice.

A method that exists to hand a value to its closure takes the block
alone, and a builder setter that stores the closure takes the callable
alone.

Rust's `Ordering` has no Ruby type: Ruby code answers a comparison as
`<=>` does, and `Array#sort` reads a block's answer through `rb_cmpint`,
which takes any object that compares with 0. Reading through `rb_cmpint`
itself takes every block `Array#sort` takes, and keeps that Ruby's words
for a refusal.

A frozen, shareable value is not consumed, because Rust's move of a
value nothing can change cannot be told from a copy, and a frozen object
cannot record that it was used up.

A macro has no Ruby meaning, but what it builds does, so leaving it
unbound would leave something Ruby can match.

### serde's data model

| Rust | Ruby |
|---|---|
| a function generic over a `Deserialize` or `Serialize` type, in a crate that is a serde format (kdl's `de::from_str::<T>`) | the function, taking `T` as a leading argument, written in serde's data model: a Symbol for a kind without parts (`:bool`, `:i8` to `:u128`, `:f32`, `:f64`, `:char`, `:string`, `:bytes`, `:unit`, `:ignored_any`, and `:any` for Ruby's data), an Array of the kind and its parts for the rest (`[:option, t]`, `[:seq, t]`, `[:tuple, t, ...]`, `[:map, k, v]`, `[:unit_struct, Klass]`, `[:newtype_struct, "Name", t]`, `[:tuple_struct, "Name", t, ...]`, `[:struct, Klass, {member: t}]`, `[:enum, "Name", {Variant: v}]`). A struct's description holds a `Data` class, and a type that holds itself is an Array that holds itself. A description serde lacks raises `ArgumentError` or `TypeError`. With no type, the function reads and writes Ruby's data as a self-describing value |
| a value of each of serde's kinds | the Ruby value the row for the Rust type has, and an enum's variant as serde's default form writes one: a Symbol for a unit variant, and a Hash of one pair from that Symbol to what it holds for any other |

A serde format reaches most of what it does through what the caller's
type asks serde for, such as kdl's special field names, and a Ruby
caller has no Rust type. The type is a parameter of the function, which
the const-generic row already makes a leading argument, written in
serde's data model, the vocabulary every serde format and type already
share, so a gem invents no schema. The gem supplies the `Deserialize`
that a Rust caller would derive, so a missing field, an unknown variant,
and a number outside its width raise as they would for the Rust type.
ferro-kdl's design ("serde's data model") records the options that lost.

### Sending to another Ractor

| Rust | Ruby |
|---|---|
| a value that implements `Send` and is not frozen | another Ractor gets a copy, as a Rust caller hands a copy to another thread; on Ruby 4.0 an `Enumerator` subclass is refused, since Ruby 4.0 copies no Enumerator |
| a value that implements `Send` and `Sync` and not `Clone`, not frozen | refused, with `TypeError` on Ruby 4.0 and `Ractor::Error` on Ruby 4.1; a frozen one is shareable |
| a value that is not `Send`, or is `Send` and not `Sync` | refused, frozen or not |
| a value that is not `Send` only for what its Ruby counterpart leaves out, such as a pointer that Ruby holds as a number | as the rows above have the rest of it |

A frozen object is shared, which is what `Sync` allows and `Send` alone
does not, so a gem declares a type shareable only where it is `Sync` as
well as `Send`, and asserts that when it compiles, so a crate release
that took `Sync` away fails the build. Ruby moves no typed object, so a
value that is `Send` and not `Sync` has no Ruby counterpart across
Ractors.

raw-window-handle's handles aren't `Send`, since they hold pointers. A
Ruby handle holds a number in the place of each, which the system looks up,
or which a gem refuses to follow (the raw-pointer row, "Platforms, features,
and the host"). So a thread can do nothing with a handle from another that it
couldn't with one it made from the same Integer, and a frozen handle is
shared.

A crate's `Sync` can be a promise its platform's API does not keep:
global-hotkey's macOS manager and arboard's `Clipboard` crash or
misbehave when two threads reach the system at once. A Rust author
chooses where to share such a value, but a frozen one in Ruby lets a
second Ractor in, so the gem serializes the calls that reach the
platform with a lock of its own, and a second Ractor waits its turn.

Ruby 4.0 copies a value with `clone`, and Ruby 4.1 copies a typed data
object only through a Marshal hook, so a class that may be copied
answers private `_dump_data` and `_load_data` around a frozen snapshot.
A plain object that is frozen and holds only shareable objects is shared, with no hook, and a plain object that must be refused holds a typed data field with no hook, which Ruby 4.1 refuses, since Ruby's master copies a plain object field by field whatever hooks it defines. A value without `Clone` gets no hook, because a hook that made a second
value, a second clipboard, would invent behavior the crate lacks.

### Platforms, features, and the host

| Rust | Ruby |
|---|---|
| a Cargo feature | built in, dropped, or offered at install ([cargo-features.md](cargo-features.md)) |
| an item a Cargo feature gates | defined only when that feature is built; `FEATURES` lists the built ones |
| a `#[cfg(target_os)]` item or platform trait | defined only on that platform, so `respond_to?` answers |
| something the crate needs from the host application, which a Rust program supplies and Ruby's executable cannot | the gem supplies the equivalent, as rfd's extension carries the manifest that selects Common Controls 6, and documents it as a difference Ruby forces |
| a raw pointer the crate follows, which a Ruby Integer cannot keep valid | a number the system looks up instead; where the system has none, the input is refused where the crate would read through it ([`repository.md`](repository.md), "Window handles between gems") |

Supplying what the crate assumes the application has adds nothing the
crate lacks, and leaving the feature unoffered because `ruby.exe` has no
manifest would leave the crate's item unbound for a reason Ruby can
answer.

### Core Ruby classes

| Rust | Ruby |
|---|---|
| an extension trait on a type the crate does not own (time's `ext::NumericalDuration`) | a refinement of the Ruby class, in a module named for the trait, brought into scope with `using` as Rust's is with `use` |
| an item that would change a core Ruby class | a refinement, never a monkey patch |

A monkey patch would change the class for every gem in the process. A
binding that could only be written by changing a core class is written
as a refinement, and is not deferred for that reason.

### Deprecated, hidden, and private items

| Rust | Ruby |
|---|---|
| a `#[deprecated]` item | bound, and marked deprecated as the gem marks every deprecated item |
| a `#[doc(hidden)]` item, a Cargo feature that only exposes or changes one, a macro-support helper | unbound, and recorded in the gem's design document as outside the crate's public API, never as a deferral; a native layer may call one to build what the crate's macro builds |
| an item whose type is `pub(crate)`, or `pub` in a private module the crate does not re-export | unbound, recorded the same way. A value of such a type that the public API hands out is bound by what the gem answers for it |
| an impl converting into or from a type of another crate that the crate does not re-export, and a field, parameter, or variant that holds one (`UrlPatternInit`'s `base_url`, `UrlPatternMatchInput::Url`, `Error::Url`) | bound where a Ferro gem binds that crate's version, taking or answering that gem's value: as the crate's own value where the gem uses that gem's library, and through its public Ruby interface where it doesn't; impossible to bind where none does, and the RDoc gives the crate's method that composes the conversion, if any. The gem locks the other crate at the version that gem binds, a test fails when the two locks differ, and the gem depends on the other gem, since the crate's own API names the type and a Rust caller of the crate always has it |

Deprecated is the crate's word for "prefer another item", and the item
stays in the crate's public API, so an audit that finds it unbound has
found something Ruby could match. A hidden item is no part of what the
gem binds, because the crate's authors tell its users not to call it,
and no code outside the crate can name a `pub(crate)` type.

An impl, field, parameter, or variant with another crate's type is bound
where another gem binds that crate, because a Rust caller finds it there.
A gem that uses the other gem's library takes its wrapped value, since the
one type record is in that library ([ADR 010](../adr/010.md)), as
ferro-urlpattern takes ferro-url's `Url`. It takes a value Ruby holds as a
plain object by the conversions in that library
([`repository.md`](repository.md), "Which crates, in which gem"). A gem with a copy of the crate of
its own works through the other gem's public Ruby interface, recognizing
its value by class name, since magnus refuses a wrapped object another
extension made, so the two gems' native layers don't depend on each other.
The Ruby gems may depend on each other all the same
([`repository.md`](repository.md), "Which crates, in which gem").

## The error rule

Errors a gem raises where its crate would not follow one rule. Each
gem's design document records its cases.

- A crate's error classes are raised only for what the crate returns.
- An input the crate would panic on is refused first, as the "Security"
  section of CONTRIBUTING.md requires, with the crate's own variant, or
  with `ArgumentError` or `RangeError` and the panic's text verbatim. A
  panic for an index or a key the receiver lacks raises `IndexError` or
  `KeyError`, as `Array#fetch` and `Hash#fetch` do. A Rust test that
  drives the real panic pins each such refusal.
- An input on which the crate recurses without end, so that the call
  would end the process, is refused with `ArgumentError` naming what the
  cycle holds: first where a check before the call can find it, and
  otherwise as the call runs, where the gem's code takes part in each
  level and the stack it started runs short.
- Where no check before the call can find a panicking input, the caught
  panic, known by its whole message, raises that class and text instead.
- A panic because a call comes from the wrong thread is refused first
  where a check can find it, and otherwise raised, with `ThreadError` and
  the panic's text.
- Any other caught panic raises the gem's base `Error` as
  "<crate> panicked: ...", except in a crate with no error type, which
  has no base `Error` and whose gem raises `RuntimeError` with the same
  text, as `raise "text"` does.
- A method the crate makes panic with `unimplemented!` for its receiver
  is refused first with `NotImplementedError` and the panic's text.
- A breach of Ruby's own rules (a wrong type, a missing block, a frozen
  receiver, a consumed value) raises the built-in class Ruby raises for
  it, never a crate class.
- An append to a String a caller gave, whose result would be `2**31`
  bytes or more where the running Ruby's lengths are 32 bits (Ruby 4.0
  on Windows), is refused first with `ArgumentError`, "string sizes too
  big", the message of `String#<<` for a longer result, so the caller
  gets what Ruby gives for the same append to a String that shares
  nothing. A result of exactly `2**31 - 1` bytes, the longest String
  there, is made by joining the bytes in a new String and giving the
  target a copy of it, `target.replace((target + text).dup)`, since Ruby
  4.0 on Windows ends the process in `String#<<` and
  `String#append_as_bytes` for that length, a shared target or a short
  one (setdef/Ferro#275, #406), and a String of it is one Ruby can hold,
  which the crate's caller gets. A gem asks whether lengths are 32 bits
  with `String.new(capacity: 2 ** 62)`, as
  `gems/form_urlencoded/lib/ferro/form_urlencoded/serializer.rb` does, where a
  comment says what each error means. It refuses nothing where Ruby holds
  the result.
- A change to a value while it lends a place to a `&mut` accessor's
  block, which Rust's borrow checker refuses when it compiles, raises
  `RuntimeError`, as `Hash` does for a key added during its iteration,
  rather than letting the store at the block's end lose it.
- The gem's own machinery is not a source of errors. It waits rather
  than refuses, as Ruby's `Mutex` makes a second thread wait, never runs
  blocking work with the GVL held (a call that reads the process
  environment is the one exception), and falls back to the crate's
  own behavior when a helper cannot start. Where a wait could never
  finish, such as a thread re-entering work it holds, it raises
  `ThreadError`.

A call that reads the process environment keeps the GVL, though it can
block. Ruby's `ENV[]=` writes under a VM lock that an extension can't
take, so only the GVL keeps another thread from changing the environment
while the crate reads it. ferro-dirs's design document has the sources
([`gems/dirs/docs/contributors/design.md`](../../../gems/dirs/docs/contributors/design.md),
"The GVL").

A crate's run loop that calls back into Ruby, as tao's `EventLoop::run`
does, keeps the GVL and hands it to waiting threads once each turn, so
other threads still run while it waits. Releasing the GVL around the
loop and taking it back for each callback is not sound, for the reasons
Tokra's
[ADR 012](https://github.com/setdef/Tokra/blob/trunk/doc/contributors/adr/012.md)
records.

## Ractors

Beyond the rows for sending a value, a gem marks its extension
Ractor-safe only where the crate's types allow calls from any thread,
and leaves where an object lives to the project that uses it. Two races
at load are Ferro's to prevent in every gem: magnus's first lookup of a
wrapped type's class, and Ruby's first read of a `Data` subclass's
members. `tasks/class_lookups.rb` and `tasks/data_members.rb` explain
each, and every gem's test helper loads both, so a gem whose load leaves
either unresolved fails its suite.

### Ruby 4.0's Ractor barrier on Windows

On Windows, Ruby 4.0 can hang a process in which a Ractor starts a
garbage collection while another thread sleeps, with no gem loaded;
Ruby 4.1 replaced the Windows scheduler that has the fault. Minitest and
the test watchdog keep threads asleep, so every gem's Ractor tests run
their scripts in a child Ruby on Windows, and every gem's README warns
Windows users on Ruby 4.0.

## Ruby's `Time` and `Date`

ferro-time's `Ferro::Time` and `Ferro::Time::Date` shadow Ruby's classes
inside `module Ferro` wherever ferro-time is bundled, so every other gem
writes `::Time` and `::Date`, as `.rubocop.yml` explains and enforces
for `lib/` and a test for `sig/`. A later gem whose module name
shadows another core constant adds that name to both.
