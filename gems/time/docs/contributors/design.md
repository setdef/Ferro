<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-time

ferro-time binds time, Rust's date and time crate, as `Ferro::Time`: its
six instant types, `UtcOffset`, `SignedDuration`, `Month` and `Weekday`,
its iterators and units, every version of format description with the
items it parses into, the well-known formats, `Parsed`, every error type,
and the extension traits. This document explains the gem to the people
who change it: how its Ruby and Rust halves divide the work, why each
translation from Rust is the one it is, where the traps are, and what
the gem leaves unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md); this document records how
ferro-time applies them and the cases they leave to the gem.

## Sources

The gem binds time 0.3.55, the latest release, with time-core 0.1.9,
whose `unit` module and leap-year functions time re-exports, and
time-macros 0.2.32, which the `macros` feature builds and the gem
carries for its macros ("Macros"). magnus 0.9.4 and
rb-sys 0.9.130 are the versions every Ferro gem locks. Run
`cargo metadata --format-version 1` in `gems/time` and open the directory
of each package's `manifest_path` to read the source the gem builds.

Citations are `file:line` in time 0.3.55's `src/` unless they name
another crate. time is `MIT OR Apache-2.0`, "Copyright (c) Jacob Pratt
et al." (its `LICENSE-MIT`), so the gem's code is too, and prose or code
taken from time, such as the ported tests and the panic messages the
native layer copies, sits between SPDX snippet comments with that line.

## Why time is a gem

`repository.md` skips a crate that duplicates Ruby's standard library.
time does not. Ruby's `::Time` and `::Date` have no value for a UTC
offset alone, no format-description language, and parse ISO 8601, RFC
3339, and RFC 2822 by other rules, with other errors. A Ruby program that
must accept and refuse exactly the strings a Rust program does, such as
the dates Tauri's notification plugin reads with time's ISO 8601 parser,
needs time's parser and its messages.

## Names

The crate's root types sit under `Ferro::Time` with their own names, so
`Ferro::Time::Time` and `Ferro::Time::Date` are time's types and stand
beside Ruby's `::Time` and `::Date`. time's modules are Ruby modules:
`format_description` is `FormatDescription`, its `well_known` module
`FormatDescription::WellKnown`, `parsing` is `Parsing`, and `util`,
`iter`, `unit`, and `ext` are `Util`, `Iter`, `Unit`, and `Ext`.

A bare `Time` inside `module Ferro` refers to `Ferro::Time` wherever
ferro-time is loaded, since Ruby looks a constant up in the enclosing
modules before `Object`, and every Ferro gemspec loads its `version.rb`,
so a bundle holding ferro-time defines the module in every process.
[`translation.md`](../../../../docs/contributors/design/translation.md), "Ruby's `Time` and `Date`", has
the rule this forces on the other gems and the checks that enforce it.
Inside ferro-time a bare `Time` and `Date` are the crate's types, and
Ruby's are always `::Time` and `::Date`.

`PrimitiveDateTime` and `Duration` are type aliases in Rust, the names
`PlainDateTime` and `SignedDuration` had before 0.3.54, which time keeps
without deprecating them (`lib.rs:160-173`). Each is a constant holding
the same class, so `Duration.equal?(SignedDuration)`, and class names and
`debug` say `PlainDateTime` and `SignedDuration`, as Rust's type names
and `Debug` do.

## How the halves divide the work

Ruby holds the public API: every class, constant, RDoc, and RBS
signature, and every argument check that Rust's type checker would make,
but an integer's, which the native layer makes as it converts the
integer ("Numbers"). The extension defines a private module, `Ferro::Time::Native`, with a
function per crate call, and the wrapped types.

Each of time's value types is a wrapped Rust value whose Ruby class is
the public class itself: `Ferro::Time::Date` holds a `time::Date`, with
no Ruby object between the two. Only native functions make one, and each
freezes the object as it wraps it, so a value never exists unfrozen.

Ruby turns most arguments into the shapes the native layer takes before
it calls a native function (`internal/arguments.rb`): a Month as its number, a
format description as an encoding the native layer rebuilds ("Crossing
to Rust"), and seconds as the parts of a std `Duration`. So a wrong
argument raises Ruby's `TypeError` before anything reaches time.

## Values

### Copy values

Every date, time, offset, and span type in time is `Copy` with private
fields, and no method changes one. So a Ruby value is frozen, shareable,
and holds the Rust value itself, which no Ruby code can reach. There is
no lock on any of them.

`==`, `eql?`, `hash`, and `<=>` call time's `PartialEq`, `Eq`, `Hash`,
and `Ord`, and a type that derives `Ord` includes `Comparable`. Two
derives surprise a Ruby reader:

- `OffsetDateTime` compares and hashes by instant
  (`offset_date_time.rs:43-82`), so two values in different offsets can
  be `==` and the same Hash key.
- `Weekday` derives no `Ord`, since "order is dependent on context"
  (`weekday.rs:14`), so it is not `Comparable`, and `Weekday::Monday <
  Weekday::Tuesday` raises `NoMethodError`.

`dup` and `clone` answer the value itself, as for an `Integer`, which is
what the translation table's `Copy` row requires: a copy stays frozen,
shareable, and equal. `clone(freeze: false)` raises `ArgumentError`, as
it does for an Integer.

### Subclasses

A class method that makes a value answers an instance of its receiver
(`translation.md`, the rows for a class method that makes a value), so
`Sub.from_hms(1, 2, 3)` answers a `Sub`. The native layer wraps a value in
the class given in its `wrap` attribute, and many native functions make
values, so none takes the receiver. Each Ruby class method
passes what the native layer answered through `Arguments.wrap_as`, which
holds a copy of the value in the receiver's class (`Ruby::obj_wrap_as`)
and freezes it, and leaves a value already of the receiver's class as it
is, so only a subclass pays for a second object. The copy is the same value,
since time's types are `Copy`. A subclass instance is shareable between
Ractors as any other value is, because the data type's flags decide that,
and not its class.

The format description's classes are Ruby, so they take the receiver
without the native layer. A `Component` variant checks that its modifier
is the one for its variant, and a modifier value gives its name to the
native layer, both by finding the variant's key in the registry of
variants (`Arguments.variant_key`), from the class or the nearest
ancestor the registry holds, where the class's name would be empty for an
anonymous subclass and another for a named one. A modifier's `default`
builds the receiver from the fields of the default
(`Arguments.data_as`), as Rust's `default()` builds a new value; the
class itself still answers the one value it always did. A closed enum's
`default`, such as `Padding.default`, answers its variant whatever the
receiver.

An error class whose Rust type is a struct, such as `ConversionRange` or
`ComponentRange`, converts with `try_from` as `TryFrom<Error>` does, into
a value of the receiver's type, so on a subclass an argument that is
not already an instance of it becomes one, built with what the argument
holds. The classes that are enums in Rust, such as `Format` and `Parse`,
keep refusing `from` and `try_from` on every receiver but the enum
itself, because their variants are their subclasses and Rust's variants
have no conversions.

### Enums

Unit-variant enums (`Month`, `Weekday`, the modifier enums, the ISO 8601
configuration enums, `Unit::Unit`) are classes whose only instances are
frozen constants, one per variant, equal by identity, with `new`
private. Each holds a private index the native layer reads, so Rust
rebuilds the variant from it.

A fieldless enum's integer value is `to_i`, as the translation table has
it. `Month` (`From<Month> for u8`) and `Weekday` (`#[repr(u8)]`,
`weekday.rs:16-33`) answer Rust's number: 1 for January, 0 for Monday.
The ISO 8601 `FormattedComponents`, `DateKind`, and `OffsetPrecision`,
and the modifier enum `TrailingInput`, are exhaustive and fieldless, so
each variant's `to_i` is its discriminant. The other modifier enums and
`Unit` are `#[non_exhaustive]`, which Rust forbids casting outside the
crate, so they have no `to_i`.

### Conversions

`FromStr`, `TryFrom`, and `From<X> for Y` follow the translation
table's `FromStr` and `From` rows ([`translation.md`](../../../../docs/contributors/design/translation.md)). A conversion into a
type Ruby already has is the method Ruby names it with: `From<Month> for
u8` is `Month#to_i`, and the conversions into a std `Duration` and a
`SystemTime` are `#to_r` and `#to_time` ("std's Duration", "System
time"). Every value-to-value conversion time has is bound this way, and
the gem adds none: there is no conversion to or from Ruby's `::Date`,
since time has none for any of its date types.

## Mutable values

`Parsing::Parsed` and the iterators are the gem's only mutable values:
time's setters and `next` take `&mut self`, so a Ruby `Parsed` or
iterator changes in place, as a Rust `let mut` binding does.

Each holds its Rust value behind a `Mutex`, and the lock is held only to
copy the value out or write it back. Every crate call works on the copy,
so no Ruby code, and no crate code, runs while the lock is held, and a
block that re-enters the object cannot deadlock it.

A `Parsed` is the wrapped Rust value itself. An iterator is an
`Enumerator` ("Iterators"), and the methods Enumerator defines read
Enumerator's data from the object (`enumerator_ptr`, Ruby
v4.1.0-preview1 `enumerator.c`), so an object magnus wraps cannot be
one. Its Rust value lives in a private native object it holds instead,
`Native::DateIter`, `Native::MonthIter`, `Native::WeekdayIter`, or
`Native::Rev`, whose lock that is.

`Parsed` and each native iterator class have an allocator, because
Ruby's `dup` needs one. What it allocates is a value the public API also
builds (an empty `DateIter` from `Date::MAX` to `Date::MIN`, a
`MonthIter` from January, a `WeekdayIter` from Monday, a reversed
`MonthIter`, a default `Parsed`), and `initialize`, `initialize_copy`,
or `_load_data` replaces it at once. `initialize_copy` is Rust's
`Clone`, and refuses to overwrite a frozen object. An iterator's
allocator is Enumerator's, so `DateIter.allocate` makes an Enumerator
nothing has initialized, whose methods raise `ArgumentError`,
"uninitialized enumerator", as Enumerator's methods raise for one.
`Iter::Rev` undefines `allocate`, since only `rev` makes one in time,
and one from Ruby's allocator would be of neither kind ("Rev").

A frozen `Parsed` or iterator raises `FrozenError` from every method that
would change it, and a frozen iterator from `peek` and `rewind` too, as
a frozen Enumerator does. The Ruby side checks first, because magnus's
own check leaves the receiver out of the message, where Ruby's has it
("can't modify frozen Ferro::Time::Iter::DateIter: #<...>"). `Parsed`'s
native check stays behind it. An iterator's native object is never
frozen, and nothing outside the gem reaches it, so the Ruby check is the
iterator's only one.

time derives no `Hash` on any of them, so `eql?` and `hash` stay Ruby's
identity. The iterators derive `PartialEq`, which compares state, so two
`DateIter`s from the same dates are `==` until one advances; `Parsed`
derives none, so `==` is identity.

### Copies between Ractors

A mutable value is not shareable: `Ractor.make_shareable` refuses one,
frozen or not, and moving one is refused. Passing one to `Ractor.new` or
`Ractor#send` gives the other Ractor a copy that changes apart from the
original, as a Rust caller hands a `Clone` of a `Send` value to another
thread. The translation table's row for a value that implements `Send`
and is not frozen has this rule; how the gem keeps it differs by Ruby,
and Ruby 4.0 cannot keep it for an iterator.

Ruby 4.0 copies an unshareable object for another Ractor with `clone`,
which runs `initialize_copy` (Ruby v4.0.9 `ractor.c`, `copy_enter`), and
copies a typed data object only when every object it refers to is
shareable (`obj_traverse_replace_i`, `obj_refer_only_shareables_p`). An
Enumerator refers to its generator, which is not, so Ruby 4.0 refuses to
copy an iterator, with `Ractor::Error`, "can not copy
Ferro::Time::Iter::MonthIter object.", a difference Ruby 4.0 forces, as
[ferro-url's design](../../../url/docs/contributors/design.md), "Ractors", records for ferro-url's `Parse`. A
`Parsed` copies. Ruby 4.0 refuses to move an iterator too, but it
reaches the iterator's instance variable first, so its message names
the native object's class: "can not move Ferro::Time::Native::MonthIter
object."

Ruby 4.1 calls no `clone`. It copies a typed data object only through
Marshal's hooks, `_dump_data` on the sender's object and `_load_data` on
an object it allocates for the receiver, and otherwise refuses the send
with `Ractor::Error`, "can not copy Ferro::Time::Iter::MonthIter object."
(Ruby v4.1.0-preview1 `ractor.c`, `courier_hook_of`;
`ractor_sync.c`, `ractor_prepare_payload`). So each mutable class defines
both hooks, privately: `Parsed` and the native iterator classes in the
native layer (`copy.rs`), and the iterators in Ruby, around the same
native snapshot:

- `_dump_data` answers a `Native::Snapshot`, a frozen, shareable object
  holding a clone of the Rust value and the name of the class it came
  from: the public class, for an iterator's. Ruby 4.1 hands a shareable
  result to the receiver as it is.
- `_load_data` clones the snapshot's value into the new object, or for an
  iterator into a new native object it holds, and refuses a frozen object
  (`FrozenError`) and a snapshot of another class (`TypeError`), so a
  `Rev::Weekdays` never holds a `Rev<MonthIter>`.
- `_dump_data` on an iterator a method used up raises the `IOError`
  `dup` raises.

Ruby 4.1 then copies the object's instance variables, so an iterator's
native object also crosses, through the hooks of its class, and the copy
ends up holding that one. Both carry the same value, and both start a
copy's `rewind` at the place it was copied, as `dup` does. The iterator
has hooks too, because Ruby 4.1 copies an Enumerator only through them,
and because Marshal calls only the outer object's, so the `TypeError`
Marshal raises has the public class's name in it.

A snapshot holds Rust's value, not its public state, because time keeps
the iterators' fields private and a state read back through the public
API would not be exact: a `DateIter` that `nth` ran past its last date
keeps a front that no constructor makes ("Iterators").

Marshal calls the same two hooks, and time gives none of these values a
serialized form. So a `Snapshot` answers Marshal's call with the
`TypeError` Ruby raised before the hooks existed, "no _dump_data is
defined for class Ferro::Time::Iter::MonthIter", and `Marshal.load`
cannot make a `Snapshot`, which has no allocator.

Ruby 4.0 never calls the hooks for a Ractor, so `test_iter.rb` and
`test_parsed.rb` call them as Ruby 4.1 does, on every Ruby, and
`test_ractor.rb` sends each kind of value to another Ractor, expecting
Ruby 4.0's refusal of an iterator there. Ruby 4.1
also words two messages differently from 4.0, a refused move and a
coerced comparison that answers `nil`, and the tests expect the words of
the Ruby they run on.

## Panics

magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so no input reachable from Ruby may reach a
panic in time. time documents its panics in each `# Panics` section:
arithmetic past the representable range (`Date + Duration`,
`Duration::days(i64::MAX)`, `to_offset` past `Date::MAX`), a NaN or
overflowing float (`seconds_f64`), and division by zero. The infinite
iterators' `count` and `last` panic too ("Iterators").

The native layer refuses each before time runs. Where time has a checked
twin (`checked_add`, `checked_sub`, `checked_neg`, `checked_to_offset`,
`checked_to_utc`, `checked_seconds_f64`), it calls the twin. Where time
has none, it checks the condition time's `expect` checks: the
`checked_mul` in `SignedDuration::weeks` to `minutes`, the range test in
`nanoseconds_i128`, the day steps of the private
`checked_next_occurrence` and `checked_prev_occurrence`
(`date.rs:1046-1108`), and the steps `From<SystemTime>` takes. A refusal
raises `RangeError` with time's panic text, or `ArgumentError` for a
failed `assert!`, such as `(-1.0).std_seconds`, as the error rule of
`translation.md` has it.

The texts are copied, and a Rust test drives each real panic beside the
refusal and compares the two, at both ends of each range, so a later
time that rewords a panic fails the build. The texts depend on the path,
which is why each is pinned where it is raised:

- `Result::expect` appends the error's `Debug`, so `SignedDuration + std`
  past `i64` seconds panics with "overflow converting
  `std::time::Duration` to `time::SignedDuration`: ConversionRange", and
  `Timestamp`'s overflow with "resulting value is out of range: Positive"
  or "...: Negative", after the private `Overflow` it fails with
  (`timestamp.rs:862-914`).
- `From<SystemTime>`, and `PlainDateTime`, `UtcDateTime`, and
  `OffsetDateTime` plus a std `Duration`, panic with `Date`'s "overflow
  adding duration to date" when the whole days leave the range, and with
  "resulting value is out of range" only when the clock then wraps past
  the last day. The gem detects the wrap through the public `Time + std`,
  which wraps exactly when the new time is earlier, since the part of a
  day it adds is under a day.
- The occurrence methods panic for an `n` of zero with the overflow
  message, not a message about zero.

Division by an integer zero raises `RangeError` with Rust's "attempt to
divide by zero", not Ruby's `ZeroDivisionError`, because the error rule
has every refused panic raise the panic's text.

Every crate call also runs under `catch_unwind`, `guarded` in `lib.rs`,
as a net. A panic no check foresaw raises `Ferro::Time::Error` with
`time panicked: <message>`. The native `eq`, `cmp`, `hash`, `Display`,
and `Debug` run under it too, though time's derives cannot panic and no
test can reach the net there.

### Compile-time errors

Since time 0.3.47, formatting a type with a well-known format that needs
more than the type holds is a compile-time error: `Rfc3339` and
`Rfc2822` need a date, a time, and an offset
(`formatting/formattable.rs:702-708`, `:808-814`), and an ISO 8601
configuration needs the components it formats (`:927-946`). Ruby has no
compile time, so `format` raises `TypeError` with time's assertion text,
as a refusal by Rust's compiler stands for a wrong type.
`parse_borrowed` and `parse_owned` take time's const version parameter
as their first argument, and any version but 1, 2, or 3 raises
`TypeError` with time's "invalid version provided".

### The leap second time's public API cannot refuse

time's `TryFrom<Parsed> for UtcDateTime` builds the local date and time
and calls the panicking `to_utc` (`parsing/parsed.rs:1308-1350`), and
every `UtcDateTime.parse` goes through it, so `9999-12-31 23:00 -05`
would panic. `try_from`, `parse`, and `parse_with_defaults` first take
the same input, or the same `Parsed`, through `OffsetDateTime`'s
conversion, which runs time's `UtcDateTime` steps one for one but keeps
the offset (`parsing/parsed.rs:1352-1393`), and refuse with `RangeError`
and `to_utc`'s message, "local datetime out of valid range", when
`checked_to_utc` has no answer (`utc_refusing`, `parsed.rs`). A missing
offset hour means UTC, which cannot leave the range.

One case escapes that check: a leap second (second 60, which only the
well-known formats accept) whose instant is not a month's last, where
`OffsetDateTime` refuses before it builds the instant and `Time` will not
convert the parsed hour and minute. There the gem runs time's own
conversion with the panic caught quietly and turns it into the same
refusal. `lib.rs` installs a panic hook at load that stays silent only
while `quietly` runs on the current thread and passes every other panic
to the hook it replaced. Each extension links its own copy of std, so
the hook governs this gem's panics only. `Timestamp` without a Unix
timestamp takes the same `UtcDateTime` conversion, so it takes the same
refusal ("Timestamp").

## Numbers

Integers cross through magnus, which raises `RangeError` outside the
Rust parameter's type: `u8` for a day, `i32` for a year, `i128` for
nanoseconds.

magnus converts any Numeric through Ruby's `to_int`, which cuts a Float
or a Rational toward zero, where Rust's compiler refuses a float. So
before magnus converts an integer argument, the native layer refuses a
Numeric that is not an Integer with `TypeError`, "no implicit conversion
of Float into Integer" (`integer.rs`). An object that is not a Numeric
and answers `to_int` still converts, by Ruby's implicit conversion. The
check sits beside magnus's range check, as the type in each integer
parameter's signature (`Int(year): Int<i32>`), because every integer
argument crosses there, where a check in Ruby would be repeated in each
of the hundred or so methods that pass one. An integer the gem's Ruby
computes, such as a month's number or a `::Time`'s seconds, takes
magnus's conversion alone, since no caller's argument reaches it.

`SignedDuration * n` and `/ n` take an Integer through the `i32` impl,
the type Rust gives an integer literal, and a Float through the `f64`
impl. The other integer impls do not behave like `i32`'s: the unsigned
ones reinterpret the bits as signed before they widen (`cast_signed!`,
`signed_duration.rs:1627-1716`), so in Rust `duration * 200_u8`
multiplies by -56 and `duration * 3_000_000_000_u32` by -1,294,967,296,
and no impl multiplies by an integer outside `i32`. Ruby has one Integer
and one Float, so the `i8`, `i16`, `u8`, `u16`, `u32`, and `f32` impls
have no operator; the named `_f32` methods, such as `seconds_f32` and
`as_seconds_f32`, round through a 32-bit float as Rust's do. A Rust test,
`duration::tests::what_time_computes_passes_through`, pins the
reinterpretation.

time's reflexive `Mul<SignedDuration> for i32` and `for f64`
(`signed_duration.rs:1657-1668`, `:1757-1768`) are reached without
changing `Integer` or `Float`: `2 * duration` asks the right-hand value
to `coerce` the left (`rb_num_coerce_bin`, Ruby v4.0.9 `numeric.c`), and
`SignedDuration#coerce` answers the number in a private wrapper,
`SignedDuration::Scalar`, whose `*` computes `duration * number`, the
pattern Ruby's `Matrix::Scalar` uses. The wrapper also carries the
std `Duration` impls with a number on the left ("std's Duration"), and
refuses every other operator in Ruby's words, so `2 < duration`
raises the `ArgumentError` it would raise without `coerce`.

## std's Duration

`std::time::Duration` has no Ruby class. The translation table makes it
any `Numeric` number of seconds going in and a `Rational` number of
seconds coming out, exact to the nanosecond, as Ruby's `Time#subsec`
is. Going in (`Arguments.std_duration`):

- A Float crosses through core's `Duration::try_from_secs_f64`, which
  rounds the Float's exact value to the nearest nanosecond, ties to even,
  and refuses a negative, NaN, infinite, or too large one with
  `ArgumentError` and core's text, as ferro-arboard reads seconds.
- Any other Numeric is exact: its Rational value is rounded to the
  nanosecond the same way, and its whole seconds cross as a `u64`, so
  magnus refuses a negative or too large count with `RangeError`.

With that, every operation time offers with std's type is bound:
`SignedDuration.try_from(seconds)` and `#to_r` for the two `TryFrom`s
(`signed_duration.rs:1423-1455`), `#unsigned_abs`, `+` and `-` with
seconds on either side, `seconds / duration`, `==` and `<=>` with
seconds both ways, `Date#checked_add_std` and `#checked_sub_std`, and
`+` and `-` with seconds on every date and time type. The comparisons
answer rather than raise: a number no std `Duration` holds, such as a
negative one, is unequal and unordered. `Integer#==` asks the right-hand
value (`num_equal`, Ruby v4.0.9 `numeric.c`), so `60 == Duration::MINUTE`
answers as Rust's impl the other way does. `eql?` and `hash` stay the
type's own, as Rust's `Hash` is.

Rust picks an impl by the operand's type, and Numeric stands for both a
count and a span, so the operator chooses between them, as in Rust:

- `duration * 2` and `duration / 2` are counts, while `duration + 2` is
  two seconds.
- `date + 86_400` adds a day and `date + 1` adds none, since
  `Add<std::time::Duration> for Date` adds the span's whole days, while
  Ruby's `::Date + 1` adds a day. The README says so.
- `Div<std::time::Duration> for SignedDuration` has no operator, since
  `/` by a number is already the count; its value is
  `duration / SignedDuration.try_from(seconds)`, which both impls compute
  through `as_seconds_f64`.
- Rust's `*Assign` impls are Ruby's `+=` and `-=`, an operator and an
  assignment, so `AddAssign<SignedDuration> for StdDuration`, which
  keeps the std type and panics where it cannot
  (`signed_duration.rs:1520-1530`), has no counterpart: in Ruby,
  `x += duration` leaves a `SignedDuration` in `x`.

## System time

`SystemTime` is the system clock's instant, and Ruby's value for it is
`::Time`. time's `From<SystemTime>` impls are `OffsetDateTime.from(time)`,
`UtcDateTime.from(time)`, and `Timestamp.from(time)`: the native layer
reads the `::Time`'s seconds and nanoseconds since the epoch
(`Time#to_i`, `Time#nsec`), builds the `SystemTime` Rust would, and calls
time's `From`, which answers UTC
(`interop/offsetdatetime_systemtime.rs:59-67`). A fraction below a
nanosecond is dropped, since a `SystemTime` cannot hold it.
`From<OffsetDateTime> for SystemTime` and its twins are `#to_time`, a
`::Time` in UTC, since a `SystemTime` has no offset. A `::Time` outside
`SystemTime`'s range, or one that lands outside time's years, raises
`RangeError` with std's or time's panic text, checked first.

A Windows `SystemTime` counts 100 ns intervals from 1601 (std's
`sys/pal/windows/time.rs`), so a `::Time` crossing it there keeps whole
100 ns intervals (123,456,789 ns becomes 123,456,700), and an instant
before 1601 is refused with std's "overflow when subtracting duration
from `SystemTime`" before time sees it. The tests expect each per
platform, the RDoc examples that compare through `#to_time` use
multiples of 100 ns, and the Rust tests gate the pre-1601 cases with
`#[cfg(windows)]`.

The impls with `SystemTime` on the right are methods of the gem's types:
`==`, `<=>`, and `-` with a `::Time` argument. Those with `SystemTime` on
the left split two ways:

- Comparison needs nothing from the gem. Ruby's `Time#<=>` asks the
  other value when it is not a `Time` (`rb_invcmp`, Ruby v4.0.9 `time.c`
  and `compar.c`), so `::Time.now == offset_date_time` and
  `::Time.now < offset_date_time` answer through the gem's `<=>`, as
  Rust's impls for `SystemTime` do.
- Arithmetic (`SystemTime + SignedDuration`,
  `SystemTime - SignedDuration`, and `SystemTime - OffsetDateTime`,
  `- UtcDateTime`, and `- Timestamp`) would change `::Time#+` and `#-`,
  so it is the refinement `Ferro::Time::SystemTimeArithmetic`
  ("Refinements"). Without `using`, `time - offset_date_time` stays
  Ruby's `TypeError`. A result that is a `SystemTime` is a `::Time` in
  UTC, as `#to_time` answers, and a result past `SystemTime`'s range
  raises `RangeError` with the panic's text.

## std's Instant

The translation table makes std's `Instant` a Numeric number of seconds
on the clock `Process.clock_gettime(Process::CLOCK_MONOTONIC)` reads, so
`Ext::InstantExt` refines Numeric with the trait's five methods
(time's `src/ext/instant.rs`). A Ruby reading and a Rust `Instant` are on different
clocks, so each method reads Ruby's clock in nanoseconds and
`Instant::now()` once, takes the receiver as the `Instant` as far from
Rust's reading as the receiver is from Ruby's, runs time's method, and
maps an `Instant` result back the same way. The two readings differ by
the time between them, and the round trip cancels that difference
exactly: the result moves from the receiver by what time's method moved
the `Instant`.

The result's offset is computed as the receiver's offset moved by the
duration, not read back from the new `Instant` with `duration_since`,
because std on Windows treats two `Instant`s within one counter tick as
equal, which loses up to a tick.

What std's `Instant` cannot hold stays unheld: the `checked_` methods
answer `nil` past its range, `add_signed` and `sub_signed` raise
`RangeError` with time's panic text, and a receiver too far from now to
be an `Instant` raises `RangeError` with std's. std sets that range per
system and per Rust release. On Windows, the Rust the repository pins
gives `Instant` an epoch a quarter of `u64`'s nanoseconds, about 146
years, before the counter's zero (`library/std/src/sys/time/windows.rs`,
`Instant::now`), so `checked_sub_signed` there answers values an older
Rust refused. The RDoc says that the methods follow std's `Instant` of
the Rust the gem was built with.

## Refinements

time implements traits on types it does not own, and the gem binds them
as refinements, brought into scope with `using` as Rust's are with
`use`, so nothing outside that scope changes. The translation table has
the two rows this follows: an extension trait, and an item that would
change a core Ruby class.

- `Ext::NumericalDuration` refines Integer (time's `i64` impl, each
  method calling `SignedDuration`'s constructor,
  `ext/numerical_duration.rs:79-125`) and Float (`f64`, which truncates
  and saturates and never panics, `:127-168`).
- `Ext::NumericalStdDuration` refines Integer (`u64`, refusing
  `std_minutes` to `std_weeks`' overflow with time's "overflow
  constructing `time::SignedDuration`") and Float (`f64`, refusing a
  negative or NaN count with its assertion's text, "assertion failed:
  self >= 0.", as `ArgumentError`). Each answers a Rational, std's
  `Duration`.
- `Ext::SystemTimeExt` refines `::Time` with `checked_add_signed`,
  `checked_sub_signed`, and `signed_duration_since`
  (`ext/systemtime.rs`).
- `Ext::InstantExt` refines Numeric ("std's Instant").

time's impls with a std or core type on the left have no trait name to
borrow, so the gem names each module for what it adds to the Ruby class,
and puts it where the crate item sits:

- `SystemTimeArithmetic`, at the gem's root beside the types it relates,
  adds `+` and `-` to `::Time` ("System time").
- `FormatDescription::SliceConversions` adds `Array.try_from(item)`, and
  `FormatDescription::SliceEquality` adds `Array#==` with an item ("Format
  items"). They are two modules because each refines a different class
  (Array's singleton and Array), and a module's declared methods must
  exist in every refinement it holds (below).
- `Error::Format::IoErrorConversion` adds `try_from` to `IOError` and
  `SystemCallError` ("Errors").

A refined method handles the gem's values and calls `super` for
everything else, so Ruby's behavior is unchanged inside the scope too.

RBS has no syntax for a refinement, so each module declares its refined
methods as its own instance methods, the way Steep reads a `refine`
block, with a self type of the refined class. `rbs:parity` reaches the
refinements, which are anonymous, through the module that holds them
(`tasks/rbs_parity.rb`): each public method of each refinement needs a
signature on the module, and since RBS cannot say which refinement holds
a method, a declared method must be defined in every refinement
the module holds, with the declared visibility and arguments.

`using` works only at a file's top level or in a module body, so the
RDoc example runner (`test_examples.rb`) runs an example that says
`using` in a file of its own, loaded in an anonymous module.
`test_ext_scope.rb`, which never says `using`, checks that Integer,
Float, `::Time`, Array, and Ruby's I/O errors stay Ruby's outside the
scope.

## Formatting and parsing

`format`, `format_into`, and `parse` take a description, as Rust's take
a `Formattable` or a `Parsable`, sealed traits Ruby cannot name. A
description is a `FormatDescriptionV3`, a format item or an Array of
items of one family ("Format items"), the class `WellKnown::Rfc2822` or
`WellKnown::Rfc3339` (Rust's unit structs, passed as themselves), or an
`Iso8601`. The class `Iso8601` itself also counts, as Rust's unit-struct
value with the default configuration. Anything else, an Array that mixes
borrowed and owned items included, raises `TypeError`, as Rust's trait
bound would refuse it.

Each of the three is `Copy` in time, so `dup` and `clone` of each class
answer the class itself, and `clone(freeze: false)` raises
`ArgumentError`, as the translation table's `Copy` row has it for a
value. Ruby's `Class#dup` would make a new anonymous class, which no
format takes, where Rust's copy of a unit struct is the same value.

`format_into` writes to a `W: io::Write` in Rust and returns time's count
of bytes written. Ruby's counterpart of `io::Write` is an object that
answers `write`, such as an IO or a StringIO, so `format_into` takes one,
or a String, which stands for a `Vec<u8>` and which it appends to. A
frozen String raises `FrozenError` first, and any other object
`TypeError`, as Rust's trait bound would refuse it. What time wrote stays
in the sink even when formatting fails partway, as Rust's writer keeps
what it received. The count is each part's own formatter's, as time's is.

The extension does not call the sink while time formats, since Ruby code
could then run beneath time's formatter, between Rust frames that hold
values on the heap, where the collector does not look ("Error arguments
and the garbage collector"). It formats into a writer that records
each `write` call time makes (`Pieces`, in `format.rs`), and Ruby
then gives the sink a `write` call for each, in order, with a binary
String of the bytes time passed to that `write_all`, as the sink would
have received them from Rust. Formatting has no effect but its output, so
the sink cannot tell the difference, except that it sees nothing until
time is done. An exception the sink's `write` raises ends the calls, as an
`io::Error` ends `write_all`, and is raised as `Error::Format::StdIo`. A
failure of time's, if there was one, is raised only after every call has
succeeded, since in Rust the sink's failure comes first too. A String sink
takes all the bytes at once, with `append_as_bytes`.

An IOError or SystemCallError is what `std::io::Error` stands for
("io::Error"), so `StdIo` holds the exception the sink raised. Any other
StandardError is a failure Rust's writer would report as an `io::Error`,
since it has no other error to return, so it becomes an IOError with the
error's message, the way `io::Error::other` wraps a message, and the
original is the `StdIo`'s `cause`. An exception that is not a
StandardError, Interrupt or a `throw` among them, passes through: no Rust
writer reports one. The sink's answer is not read, as `write_all` reads
none: it ends when the writer took the bytes, and a Ruby `write` has no
short write to report.

`FormatDescriptionV3#to_owned` and the ISO 8601 `Config#set_*` take their
receiver by value in Rust, but their Ruby values are frozen and
shareable, so they are not consumed, as the translation table's
consumed-value row says of a frozen value. `FormatDescriptionV3` is
`Clone`, so a Rust caller who wants it after `to_owned` clones it first,
and the Ruby value behaves as that clone; Rust builds a `Config` from the
constant `Config::DEFAULT`, which Rust copies at each use, as the frozen
Ruby constant serves each `set_*` call.

### ISO 8601

`Iso8601<CONFIG>` takes its configuration as a const parameter, so Rust
compiles a formatter per configuration, and the configurations number
about 130,000: seven component sets, separators or none, six-digit years
or not, three date kinds, three time precisions with up to 255 decimal
digits, and two offset precisions. A Ruby `Iso8601` is a value built at
run time, so the gem cannot instantiate time's formatter for it.

Parsing reads none of the configuration (`parsing/iso8601.rs`;
`parsing/parsable.rs:894-954`), so the gem parses with one instantiation.
Formatting writes the date, then the time, then the offset, each reading
only its own fields (`formatting/formattable.rs:948-958`,
`formatting/iso8601.rs`). So `iso8601.rs` compiles each part on its own,
12 date, 1,536 time, and 4 offset formatters, formats a value's `date()`,
`time()`, and `offset()` with them, and adds the two rules that join the
parts:

- time writes the time's `T` when `!USE_SEPARATORS || FORMAT_DATE`
  (`formatting/iso8601.rs:118-123`): always in the basic format, and in
  the extended format only after a date. A time-only formatter already
  writes the first case, so the gem adds the `T` for an extended time
  after a date.
- A UTC offset after a time is `Z` (`formatting/iso8601.rs:185-187`).

A Rust test checks the composition against time's own formatter for
every named configuration and a sample of others on every type, partial
output and the byte count included, so a later time that changes either
rule fails the build.

`Config` is not `Copy` and has no `PartialEq`
(`format_description/well_known/iso8601.rs:155-174`), so the Ruby
`Config` is frozen, each setter answers a new one, and `==` is identity.
It derives only `Debug` (`:158-161`) and is not `Clone` either, so
`dup` and `clone` raise `TypeError`, as the translation table's row for
a type with neither has it. A Rust caller outside the crate cannot copy
one, and builds each from `Config::DEFAULT`, which Rust builds anew at
each use, as Ruby code reads the constant again.
`Iso8601` derives `PartialEq`, so two `Iso8601`s with equal settings are
`==`. `Config#encode` answers time's encoding, an Integer, which only
Rust's const parameter has a use for. `TimePrecision`'s variants refuse a
`decimal_digits` their `Option<NonZero<u8>>` field cannot hold, in
magnus's words, as the modifiers' fields are refused.

### Text and bytes

`parse` and `format` follow time's types. A function that takes `&str`
takes magnus's conversion to UTF-8, which transcodes or raises
`EncodingError`; every result is UTF-8. `Parsed`'s methods and
`parse_with_defaults` take `&[u8]`, so they read a String's bytes,
whatever its encoding ("Parsed").

time's `format` passes its output through `String::from_utf8_lossy` when
a description can write bytes that are not UTF-8, which the deprecated
`Literal` items can (`formatting/formattable.rs:291-313`), so the gem's
`format` replaces such bytes with U+FFFD as time does, and `format_into`
appends the raw bytes, as Rust's writer receives them, with
`String#append_as_bytes`, which leaves the sink's encoding as it was: `<<`
would raise `Encoding::CompatibilityError` for bytes that are not ASCII
after text that is not ASCII, and make an ASCII sink binary. time
deprecated non-UTF-8 formatting in 0.3.48, and the gem offers no other.

## Format items

Versions 1 and 2 and `strftime` descriptions parse into a tree of format
items: `BorrowedFormatItem` and `OwnedFormatItem`, each holding
`Component`s, each holding a modifier from `FormatDescription::Modifier`.
Version 3, which time recommends, is opaque by design: its
`FormatDescriptionV3` has no public structure, and its internals sit in
the hidden `__private` module ("What the gem does not bind").

### Modifiers

Every modifier is a `Copy` struct with a derived `PartialEq` and `Eq`
(`modifier.rs`) and no `Hash`, so each is a frozen `Data` class whose `==`
is `Data`'s, which compares what Rust's derive compares, and whose `eql?`
and `hash` are Ruby's identity: the private `Value` module includes
`HashByIdentity` (`internal/identity.rb`), which gives back what `Data` adds,
because Ruby requires objects that are `eql?` to hash alike and Rust has
no hash for them to agree with. time makes none of them
constructible outside the crate: those with public fields are
`#[non_exhaustive]`, and the rest keep their fields `pub(crate)`. A Rust
caller builds one from `default()` (or `Ignore::count`, since `Ignore`
has no default) and the `with_*` builders, so in Ruby `new` is private
and `.default`, `Ignore.count`, and `#with_*` are the way in. `Data#with`
runs `initialize`, so each builder's type check holds for `with` as for
`new`.

A field time keeps `pub(crate)` has a private reader, so
`respond_to?(:case_sensitive)` answers as Rust's visibility does, while
`Data#to_h` and pattern matching still see it, as time's `Debug`
prints it. Each builder checks its argument as Rust's type checker
would: a `Padding` where time takes one, `true` or `false` for a `bool`,
an Integer from 1 to 65,535 for a `NonZero<u16>`, raising `TypeError` or
`RangeError` in Ruby's words otherwise. `Padding::None` is a constant
named `None`, time's variant name.

### Items and components

`Component`, `BorrowedFormatItem`, and `OwnedFormatItem` are enums with
data, so each is a module, and each variant a class that includes it, so
`is_a?(Component)` answers for every variant. Every variant is a tuple
variant (`borrowed_format_item.rs:14-41`, `owned_format_item.rs:13-40`,
`component.rs:9-124`), so its one field is positional, as the
translation table's tuple-variant row has it: `deconstruct` and `to_a`
answer it, and `in Component::Day[modifier]` reads as Rust's pattern
does. Every variant's `new` is public, as Rust's are, and checks its
field's type.

The variants are plain frozen classes, not `Data`, because `Data` names
every member, in its reader, keyword `new`, `to_h`, `deconstruct_keys`,
`with`, and `inspect`, and the tuple-variant row allows no name the
crate does not give. A private module,
`FormatDescription::TupleVariant`, gives each variant the parts of
`Data` a tuple variant keeps: `new(field)` and frozen `dup` and `clone`.
The three public modules each variant includes, `BorrowedFormatItem`,
`OwnedFormatItem`, and `Component`, define the methods that read and
compare the field (`deconstruct`, `to_a`, and `==` by class and field),
each a copy of the same short methods. They are the one way to read a
variant's field, so they need reference entries, and RDoc documents no
private module: RBS parity refuses a signature on a class for a method
only an included module defines, so the entries sit on the three
modules. `eql?` and `hash` stay Ruby's identity, since time derives `Eq` for
these types and no `Hash`. A `Compound` or `First` holds a frozen Array and a literal a frozen
String, so every item is deeply frozen and shareable, as a Rust value no
method changes. Steep reads a module's instance type as no subtype of
`Object`, so the signatures declare the three modules with `: Object`,
and the few calls that hand a variant to a helper cast it with
`(_ = value)`.

Lifetimes have no Ruby meaning, so the borrowed and owned enums differ in
Ruby only by class, and a borrowed item holds Ruby values as an owned one
does. They stay two because time keeps them two: their names, their
conversions, and `PartialEq`, which never compares one with the other.
`OwnedFormatItem.from` takes a component, a borrowed item, or an Array of
borrowed or of owned items (an empty Array is an empty compound either
way). `PartialEq<Component>` holds both ways, and a `Compound` is `==` to
an Array of the same items; `eql?` and `hash` are Ruby's identity,
since time derives no `Hash` for items or components, and `==` never goes
through `eql?`.

time's conversions into a slice or `Vec` and `PartialEq` with a slice on
the left convert into or change Ruby's Array, so they are refinements:
under `SliceConversions`, `Array.try_from(item)` answers a borrowed
`Compound`'s frozen Array, as Rust lends the slice, or an owned
`Compound`'s items in a new, unfrozen Array, as Rust moves them into a
`Vec` its caller owns, and raises `Error::DifferentVariant` for another
item; under `SliceEquality`, `array == item` is true where the item is a
`Compound` of equal items. `compound == array` needs no refinement.

The deprecated `Literal` variant holds bytes that should be UTF-8 and
need not be, so its Ruby field is a frozen binary String. Its `==`
follows time's: a `Literal` equals a `StringLiteral` whose UTF-8 bytes
are its bytes, both ways.

### Crossing to Rust

A Ruby item tree crosses to the native layer as nested Arrays of
Integers, Strings, and booleans (`Arguments.encode_item`), which
`items.rs` rebuilds field by field through time's public `default` and
`with_*`. The encoding keeps time's variant places, so `Literal` is tag
0 and `StringLiteral` tag 1. Both item enums cross as an
`OwnedFormatItem`, through time's own `From<&BorrowedFormatItem>`, the
way a borrowed version 3 description becomes owned.

The reverse, for the parsers' output, must read `pub(crate)` fields,
which time's public API does not expose. `items.rs` finds each field's
value by comparing the modifier with each `default().with_*` candidate,
using only time's public API, and a Rust test round-trips every setting
of every component. time formats a borrowed component and an owned one
through separate code (`formatting/formattable.rs:540-664`), so a Rust
test also formats every component with every setting through both enums
on all six value types and asserts the same bytes and errors. Parsing
shares one path.

A tree nested deeper than 255 levels is refused with `ArgumentError`,
"format items nested more than 255 levels deep", before anything past
that depth is built or handed to time. time's parser stops at that
depth, since it counts nesting in a `u8`
(`format_description/parse/lexer_ast.rs:330`, `:502-509`), and a deeper
tree built by hand would run the native recursion, and time's, toward a
native stack overflow. Ruby cannot raise from that soundly: it either
dies, or, as Ruby 4.1 on Linux does, turns the fault into
`SystemStackError` by a `longjmp` across the Rust frames, which skips
their unwinding. `debug` on such a tree raises the same `ArgumentError`,
since it rebuilds the tree too, and `Ferro::Time.format_description`
refuses a description nested as deep with it ("Macros").

### Versions 1 and 2, and strftime

`parse_borrowed(1 or 2, s)` and `parse_strftime_borrowed(s)` answer an
Array of `BorrowedFormatItem`, as Rust answers a `Vec`, and the Array is
the caller's and not frozen. `parse_owned(1 or 2, s)` and
`parse_strftime_owned(s)` answer one `OwnedFormatItem`. Three of time's
behaviors here surprise a reader of its tests:

- A borrowed description cannot hold nested items, so version 2's
  `[optional]` and `[first]` raise `NotSupported` from `parse_borrowed`
  and parse only through `parse_owned`.
- `parse_owned` unwraps a lone item: a version 1 or 2 description of one
  item answers that item, not a one-item `Compound`
  (`format_description/parse/lexer_ast.rs:296-301`). `strftime` always
  answers a `Compound`.
- Without `large-dates`, `[year]` and `[year range:extended]` both build
  the standard-range year component
  (`format_description/parse/format_item.rs:496-600`), while time's
  integration tests, which run with every feature, expect the extended
  one ("Large dates").

## Parsed

`Parsing::Parsed` is time's parser state, a mutable value ("Mutable
values"). Its setters answer Rust's `Option<()>` as `true` when time took
the value and `nil` when it refused, since `nil` alone could not tell
the two apart. Its `with_*` builders answer a new `Parsed` or `nil`.
Months and weekdays cross as the gem's constants, and a `NonZero`
argument of zero raises `RangeError` in magnus's words.

`parse_item`, `parse_items`, `parse_component`, `Parsed.parse_literal`,
and every `parse_with_defaults` take `&[u8]` in Rust, so they read a
String's bytes whatever its encoding, and the `parse_*` methods answer
the rest of the input as a binary String, as Rust answers the rest of its
slice. `parse_with_defaults` copies its defaults, as Rust takes `Parsed`
by value.

`Parsed`'s methods fail with time's `ParseFromDescription`, and
`TryFrom<Parsed>` with `TryFromParsed`, outside a `Parse`, so they raise
the top-level `Error::ParseFromDescription` and `Error::TryFromParsed`
classes, while `parse` and `parse_with_defaults` raise the classes nested
under `Error::Parse`.

`TryFrom<Parsed> for UtcDateTime` and for `Timestamp` refuse what would
reach time's panicking `to_utc` ("The leap second time's public API
cannot refuse").

## Timestamp

`Timestamp` follows `UtcDateTime`'s pattern: a frozen `Copy` value whose
class is the wrapped type, operators for `Add` and `Sub`, `Comparable`
for `Ord`. It has its own module, `timestamp.rs`, rather than another
run of `datetime.rs`'s macro, because it has no `truncate_to_*` and its
readers are the `as_*` names time gives them.

A `Timestamp` is whole seconds and a count of nanoseconds after them, so
half a second before the epoch is -1 seconds and 500,000,000 ns. time's
`replace_millisecond`, `replace_microsecond`, and `replace_nanosecond`
(`timestamp.rs:1220-1296`) special-case an instant before the epoch
whose fraction is not zero: they replace the fraction as its decimal
text writes it, so replacing the fraction of `-1.5` with 400 ms gives
`-1.4`, where `UtcDateTime`'s clock nanosecond would give `-1.6`. A
whole negative second has no special case:
`new(-1, 0).replace_millisecond(400)` is `-0.6`. The gem keeps time's
behavior, the RDoc says so, and the ported tests pin it.

`Display` and `Debug` write the seconds, then the fraction without
trailing zeros: `1234567890.123`, `-0.5`.

With a Unix timestamp in the `Parsed`, time's `TryFrom<Parsed>` answers
`from_nanoseconds`; without one, it takes the `UtcDateTime` conversion
and answers `InsufficientInformation` for any failure of it
(`parsing/parsed.rs:1395-1410`). That swallowing is time's, so
`Timestamp.parse("2016-12-30T23:59:60Z", Rfc3339)` raises
`InsufficientInformation` where `UtcDateTime` raises `ComponentRange` for
the same leap second.

A `Timestamp` supplies a date, a clock time, an offset of UTC, and a
Unix timestamp to time's formatters, so it formats with every
description exactly as `UtcDateTime` does, which a test compares.

Every conversion that ends in an `expect` is refused first with time's
text and the error's `Debug`, as "Panics" says: `+` and `-` with a
`SignedDuration`, `to_offset`, `From<OffsetDateTime>` ("local datetime
out of valid range for `Timestamp`: ComponentRange { name: \"seconds\",
is_conditional: false }"), `From<SystemTime>` ("SystemTime value is out
of valid range: ComponentRange {...}"), `Timestamp - SystemTime`, and
`From<Timestamp> for SystemTime`. `From<SystemTime>` steps back one
second for a negative fraction, which overflows `i64` only at the span
`i64::MIN`, where Rust panics in a debug build and wraps into the same
failure in a release build, and the gem refuses that span with the same
text in both. `Timestamp.now` takes the same conversion.

## Iterators

time's `DateIter`, `MonthIter`, `WeekdayIter`, and `Rev` each derive a
`Debug` of their own (`iter/date_iter.rs:10`, `iter/month_iter.rs:16`,
`iter/weekday_iter.rs:15`, `iter/mod.rs:12`), so each is a subclass of
`Enumerator` named for the type, as the translation table's row for such
an iterator type has it, and a mutable value that holds its Rust value
in a native object ("Mutable values"). `DateIter::new(start, end)` is
`DateIter.new(start, end_date)`, since `end` is a Ruby keyword.

`next` and `peek` raise `StopIteration`, "iteration reached an end", at
the end, as an Enumerator's do, where Rust's `next` answers `None`, and
`next_values` and `peek_values` follow them. `next_back`, `nth(n)`, and
`nth_back(n)` are trait methods of time's that Enumerable does not stand
for, so the subclass keeps them, and they answer `nil` where Rust
answers `None`, by the table's `Option` row; the iterator row says so
for such methods. `next`, `next_back`, `nth`, and `nth_back` are the
only methods that advance the iterator, as they are the only ones time
gives `&mut self` to change it. Once a `DateIter` is done, it stays done
from both ends, as `FusedIterator`'s contract has it.

`peek` steps a clone of the Rust value, since time's iterators are
`Clone`, and keeps nothing. ferro-url's `Parse` keeps the item it peeked
([ferro-url's design](../../../url/docs/contributors/design.md), "Iterators"), but here `next_back`, `len`, `==`, and
`debug` read the Rust value, which a kept item would have moved past, so
each would disagree with what `next` answers next.

One state surprises: time's `DateIter::nth` exhausts the iterator by
clearing its back only (`iter/date_iter.rs:48-51`, `:130-131`), so after
`nth(4)` on five days its `Debug` is `DateIter { front: 2019-01-01, back:
None }`, not the fifth date, and `==` sees the difference, as Rust's
derive does.

Enumerator's `each`, and Enumerable's methods over it, stand for Rust's
provided ones (`map`, `filter`, `take`, `find`, `fold`). Rust's `for`
loop and adapters take the iterator by value, which Ruby cannot do, so
`each` runs the Enumerator's generator, which walks a copy of the native
object from the iterator's current place and leaves the receiver where
it was, as a Rust caller who writes `iter.clone()` first, and answers the
receiver. Rust's provided `&mut self` methods (`find`, `position`,
`by_ref`) advance a Rust iterator and Enumerable's never do; `next` and
`nth` advance. An infinite iterator's walk runs until the block breaks,
and loops with `while true`, not `Kernel#loop`, which would swallow a
`StopIteration` the block raises and return as if the cycle had ended.
`dup`, and Ruby 4.1's copy for another Ractor, give the copy a separate
generator, through `Enumerator#initialize`, since Enumerator's
`initialize_copy` shares the original's, whose walks would read the
original.

`rewind` takes the iterator back to where it stood when it was made, or
when `dup`, `clone`, or a copy for another Ractor made it. Enumerator's
`rewind` returns to the beginning, which a Rust iterator cannot do, so
the native object keeps the place it started at, as ferro-url's `Parse`
keeps the iterator it was made with. A copy starts at its original's
place, since that is the start a Rust caller's clone has.

`ExactSizeIterator::len` is `len`, and the Enumerator's size is `len`,
or `Float::INFINITY` for a cycle, the size Ruby gives its infinite
enumerators. The gem hands it to `Enumerator#initialize` rather than
defining `size`, so the sized Enumerators that Enumerator makes from its
size, such as `with_index`'s, answer it too. `size_hint` answers
`[lower, upper]` with `nil` for an unknown upper bound. `inspect` is
Enumerator's, as the table's `Debug` row keeps Ruby's `inspect`.

`DateIter` has no `rev` of its own: Rust's is core's adapter over time's
`DoubleEndedIterator`, so Ruby's is `DateIter#reverse_each`, which walks
a copy through `next_back` one date at a time, as core's `Rev` does, not
by gathering every date first as Enumerable's would.

### Methods that take the iterator by value

time overrides `size_hint`, `count`, `last`, `nth`, `max`, `min`,
`is_sorted`, `all`, and `any`, and each is bound under its own name,
calling time's implementation. `count`, `last`, `max`, `min`,
`is_sorted`, and `rev` take the iterator by value in Rust, so in Ruby
each consumes it, as the translation table's consumed-value row has it:
any later use, `peek`, `rewind`, `size`, `initialize_copy`, `==`, and
`_dump_data` included, raises `IOError`, worded as ferro-arboard's consumed builders word it:
"Ferro::Time::Iter::MonthIter consumed by MonthIter#rev". Each calls
time's own method on the value it took, not on a copy. Nothing ties these
to the end of a scope, so none has a block form. A frozen iterator is
consumed like any other, since Rust moves a binding that is not `mut`
and Ruby closes a frozen IO.

`count`, `max`, and `min` share their names with Enumerable's, which
take an argument or a block that Rust's do not. Called with neither,
each is time's and consumes the iterator (so `MonthIter#max` answers
December at once, where Enumerable's would run forever), and `max(nil)`
and `min(nil)` count as neither, as Enumerable treats a `nil` count.
Called with either, each is Enumerable's, over a copy, and consumes
nothing.

`count` and `last` on a cycle panic in time ("`MonthIter` is infinite and
cannot be counted", `iter/month_iter.rs:73-79`, and the same for each
cycle), so the gem refuses them with `RangeError` and the panic's text,
as Ruby's `(1..).last` raises `RangeError`. Each takes the iterator
before it refuses, since Rust moves it into the call before the panic. A
Rust test drives all eight real panics and compares their messages with
the gem's. No other input reaches a panic: `DateIter`'s `unsafe` steps
rest on its own invariants, which every pair of valid dates keeps.

### all and any

time's `all` and `any` on the cycles test every month or weekday once,
in calendar order from January or Monday, whatever the iterator's place,
and leave it unchanged (`iter/month_iter.rs:81-95`). In Ruby they take
the closure as a callable or a block, as the translation table's closure
row has it, and run time's own methods. The native closure yields each
item to a block through magnus's `yield_value`, which runs it under
`rb_protect`, so a closure that raises or breaks stops time's loop at
once, and the exception or `break` resumes in Ruby after the native call
returns. The native closure yields a month's or weekday's number, and the
Ruby side turns it into the constant and calls the caller's closure with
it, so nothing of Ruby's is held in Rust between yields. Enumerable's `all?` and `any?` remain Ruby's and walk the
infinite sequence until their answer. `DateIter` overrides neither, so it
has Enumerable's only.

### Rev

time's `Rev<I>` has a private field and no constructor, so `Iter::Rev`'s
`new` is private and only `rev` makes one. Rust has two types,
`Rev<MonthIter>` and `Rev<WeekdayIter>`; in Ruby both are `Rev`, each an
instance of a private subclass, `Rev::Months` or `Rev::Weekdays`, which
`MonthIter#rev` or `WeekdayIter#rev` makes around the one native `Rev`
that holds either. They differ where Rust's do: `Weekday` has no order,
so Rust's `max`, `min`, and `is_sorted` do not compile on a weekday
iterator, and time defines none.
`WeekdayIter` and `Rev::Weekdays` have no `max`, `min`, or `is_sorted` of
their own: Enumerable's `max` and `min` raise Ruby's "comparison of
Ferro::Time::Weekday with Ferro::Time::Weekday failed", `is_sorted` is
undefined, and `respond_to?` answers as Rust's types do. `Rev`'s
`initialize_copy` refuses an original of the other kind with Ruby's
"initialize_copy should take same class object".

time's `Rev` is its own type and implements `Iterator` only, not
`DoubleEndedIterator`, so a reversed cycle has no `next_back`.

## Units

time-core's eight unit structs (`Nanosecond` to `Week`) are types with
one value each, and time-core orders them (`Nanosecond < Second`). A Ruby
class's `<` and `<=>` already mean "is a subclass of", so each unit is a
frozen, shareable instance, as `Month::January` is: `Unit::Second` is the
value, and `Unit::Second.per(Unit::Minute)` calls Rust's
`Second::per(Minute)`. The eight share one private class,
`Unit::Value::One`, and `Unit::Unit` is the enum, with eight frozen
variants of its own. Rust keeps the struct `Second` and the variant
`Unit::Second` apart, and so does the gem: different objects, `==` to
each other as Rust's `PartialEq` says, but not `eql?`, as Rust's `Eq`
and `Hash` are per type. The units and `Unit::Unit` undefine `allocate`,
so the constants, and the units of another `N` that `[]` makes ("The
const N"), are the only instances.
time-core derives `Copy` for the units and `Unit`, so `dup` and `clone`
answer the value itself, as for the other `Copy` values ("Copy
values").

`per` answers the number of the receiver in `larger`. Rust's return type
is "the smallest unsigned integer type that can represent the value"
(time-core 0.1.9 `src/unit.rs:41-42`), and Ruby has one Integer.
`per_t::<Output>` lets the caller choose the type, and its Ruby form
takes the type first, as `parse_borrowed` takes the version:
`per_t(Integer, larger)` goes through time-core's `u128` impl and
`per_t(Float, larger)` through the `f64` one. time-core's integer impls
all hold the same number, and Ruby has no `f32`, so these two stand for
all of them.

A `larger` smaller than the receiver does not compile in Rust: time-core's
`#[diagnostic::on_unimplemented]` reads "`{Self}` is not an integer
multiple of `{T}`" (time-core 0.1.9 `src/unit.rs:167`). So
`Unit::Second.per(Unit::Nanosecond)` raises `TypeError` with "`Nanosecond`
is not an integer multiple of `Second`", the template filled with bare
names. rustc fills it with paths that depend on how the caller imported
the types (`time::convert::Nanosecond<_>`), which no Ruby caller has.
For a wrong output type, rustc names the larger unit, not the output, so
`Unit::Second.per_t(String, Unit::Minute)` says "`Minute` is not an
integer multiple of `Second`". A `Unit::Unit` variant as `larger` raises
`TypeError` too, as a type without `MultipleOf` would.

time-core orders every unit after the smaller ones, derives `Ord` on
`Unit` in declaration order, and compares a `Unit` with a struct as
`Unit` compares with the matching variant (time-core 0.1.9
`src/unit.rs:90-161`, `:256-311`). In Ruby each unit and each variant is
`Comparable`, and `<=>` calls the real impls for every pair. `==` is
`Comparable`'s, which agrees with Rust's `PartialEq` because time-core's
`eq` and `partial_cmp` agree, as a Rust test checks for all 256 pairs.

### The const N

time-core's unit structs and `Unit` take a const `N: u128 = 1`, "a unit
of time representing exactly `N`" of it (time-core 0.1.9
`src/unit.rs:22-28`, `:289-309`). No method reads `N`, but Rust compares
only types of one `N`: the derives compare a type with itself, and the
hand-written impls compare `Second<N>` with `Minute<N>` and with
`Unit<N>` for one `N` (`:95-161`), so a `Second::<60>` compares with a
`Minute::<60>`, never with a `Second`. `per` and `per_t` exist only on
the `<1>` types (`impl $t<1>`, `:38`), and every `MultipleOf` is
implemented for the `<1>` types only. `Debug` prints the name alone.

Rust compiles a type for each `N`, and the gem's Ruby has one class for
the units and one for the variants, so `N` is what each value holds, as
`Iso8601` holds its `Config` ("ISO 8601"; `translation.md`, the
const-parameter row). The constants hold 1. `Unit::Second[60]` is
`Second::<60>`, and `Unit::Unit::Second[60]` is `Unit::<60>::Second`; a
unit is a value and not a class, so there is no `new` to take `N`, and
`[]` reads as Rust's turbofish. `[1]` answers the constant, and `[]` on a
unit of another `N` answers the same unit with the `N` given. `N` crosses
the native layer as a `u128` (`Native.unit_n`), so magnus refuses what
Rust's type cannot hold.

`<=>` answers `nil` for two values of different `N`, as for a value that
is no unit, so `==` is false and `<` raises `ArgumentError`. For one `N`,
it calls the `N = 1` impls, which run the code every `N` runs, as a Rust
test checks at `N` of 0, 7, 60, and `u128::MAX`. `eql?` and `hash` follow
the struct or variant, its place, and its `N`, since `Eq` and `Hash` are
per type. The constants and the units of `N = 1` are instances of a
private `Unit::Value::One`, which alone has `per` and `per_t`; a unit of
any other `N` is a `Unit::Value`, so `respond_to?(:per)` answers as
Rust's impl does. `per` refuses a `larger` of another `N` with
time-core's diagnostic, filled with the type as `Minute<60>`, since no
`MultipleOf` exists for it. `debug` leaves `N` out, as the derive does,
and `inspect`, Ruby's, shows it.

The deprecated `convert` module is `Ferro::Time::Convert`, holding
`Unit`'s constants, and naming it warns ("Deprecated items").

## Macros

time's macros (`src/macros.rs`) are time-macros 0.2.32's procedural
macros, which read Rust tokens and check them as the program compiles.
They are module functions of `Ferro::Time` named for each macro, as the
translation table's macro row has it: `Ferro::Time.date("2020-W01-3")`
is `date!(2020-W01-3)`, and `time`, `offset`, `datetime`, `utc_datetime`,
and `timestamp` take what their macros take, as one String, since the
input is tokens and not a literal. Each answers the value the expansion
builds, through the constructors the gem binds, but for version 3 of
`format_description!` (below).

The answers and refusals are time-macros' own. A procedural-macro crate
runs only inside rustc, so the extension cannot link it, and its
`proc_macro` types panic anywhere else. The gem carries time-macros'
source in `vendor/time_macros_time`, built as a library, as
`repository.md`'s "A crate patched in `vendor/`" has a copy carried. The
copy is time-macros' files with one change throughout, `proc_macro::`
naming the stand-in module `crate::proc_macro` instead of the compiler's
crate, and, in `lib.rs`, the three `#[proc_macro]` attributes removed and
two modules declared: `proc_macro.rs`, the part of the compiler's API
time-macros calls, over proc-macro2's fallback lexer and token types, and
`ferro.rs`, the functions the extension calls. A Rust test,
`macros::tests::the_vendored_copy_is_time_macros_with_the_recorded_patch`,
reads the registry copy `Cargo.lock` pins and fails when a vendored file
differs from it by anything else. proc-macro2 is the dependency this
adds: its fallback lexer tokenizes a String as rustc tokenizes a macro's
input, which writing a lexer for the gem would repeat, and its token
types print as rustc's, which time-macros' messages show ("unexpected
token: :"). Built without its `proc-macro` feature, it never touches the
compiler's crate.

`ferro.rs` lexes the String, runs time-macros' entry point for the macro,
the function rustc would call, and reads the expansion: a
`compile_error!` is the refusal, and otherwise the integers the expansion
hands time's `__*_unchecked` constructors, in order. proc-macro2 holds a
negative integer as a `-` before the literal, as rustc lexes it, and the
reader takes them together. The Ruby side builds the value with the
checked constructors, which answer the same for input time-macros
accepted. A refusal raises `ArgumentError` with time-macros' text, as
usage-lib's macros refuse at run time what rustc refuses as it compiles
(`gems/usage_lib/docs/contributors/design.md`, "The macros"), and a String rustc cannot lex raises
`ArgumentError` with proc-macro2's "cannot parse string into token
stream". The extension's Rust tests pin every message time's compile-fail
tests expect (`tests/integration/compile-fail/invalid_*.rs`), branching on
`large-dates` where time's tests assume it.

`timestamp!` has two faults before 1970, checked against rustc on Linux
with time 0.3.55, and the gem keeps both, since the crate is its answer
key. time-macros' `UtcDateTime::to_timestamp` (`src/utc_datetime.rs`)
takes the fraction away from a billion nanoseconds in any year before
1970 without moving the second back, so `1969-12-31 23:59:59.25`
becomes `-0.25` where the instant is `-0.75`, and the gem answers
`-0.25`. A whole second there becomes a billion nanoseconds, which rustc
refuses as it evaluates the expansion, "`assume` called with `false`",
and the gem raises that text as `ArgumentError`. The RDoc of
`Ferro::Time.timestamp` says both, and
`test_timestamp_before_1970_answers_as_time_macros_does` pins them, so a
time-macros release that fixes `to_timestamp` fails that test when the
gem moves to it.

`format_description!` (`macros.rs:52-77`) is
`Ferro::Time.format_description(text, version: 1)`: its string literal
is the String, and its `version = N` the keyword, as the macro row has
it. The version is an Integer, lexed with the rest as rustc lexes it, so
`-1` is two tokens and gets time-macros' "expected 1, 2, or 3". A binary
String is a byte string literal, by the bytes row, so versions 1 and 2
hold bytes that are not UTF-8 as a `Literal`, and time-macros refuses
one for version 3, "byte strings are not permitted". `ferro.rs` hands
time-macros the tokens `version = N, "..."` and reads the expansion's
tree back: each item's variant, and each component's name and the
`with_*` calls on its modifier's `default()`. The extension rebuilds
each component through time's public builders, as it rebuilds a Ruby
item ("Crossing to Rust").

time-macros 0.2.32 overflows a `u8` reading the escapes `\xA0` to
`\xFF` (`src/helpers/string.rs:154-161`), the only way to write those
bytes in a Rust byte string: with overflow checks it panics, and
without them it builds other bytes. The gem refuses such a byte before
time-macros runs, in every build, with the panic's text, "attempt to
multiply with overflow", rather than answer wrong bytes.
`a_byte_escape_from_a0_panics_time_macros_as_the_refusal_says` drives
the real panic.

time-macros 0.2.32 also panics on some version 1 descriptions time's
parser accepts, such as `[optional [[[day]]]`, where a `[[` escape inside
a nested description is followed by more of it: "internal error:
entered unreachable code: internal error: closing bracket should have
been consumed by `parse_component`" (`src/format_description/ast.rs:122`).
Rust reports a procedural macro's panic as a compile error, "proc macro
panicked", as it reports the macro's other refusals, so within the
expansion every panic is the macro refusing its input. `ferro.rs` runs
the expansion under `catch_unwind` and answers a panic as a refusal,
which the gem raises as `ArgumentError` with the panic's text, and the
extension runs it under `quietly`, so the hook prints nothing. Catching
is sound there, since the expansion is pure computation on data it
owns. This holds for time-macros' expansion alone: time's own calls keep
the error rule, so a panic no check foresaw there still raises
`Ferro::Time::Error`. `a_time_macros_panic_is_a_refusal_with_its_text`
drives the real panic.

time-macros has no nesting limit: its lexer counts depth in a `u32`, and
its parser, its optimizer, and its expansion recurse at every level, as
the gem's reader of the expansion does. A description a few thousand
levels deep overflows the native stack (checked on Linux with Ruby 4.1:
5,000 levels on a Ruby thread, 20,000 on the main one), which Ruby
cannot survive soundly ("Crossing to Rust"), and rustc, running the
macro, would crash too. So `ferro.rs` counts the nesting first, as
time-macros' lexer counts it (`src/format_description/lexer.rs:132-292`:
`[` and `]`, version 1's `[[`, and the escapes of versions 2 and 3), and
refuses a description deeper than 255 with the `ArgumentError` the gem
refuses a deeper item tree with, "format items nested more than 255
levels deep". 255 is the limit of time's run-time parser for the same
descriptions, and the Rust test `the_nesting_limit_is_times_own`
checks that the count refuses exactly where `parse_owned` does, around
inners of both parities, escapes, and `[[`. The count copies the
lexer's rules by hand, so a time-macros release that changes
`lexer.rs`, which the vendored-copy test reports, means checking the
count against it again. An input both malformed and too deep gets the
depth refusal, where time-macros would report its first error.

What the expansion builds differs from what time's run-time parser
answers for the same text, in two ways the gem keeps. time-macros parses
with its own code, which lets a version 2 description nest
`[optional [...]]` and `[first [...]]` in the borrowed slice that
`parse_borrowed(2, ...)` refuses, and lets version 3 hold an unescaped
`]` outside a component, which `parse_owned(3, ...)` refuses. It also
optimizes the tree (`src/format_description/public/optimizing.rs`): it
merges neighboring literals and unwraps one-item compounds and
`first`s. So versions 1 and 2 answer the expansion's slice, a frozen
Array of `BorrowedFormatItem` (a `&'static` slice is lent, as
`SliceConversions` lends a borrowed `Compound`'s), and version 3
answers the `FormatDescriptionV3` the expansion builds.

The version 3 expansion calls time's hidden `__private` module: it builds
a `FormatDescriptionV3Inner` and calls `into_opaque`. The extension calls
the same two, with the owned variants where the expansion borrows
`'static` slices, which time formats, parses, and debugs alike. This is
the one place the gem calls a hidden item, and nothing from it reaches
Ruby. `parse_owned::<3>` is no substitute: it answers the unoptimized
tree, whose `debug` differs (`'a\[b'` is one literal from the macro and
three from the parser), and it is other code, which may refuse what the
macro accepts. time is pinned at `=0.3.55`, and `__private` has no
semver promise, so a Rust test,
`the_private_api_builds_what_times_parser_builds`, builds a description
through it and compares it with `parse_owned::<3>`, and a bump that
changes the module fails to compile there or fails that test. Another,
`every_component_is_what_times_parser_answers`, runs every component
with every modifier value through the macro and compares it with time's
parser, which needs no optimizing for one component, so a modifier the
reader misses fails it.

## Errors

### One class, two Rust items

time's `Error` is an enum whose variants each hold exactly one error type
of the same name, so each Ruby class is both: `Error::ComponentRange` is
`time::error::ComponentRange` and the `Error::ComponentRange` variant,
and `rescue Ferro::Time::Error` catches everything time raises, as `?`
would convert it. An error type that is itself an enum has a subclass per
variant, nested as Rust nests them: a failed parse raises
`Error::Parse::ParseFromDescription::InvalidComponent` or
`Error::Parse::TryFromParsed::ComponentRange`, each a subclass of the
variant above it, so `rescue Error::Parse` catches both. Every message is
time's `Display` text, which a Rust test pins against the template each
Ruby class builds. A variant time adds later raises its enum's class
with time's text, since every one of time's error enums is
`#[non_exhaustive]`.

### Conversions and source

Because the classes nest, one failure reaches Ruby under several
classes, and `rescue Error::ComponentRange` misses
`Error::Format::ComponentRange` and
`Error::Parse::TryFromParsed::ComponentRange`. Rust relates them with
`From`, `TryFrom`, and `source()`, so the gem binds every one of them:
`Error.from`, `try_from` on each type `Error` holds and on `Parse`,
`Error::TryFromParsed.from`, `Error::Parse.from`, and
`Error::Format.from`, each raising `Error::DifferentVariant` for another
variant and `TypeError` for what Rust's types would refuse.

A Ruby error is both its Rust type and the `Error` variant that holds it,
so each conversion and `source` take the type's side. `#source` answers
what an error holds as its own top-level class: the two nested
`ComponentRange`s answer an `Error::ComponentRange`, each leaf under
`Error::Parse` answers its twin under `Error::TryFromParsed` or
`Error::ParseFromDescription`, and a direct variant of `Error` answers
`nil`, the type's own source, where Rust's
`Error::ComponentRange(e).source()` answers `e`. For the same reason the
conversions between `Error` and its direct variants' types change
nothing: `Error.from(e)` answers `e`, and `X.try_from(e)` answers `e` or
raises `DifferentVariant`, as `is_a?` would tell. They are bound all the
same, as a method the crate has stays, and time's
`tests/integration/error.rs` calls them. `Parse` is the exception, since
`Error` holds no `Parse`: `From<Parse> for Error` unwraps it into the
`TryFromParsed` or `ParseFromDescription` variant (`error/parse.rs:91-101`),
so `Error.from` answers a leaf under `Error::Parse` as its top-level
twin, and `Parse.try_from` takes such a twin back.

Rust's conversions are on the enum types, never on a variant, and a
class method a Ruby variant class inherits from its enum's class raises
`NoMethodError` there, worded as Ruby words a missing class method, so
`Error::ComponentRange.from` and `Error::Format::StdIo.try_from` raise
it as an undefined one would.

The tuple variants are positional, as the translation table's row has
it. `Format::InvalidComponent(&'static str)` and
`ParseFromDescription::InvalidComponent` answer the name from
`deconstruct` and `to_a`, and have no reader. `Format::ComponentRange`
and `TryFromParsed::ComponentRange` hold the `Error::ComponentRange` that
`source` answers, so they have no `name` or `is_conditional` of their
own. `Parse::TryFromParsed` and `Parse::ParseFromDescription` hold the
twin, so `in Parse::TryFromParsed[TryFromParsed::ComponentRange[range]]`
nests as Rust's pattern does. `Error::ComponentRange`'s `name` and
`is_conditional` stay, since they are methods of time's type
(`error/component_range.rs`), not fields of a variant.

The `InvalidFormatDescription` variants have named fields
(`error/invalid_format_description.rs:11-84`), so each answers
`deconstruct_keys` with them in the crate's order, beside a reader for
each, as the translation table's row for named fields has it, and has no
`deconstruct` or `to_a`, since a Rust pattern with names has no position:
`in InvalidModifier(value:, index:)` reads as
`InvalidModifier { value, index, .. }`. `new` still takes the fields by
position.

No other enum of time, time-core, or time-macros has a variant with named
fields that a Ruby caller can hold. The two `UnexpectedTrailingCharacters`
variants have a field and no value ("Variants no value can have"), the
macros' enums are `pub(crate)`, and the `Optional` variants of
`FormatDescriptionV3Inner` are in the hidden `__private` module, which the
gem does not bind. `Iso8601::TimePrecision`'s variants have one named
field, `decimal_digits`, and are `Data`, which gives the reader and
`deconstruct_keys`, and also a positional `deconstruct` that Rust's
pattern lacks.

An error class's `new` checks its fields as a Rust constructor's types
would: a name stands for a `&'static str` and must be a String, a flag for
a `bool` and must be `true` or `false`, and an index for a `usize` and must
be an Integer from 0 to `2**64 - 1`. Another class raises `TypeError`, as
the translation table's error rule has it, and an Integer outside the
range raises `RangeError`. The check is of the class only: a String's
encoding is not, though a Rust `str` is UTF-8, since a name goes to
`debug` and the message as the caller gave it.

### debug

Every error class answers `debug`, the `Debug` text of the time value it
stands for, formatted by Rust, as the translation table's `Debug` row
requires. The value is the type the class stands for, as `source` answers
it, so `Error::ComponentRange#debug` is `ComponentRange { name: "day",
is_conditional: true }`, not `ComponentRange(ComponentRange { ... })`.

time builds most of its error values only inside the crate:
`ComponentRange`'s fields are `pub(crate)`
(`error/component_range.rs:10-17`), and most variants are
`#[non_exhaustive]`. So `error_debug.rs` formats a copy of each type's
shape, derived as time derives it, from the class's path and the fields
its `new` took, and the four public unit structs as themselves. A Rust
test turns 26 values time itself returned, every variant of every error
type the gem raises, into their Ruby class and arguments and asserts
that each shape's text equals the real value's, so a later time that
changes a shape fails the build. `debug` is `nil` where no time value
stands behind an error: the base class (a panic), the enums' own classes
(a variant this gem predates), and `Format::StdIo` ("io::Error").

### std's Error

time implements `core::error::Error` for eleven types
(`src/error/*.rs`), and `source` is the only method any of them writes
(`format.rs:82`, `parse.rs:41`, `try_from_parsed.rs:50`, `mod.rs:109`),
which the gem binds by hand as the translation table's row for std's
`Error` on a type the crate defines has it ("Conversions and source").
`description` is std's text, `description() is deprecated; use Display`,
for every type. The gem binds it on the base `Error`, deprecated, warning
as the gem's other deprecated methods do ("Deprecated items"): `warn` with
`uplevel: 1` and `category: :deprecated`, with std's note after the name.
`cause` is Ruby's `Exception#cause`, which the gem leaves alone.

The native layer asks time (`error_description.rs`), for the type a class
stands for: the first part of its path after `Error`, so every variant
class of `Parse` answers as `Parse`, and the two deprecated
`UnexpectedTrailingCharacters` classes, which no time value stands behind,
answer as the enum `Error`. It cannot ask a copy of the shape, as `debug`
does: a shape's `description` would be the one std wrote for the copy, not
time's. So it asks a value time itself made, by a call that fails: the four
unit structs as themselves, and the others from a failed `Date::from_calendar_date`,
`Time::format`, `parse_owned`, or `Date::parse`. A Rust test asserts every
type's text. The Ruby `source` stays computed in Ruby from each class's
fields, since time's `source` answers values of the crate's other types,
which the classes already hold.

### Equality

time derives `PartialEq` and `Eq` on every error type but `Error` and
`Format`, and `Hash` on `ComponentRange` (`error/*.rs`). `Error#==`
compares as the derive does where the receiver's class stands for such a
type: equal when the other is an error of the same time type with the
same `debug` text, which Rust formats from the fields the derive
compares, wherever each was raised. `Error`, `Error::Format` and its
variants, and an error whose `debug` is `nil` keep `Exception#==`, which
compares the class, the message, and the backtrace. Only
`Error::ComponentRange` has `eql?` and `hash` by value; the others hash
by identity, as the iterators do for a type with `PartialEq` and no
`Hash`.

The error classes' `Exception#==` stays where time derives no
`PartialEq` (`Error`, `Format`), as above.

Against time 0.3.55's derives, the gem's `Data.define` classes and its
`==`, `eql?`, and `hash` methods in `lib/` stand so: the modifiers
(`modifier.rs`) and `Iso8601::TimePrecision`'s three variants
(`well_known/iso8601.rs:123`) are `Data` classes that derive `PartialEq`
and `Eq`, and so include `HashByIdentity`. `Date`, `UtcDateTime`,
`Month`, `Weekday`, and `ComponentRange` derive `Hash` and follow it;
`Time`, `PlainDateTime`, `OffsetDateTime`, `UtcOffset`, `Timestamp`, and
`SignedDuration` write `PartialEq` and `Hash` by hand, and the gem calls
them. The iterator types `DateIter`, `MonthIter`, `WeekdayIter`, and
`Rev` derive `PartialEq` and `Eq` and no `Hash` (`iter/*.rs`), so they
define `==` and leave `eql?` and `hash` to Ruby. `Iso8601` derives
`PartialEq` and `Eq` and no `Hash`, as `FormattedComponents`,
`DateKind`, and `OffsetPrecision` do, whose variants are constants.
`Iso8601::Config`, `Parsed`, and `FormatDescriptionV3` derive no
`PartialEq` and define none. The gem's `Component` binds
`format_description::Component` (`component.rs:8`, which derives
`PartialEq` and `Eq`); the `Component` of
`format_description_v3.rs:466`, which derives neither, is reachable only
through the hidden `__private` module and is unbound.

### Messages

Each error class takes a message, defaulting to time's `Display` text.
Ruby's `raise Error::ConversionRange, "text"` calls `new` with one, and
`Exception.new(message)` is the protocol every exception class follows,
though time's `Display` never varies. The message is no part of time's
value: `debug` and `==` ignore it.

### io::Error

Ruby raises an I/O failure as `IOError` (a closed or unwritable stream)
or a `SystemCallError` (the system's errno), so those two stand for
`std::io::Error`, and a `format_into` raises `Error::Format::StdIo`
when its sink's `write` raises ("Formatting and parsing"). `Error::Format::StdIo` holds one, positionally, with
its message, as time's `Display` writes the `io::Error`'s, and
`deconstruct`, `to_a`, and `source` answer it. `StdIo.new` and
`Error::Format.from` take one, and a String given to `new`, as `raise`
passes one, becomes the message of an `IOError` it holds, as
`io::Error::other` makes an error from a message.

`StdIo#debug` is `nil`. Rust's `Debug` text of an `io::Error` includes
its kind and the system's error code, and a Ruby `SystemCallError`'s
`errno` is a C errno, which on Windows is not the Windows code
`io::Error::from_raw_os_error` takes, so no Ruby error gives the text on
every system.

`TryFrom<Format> for io::Error` (`error/format.rs:70-80`) converts into a
Ruby class, so it is the refinement `Error::Format::IoErrorConversion`:
`IOError.try_from(format)` and `SystemCallError.try_from(format)` answer
the error a `StdIo` holds, another variant raises
`Error::DifferentVariant`, and a `StdIo` holding the other class raises
`TypeError`, since one Rust type stands for two Ruby classes.

### Variants no value can have

time keeps the deprecated `Error::UnexpectedTrailingCharacters` and
`Parse::UnexpectedTrailingCharacters` for code that matches on them, and
their one field is `Infallible` (`error/mod.rs:63-71`,
`error/parse.rs:18-26`), so no value of either exists. Ruby's counterpart
of a type without values is a class without instances, as Ruby's
`Integer` has no `new`. Each is a subclass of its enum's class, so
`rescue` and `case ... in` name it as Rust matches it, and its singleton
class undefines `new`, `exception`, and `allocate`, so `raise` with it
raises Ruby's `TypeError`, "exception class/object expected".

### Error arguments and the garbage collector

The native layer raises an error by calling the Ruby class's `new` with
its fields. `new` allocates the exception before it reads its arguments,
and Ruby's collector scans the machine stack conservatively but not
Rust's heap (magnus 0.9.4 `src/into_value.rs:154-158`). Arguments held in
a `Vec<Value>` let a collection free a name String before `initialize`
read it, which crashed the process after enough raised errors. So
`failure.rs` keeps the arguments in a fixed array on the stack: no error
takes more than three, and an assertion keeps a fourth from slipping in.
Registering each argument with the collector (`BoxValue`) is not the fix:
it edits a VM-wide list without a lock on Ruby 4.0.9 (`gc.c:3444-3488`)
and crashed eight Ractors raising errors at once.
Each crash has a test that fails if it returns:
`test_an_error_keeps_its_arguments_through_a_collection` raises errors
under `GC.stress` in a child Ruby, and
`test_many_ractors_raise_errors_at_once` raises them from many Ractors at
once.

## Debug and Display

`to_s` is time's `Display`: `2020-01-02`, `0:00:00.0`, `+00:00:00`,
`1d2h3m4s`. `debug` is time's `Debug`, formatted by Rust from a value of
the crate's own, and `inspect` stays Ruby's, as the translation table
has it. The frozen constants that hold no Rust value (`Month`,
`Weekday`, the modifier enums, the units and `Unit`, the ISO 8601 enums
and each `TimePrecision`, and `Rfc2822` and `Rfc3339`, whose classes
answer `debug` as the unit structs they stand for) rebuild the Rust value
from what names them, in `debug.rs` and `items.rs`, so the text cannot
drift from time's. The RDoc example runner compares an expectation that
is not Ruby with a value's `debug` where it has one.

Every type's `Display` but `SignedDuration`'s ends in `f.pad`
(`date.rs:1650`, `time.rs:1075`, `utc_offset.rs:607`, and the rest),
which applies Rust's width, fill, alignment, and precision to the whole
string, so Ruby's own `ljust`, `rjust`, `center`, and
`format("%-10.3s", x)` give Rust's output from `to_s`, and the gem binds
no formatter options for them. `SignedDuration`'s precision switches it
to a concise, rounded form (`signed_duration.rs:1331-1381`), which no
padding of `to_s` reproduces, so `to_s(precision)` is
`format!("{:.*}", precision, value)`, and `to_s` with no argument is
`{}`. Rust's formatter keeps a run-time precision in a `u16` and panics
past it ("Formatting argument out of range", core's `fmt/rt.rs`), so the
gem refuses a larger one with `RangeError` and that text, and magnus
refuses a negative one. A `SignedDuration`'s width and fill stay
unbound: time hands the formatter to each number it writes
(`signed_duration.rs:1365`, `:1392`), so `{:5}` pads every component,
which no padding of the whole string reproduces, and binding it would
take a format-spec argument neither time nor Ruby has. `SmartDisplay`
(powerfmt), which time implements for its padding metadata, has no Ruby
meaning, and `to_s` stands for it.

## Deprecated items

The gem binds time's deprecated items, as the translation table's
`#[deprecated]` row requires: `convert`, `format_description::parse`,
`util::days_in_year_month`, both items' `Literal` variants, the six old
components, their modifiers and modifier enums, and the two
`UnexpectedTrailingCharacters` variants. time's parsers never produce
one: versions 1 and 2 lower `[hour]`, `[month]`, `[year]`, and the rest
to the current components
(`format_description/parse/format_item.rs:326-604`), and every parser
makes `StringLiteral`, never `Literal`.

Each is marked one way throughout the gem:

- A deprecated constant (a module, a class, a variant's class, a
  modifier type) is marked with `Module#deprecate_constant`, so naming it
  warns, "constant Ferro::Time::Convert is deprecated", when
  `Warning[:deprecated]` is on (`ruby -W:deprecated`), and says nothing
  otherwise.
- A deprecated method calls `Kernel#warn` with `category: :deprecated`
  and `uplevel: 1`, so Ruby prints the warning under the same switch and
  points at the caller's line, with the crate's note copied verbatim:
  "Ferro::Time::Util.days_in_year_month is deprecated: use
  `days_in_month` or `Month::length` instead".
- Each item's RDoc opens with "Deprecated since time" and the version
  and note time gives.
- The signatures carry no `%a{deprecated}`, since Steep would then flag
  the gem's own references to the item, which binding it needs.

The gem's code names a deprecated constant only while its file loads,
before `deprecate_constant` runs (a modifier's field kinds, the table of
modifier classes), so using an item that is not deprecated never warns.

## The local offset

`local-offset` reads the system's offset with `localtime_r` on Unix and
`SystemTimeToTzSpecificLocalTime` on Windows
(`sys/local_offset_at/unix.rs`, `sys/local_offset_at/windows.rs`). Since
time 0.3.37 the reads need no single-threaded process, so
`UtcOffset.current_local_offset` and `OffsetDateTime.now_local` work in a
Ruby process, which on Linux always runs more than one thread (the VM
starts its own).

What stays process-wide is the time-zone cache `tzset` refreshes.
`util::refresh_tz` refreshes it only when time can prove the call sound:
on illumos, NetBSD, and macOS, whose environment functions are
thread-safe, or in a single-threaded process
(`sys/refresh_tz/unix.rs`), and answers `None` otherwise. Off Unix,
time's fallback has nothing to refresh and answers `Some(())`
(`sys/refresh_tz/imp.rs`). So `Util.refresh_tz` answers `true` on macOS
and Windows and `nil` on Linux, Rust's `Option<()>` as `true` or `nil`,
since `nil` alone could not tell the two apart. `test_local_offset.rb`
asserts each per platform.

Setting `TZ` through `ENV` does not refresh the zone at once: Ruby only
marks its zone stale (`reset_by_modified_env` and `ruby_reset_timezone`,
Ruby v4.0.9 `hash.c` and `time.c`), and runs `tzset` at its next
local-time conversion, such as `::Time.now.utc_offset`. Until then, or
until `Util.refresh_tz` where time can make it sound, time may read the
zone `tzset` last loaded.

`refresh_tz_unchecked` is not bound ("What the gem does not bind").

## Large dates

time's `large-dates` feature widens years from ±9,999 to ±999,999
(`date.rs:33-43`), and changes behavior beside that, so one build cannot
hold both sides, and `cargo-features.md` lists it as offered at install,
off by default as in time. With it:

- `Date::MIN` and `MAX` and every type's range move, and
  `Parsed#set_year` takes years past 9999.
- `to_s` writes a `+` before a year of five or more digits
  (`date.rs:1580-1586`), and RFC 2822 refuses those years
  (`formatting/formattable.rs:711-716`).
- Version 3 accepts `[year range:extended]`, and versions 1 and 2 and
  the `strftime` codes `%Y`, `%C`, `%G`, `%F`, and `%c` build the extended
  year components (`format_description/parse/strftime.rs:228-424`).
- Parsing can become ambiguous where it was not, as time's documentation
  says (`lib.rs:33-40`).

With `large-dates`, time 0.3.55 refuses version 3's `[year
repr:last_two]` with `InvalidModifierCombination` at byte index
4294967295: it gives every version 3 year a range of its own making
(`format_description/parse/format_item.rs:203-210`) and rejects any range
beside `last_two` (`:579-582`, `:591-594`). time's tests never meet it,
since their `fd!` defaults to version 1. The gem answers as time does,
`test_version_3_last_two_years_parse_as_time_parses_them` pins it, and
the RDoc of `FEATURES` says so.
time-macros accepts the same description, so
`Ferro::Time.format_description("[year repr:last_two]", version: 3)`
answers a description where `parse_owned(3, ...)` raises ("Macros").

Nothing in the gem hard-codes a year limit; the tests that assume
four-digit years read the limit from the build, through
`TimeSuite::LARGE_DATES`, which reads `Ferro::Time::FEATURES`. A library
that needs one range checks `FEATURES` when it loads.

## The GVL and Ractors

Every call keeps the GVL: each is short CPU work, or one system call for
the clock or the local offset, too short for releasing and retaking the
lock to pay off.

The extension marks itself Ractor-safe with `rb_ext_ractor_safe(true)`,
and the `SAFETY` comment on that block in `ext/ferro_time/src/lib.rs`
gives the reasons from Ruby's `extension.rdoc`: time keeps no mutable
state of its own, its system calls are thread-safe, the extension keeps
no Ruby value in a static besides magnus's class lookups, every value
type is frozen when made, and each mutable object is reached from one
Ractor only, with its `Mutex` never held across Ruby code. Every value
of time's types the gem makes, but the mutable ones, is frozen and
shareable, so another Ractor receives the object itself. The errors and
the Arrays the gem answers are not frozen, as Ruby leaves exceptions and
Arrays.

`Init_` resolves magnus's lazy class lookup for each wrapped type on the
main Ractor, beside the code that defines its class (`values.rs`,
`format.rs`, `parsed.rs`, `copy.rs`, and `iter.rs`, whose macro for the
iterator classes writes it), so that Ractors which each make their first
value at once never race for it ([ferro-arboard's design](../../../arboard/docs/contributors/design.md),
"Ractors", has the hang). The test helper's `ClassLookups.watch` fails a
test in which magnus looks a class up, so a wrapped type added later
without the line fails the suite that wraps it.

On Windows, the Ractor tests run in a child Ruby, because Ruby 4.0.9's
Windows scheduler can hang when a Ractor starts a garbage collection
while the main Ractor has another thread asleep and its main thread
waits in `Ractor#value`. [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor
barrier on Windows", traces the bug through Ruby's source.

## Tests

time's integration tests (`tests/integration/*.rs`) are the answer
key, ported file by file into `test_port_*.rb`. Each Ruby test has its
Rust test's name and cites its line, so a script that lists every
`#[test]` and `#[rstest]` function per file and looks for `test_<name>` in
the matching port finds every gap. The ports translate mechanically:
time's macros become the gem's constructors, Rust's compound
assignments become an operator and an assignment, `SystemTime` becomes
`::Time`, and a `#[should_panic]` test asserts the refusal's
`RangeError`.

time's integration tests run only with every feature on
(`tests/integration/main.rs:10-73`), so their expectations are a
`large-dates` build's. The ports branch on `TimeSuite::LARGE_DATES`: the
cases that need the wider years run against the `large-dates` build,
which CI builds as one of the gem's option sets, and the default build
expects what time answers without the feature, such as the
standard-range year components ("Format items"). Two tests of version 3
descriptions, `test_format_date` and part of
`test_parse_date_invalid_component`, use version 1 as time's `fd!` does,
since version 3 cannot hold their `last_two` cases on a `large-dates`
build ("Large dates").

A script that looks for gaps finds the tests of what has no Ruby
counterpart, which the ports leave out: the `f32` operators (`mul_f32`,
`f32_mul`, `div_f32`, and their assignments; "Numbers"),
`std_sub_assign_overflow`, which needs Rust's `SubAssign` to keep std's
type and panic ("std's Duration"), `display_time_padding` and
`display_offset_padding`, which Ruby's padding of `to_s` answers
("Debug and Display"), the `failed_write_*` tests, which write to a full
`io::Write`, as a Ruby String never is, `sum_iter_ref`,
which shares `test_sum_iter` since Ruby has no borrowed iterator, the
hidden items' tests (`time_fn`, `local_offset_soundness`; "What the gem
does not bind"), and `meta.rs` and `main.rs`, which check Rust's sizes,
auto traits, and compile failures.

Beside the ports:

- `test_examples.rb` runs every RDoc example in `sig/`, comparing each
  `# =>` line with what the code answers.
- `test_values.rb`, `test_parsed.rb`, `test_iter.rb`, `test_unit.rb`,
  `test_format_items.rb`, `test_errors.rb`, `test_error_fields.rb`,
  `test_error_conversions.rb`, `test_integer_arguments.rb`, and
  `test_deprecated.rb` pin the
  Ruby-side contracts: frozen and shareable values, no allocator,
  equality, hashing, ordering, type checks, copies, frozen refusals,
  consumed iterators, and deprecation warnings.
- `test_panics.rb` and `test_timestamp.rb` pin every refusal with
  time's text. `test_timestamp.rb` also runs a seeded fuzz over
  `Timestamp`'s constructors, conversions, arithmetic, and parsers near
  both ends of the range in a child Ruby, which must write nothing to
  standard error.
- `test_citations.rb` checks that each link to the crate's source stays
  inside its file and version.
- `test_system_time.rb`, `test_system_time_arithmetic.rb`,
  `test_std_duration.rb`, `test_instant_ext.rb`, `test_ext_scope.rb`,
  `test_slice_conversions.rb`, and `test_io_error_conversion.rb` cover
  the std types and the refinements.
- `test_macros.rb` ports time's macro tests and pins what Ruby sees of
  each macro's function: its answers, each refusal's `ArgumentError`
  with time-macros' text, and the frozen Array that versions 1 and 2 of
  `format_description` answer.
- `test_local_offset.rb`, `test_iso8601.rb`, `test_gem.rb`, and
  `test_ractor.rb` cover the local offset, ISO 8601, the gem's version
  and features, and Ractors.
- The Rust tests (`cargo test`) drive every real panic beside its
  refusal, pin every `Display` text and `Debug` shape the Ruby side
  copies, check the ISO 8601 composition and the item encoding against
  time, and check the unit comparisons.

## Builds and dependencies

The extension depends on time `=0.3.55`, magnus 0.9.4 with its `bytes`
feature, for reading a String's bytes whatever its encoding, rb-sys
0.9.130, and the vendored time-macros, which brings proc-macro2 and
num-conv ("Macros"), and on nothing else.

time's features sort as `cargo-features.md` has them. `std` (which turns
on `alloc`), `formatting`, `parsing`, and `local-offset` are built in,
and `macros` stays on, though the extension's macros run the vendored
copy of time-macros, not the one the feature builds ("Macros"). `large-dates` is offered at install ("Large
dates"): the extension's `[features]` table forwards it, `extconf.rb`
passes Cargo's flags, and `Ferro::Time::FEATURES` names it when built. A
Rust test checks `FEATURES` against the `[features]` table, so a feature
added there cannot be missing from it. The rest are dropped (below).

The gem carries magnus 0.9.4 in `vendor/magnus_time`, patched to pass and read
Ruby 4.1's lengths at their width on Windows, and `extconf.rb` keeps
rb_sys's Makefile from passing, on Windows, environment variables whose
names differ only in case. Every Ferro gem carries the same change, for
the reasons in [`repository.md`](../../../../docs/contributors/design/repository.md), "Builds", and the
comments in `Cargo.toml` and `extconf.rb` say when each goes.

With the workspace's release profile, Cargo keeps symbols and leaves
out debug information, so a backtrace from an installed gem names
Ferro's and time's functions.

## What the gem does not bind

The gem binds every public item of time 0.3.55, its deprecated items
included.
time has no `#[cfg(target_os)]` public
item: `local-offset`'s functions exist everywhere and answer per
platform, so the gem has no platform signature file. time's private
modules (`date`, `formatting::component_provider`, `num_fmt`,
`parsing::combinator`, `sys`, `hint`, `internal_macros`) and the sealed
traits' methods are not part of its public API.

### Hidden items

These are `#[doc(hidden)]`, outside time's public API, as the
translation table's hidden-item row has it, and unbound.

| time 0.3.55 | Citation | What it is |
|---|---|---|
| `Instant` (also deprecated) | `lib.rs:145-148`, `instant.rs:31-36` | time's old wrapper of std's `Instant`, which `InstantExt` and Numeric seconds stand for |
| `SignedDuration::time_fn` (also deprecated) | `signed_duration.rs:1315-1330` | times a closure |
| `Date::__from_ordinal_date_unchecked`, `Time::__from_hms_nanos_unchecked`, `UtcOffset::__from_hms_unchecked`, `Timestamp::__new_unchecked` | `date.rs:121-124`, `time.rs:159-162`, `utc_offset.rs:169-172`, `timestamp.rs:146-149` | `unsafe` constructors for time's macros |
| `format_description::__private` (`FormatDescriptionV3Inner`, its `into_opaque`, version 3's `Component`) | `format_description/mod.rs:36-39` | the macros' view of a version 3 description, which the extension calls to build what `format_description!` builds, and binds nothing from ("Macros") |
| `FormatItem` (also deprecated) | `format_description/mod.rs:42-44` | an alias of `BorrowedFormatItem` |
| `DoNotRelyOnWhatThisIs` | `format_description/well_known/iso8601/adt_hack.rs:11-12` | the integer an encoded `Config` is |
| `Parsed::offset_minute`, `offset_second`, and their `set_` and `with_` forms (also deprecated) | `parsing/parsed.rs:771-794`, `:896-921`, `:1088-1121` | unsigned forms the `_signed` accessors replace |
| `Format::into_invalid_serde_value` | `error/format.rs:115-124` | serde's error, for the `serde` feature's macro |
| `util::local_offset` (`Soundness`, `set_soundness`, `get_soundness`; also deprecated) | `util.rs:135-160` | a no-op since 0.3.37, always `Sound` |
| `Sealed::parse` on the sealed `Parsable` | `parsing/parsable.rs:75-78` | a sealed trait's method, in a private module |
| the `never: Infallible` field of the two `UnexpectedTrailingCharacters` variants | `error/mod.rs:69-70`, `error/parse.rs:24-25` | the field that keeps the variants empty ("Variants no value can have") |

### Impossible to bind

| time 0.3.55 | Citation | Why |
|---|---|---|
| `util::refresh_tz_unchecked` | `util.rs:86-125` | time says "it is not possible for a library to soundly call this method" (`util.rs:111`): the caller must vouch that no other thread, Rust or not, changes the environment, and a Ruby process holds threads the gem cannot see, from Ruby and from other extensions, and Ruby's `ENV[]=` runs `setenv` on any of them. The `unsafe` block a binding needs would have nothing for its `SAFETY` comment to cite. `Util.refresh_tz` is the sound binding |

### No Ruby counterpart

Some items have nothing in Ruby to mean, and the gem binds what each
stands for instead:

- **`Result<T>`** (`lib.rs:159-160`): Ruby raises.
- **`Sum` and `Sum<&Self>` for `SignedDuration`**
  (`signed_duration.rs:1919-1938`): `durations.sum(Duration::ZERO)` folds
  with `+`, as `Sum` does, and Ruby has no borrowed iterator to tell the
  two impls apart.
- **`StaticFormatDescription`** (`format_description/mod.rs:57`): a
  type alias names no value; it is an Array of `BorrowedFormatItem`.
- **`EncodedConfig`**
  (`format_description/well_known/iso8601/adt_hack.rs`): the Integer
  `Config#encode` answers.
- **`FusedIterator`**, a marker trait: the tests pin the behavior its
  contract states ("Iterators").
- **`Formattable`, `Parsable`, `MultipleOf`, and `DefaultOutput`**, sealed
  traits: the descriptions `format` and `parse` take, and `per` and
  `per_t`, stand for them, and a value they lack raises `TypeError`.
- **The `Mul` and `Div` impls for `f32`, `i8`, `i16`, `u8`, `u16`, and
  `u32`**: Ruby has one Integer and one Float ("Numbers").
- **`SmartDisplay`**: `to_s` ("Debug and Display").

### Cargo features

The gem drops these features, as `cargo-features.md` lists them:

- `serde`, `serde-human-readable`, and `serde-well-known` (`serde/`, and
  the impls on every type): they serve a serde caller, which Ruby code
  is not, and the formats they serialize with are bound directly.
  `serde-well-known` gates no code of its own; it turns on `serde`,
  `formatting`, and `parsing`. time's serde ISO 8601 configuration,
  `Config::DEFAULT.set_year_is_six_digits(true)`
  (`serde/iso8601.rs:24-26`), is the same calls in Ruby.
- `rand`, `rand08`, `rand09`, `rand010`, and `quickcheck` (`rand08.rs`,
  `rand09.rs`, `rand010.rs`, `quickcheck.rs`): they implement Rust traits
  for Rust's random generators and property tests, which Ruby code cannot
  call, and building them would add their crates to the lockfile and the
  license review for nothing.
- `wasm-bindgen` (`interop/js_sys_*.rs`): it compiles only for
  WebAssembly, and Ruby has no `js_sys::Date`.
