<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-idna

ferro-idna binds idna, the crate that Rust's url crate converts hosts
with: the WHATWG URL Standard's domain to ASCII and domain to Unicode,
every option of UTS #46, and Punycode. This document explains the gem to
the people who change it: how its Ruby and Rust halves divide the work,
why each translation from Rust is the one it is, where the traps are,
and what the gem leaves unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md); this document records how
ferro-idna applies them and the cases they leave to the gem.

## Sources

The gem binds idna 1.1.0, the latest release. The servo/rust-url
repository has no tag for it, so read the source Cargo unpacks: run
`cargo metadata --format-version 1` in `gems/idna` and open the directory
of idna's `manifest_path`. `gems/idna/Cargo.lock` pins idna's Unicode
data as well, and idna's answers depend on that data: idna_adapter 1.2.2,
which reads ICU4X through icu_normalizer and icu_properties 2.4.0. magnus
0.9.4 and rb-sys 0.9.130 are the versions every Ferro gem locks.

Citations are `file:line` in idna 1.1.0 unless they name another crate.
idna is `MIT OR Apache-2.0`, "Copyright (c) 2013-2025 The rust-url
developers" (its `LICENSE-MIT`), so the gem's code is too, and prose or
code taken from idna sits between SPDX snippet comments with that line.

## Why idna is a separate gem

url depends on idna (url 2.5.9 `Cargo.toml`, `[dependencies.idna]`) but
does not re-export it, so a Rust program reaches idna's API as `idna::`,
never as `url::idna`. Holding idna's API inside ferro-url would invent a
path the crate lacks, so idna has a separate gem, ferro-idna, and
ferro-url links a second copy of idna into its extension.

The two copies are harmless. A copy of a crate is dangerous only when the
crate keeps state the operating system holds once per process
([`repository.md`](../../../../docs/contributors/design/repository.md), "Which crates, in which gem"), and
idna keeps none: `Uts46::new` is a `const fn` over
`idna_adapter::Adapter::new()` (`src/uts46.rs:500-508`), which reads
ICU4X's compiled data, immutable statics private to each extension. Each
extension carries a copy of the Unicode tables.

The copies could still disagree about a domain if the two gems locked
different releases of idna or of the data under it. ferro-url's
`test_url_locks_what_ferro_idna_locks` fails when any package both
lockfiles name differs between them, so a change to idna's lock is a
change to ferro-url's in the same commit.

## How the halves divide the work

Ruby holds the public API: every class, constant, RDoc, and RBS
signature. The extension defines one private module,
`Ferro::Idna::Native`, holding a function per idna call and one wrapped
type, `Native::AsciiDenyList`. Ruby checks each deny list, enum value,
and byte-taking String before it calls a native function, so a wrong
argument raises Ruby's `TypeError` before anything reaches idna.

idna's modules become Ruby modules of the same names: `idna::uts46` is
`Ferro::Idna::Uts46`, its struct `idna::uts46::Uts46` is
`Ferro::Idna::Uts46::Uts46`, and `idna::punycode` is
`Ferro::Idna::Punycode`. idna re-exports `uts46::AsciiDenyList` at its
root (`src/lib.rs:53`), so `Ferro::Idna::AsciiDenyList` is the same class
object as `Ferro::Idna::Uts46::AsciiDenyList`, not a second class.

idna's enums are Ruby classes with one frozen instance per variant, and
the instances cross to Rust as their variant names. The native layer
matches each name back to the Rust variant, and answers an outcome of
`process` as a path under `Uts46`, such as
`ProcessingError::ValidityError`, which Ruby turns into the constant or
the exception to raise.

The native layer raises an exception of a Ruby class by walking the path
under `Ferro::Idna` with `const_get` on each value. magnus's `RModule`
refuses a class (magnus 0.9.4 `src/module.rs:85-86`, `:208-218`), so a
walk through `RModule` fails at the first nested class, and
`Uts46::ProcessingError::ValidityError` could never be raised. Keep the
walk on plain values.

## Strings and encodings

idna takes a domain in two forms, and the gem keeps the difference.

The functions that take `&[u8]` or `Cow<[u8]>` (`domain_to_ascii_cow`,
`domain_to_ascii_from_cow`, and every `Uts46` method) take a String's
bytes, whatever its encoding. idna checks that the bytes are UTF-8 and
treats any that are not as an error in the domain
(`src/uts46.rs:517-519`), so they raise or mark `Errors` the way any bad
domain does.

The functions that take `&str` (`domain_to_ascii`,
`domain_to_ascii_strict`, `domain_to_unicode`, `verify_dns_length`, the
Punycode functions, and the deprecated API) take magnus's conversion to a
Rust `String`. magnus transcodes a String in another encoding to UTF-8,
and raises `EncodingError` when the String cannot be read as UTF-8
(magnus 0.9.4 `src/r_string.rs:1276-1285`, `:1209-1222`).

So one String can fare differently in the two forms. A Latin-1 String
holding `ü` reaches `domain_to_ascii` as `ü`, transcoded, and reaches
`domain_to_ascii_cow` as the single byte `0xFC`, which idna rejects.
Each behavior follows from the type idna takes, translated by the table,
so keep both: neither form should transcode or refuse in the other's
place.

`domain_to_ascii_cow` and `domain_to_ascii_from_cow` differ in Rust only
in borrowing: one borrows its input, the other takes a `Cow` it may hand
back. Ruby has no borrowed String, so both exist and do the same thing.
Every result is a UTF-8 String.

Rust's `char` has no Ruby type. A character is a one-character String,
as `String#chars` answers, and a sequence of `char` (`Vec<char>`,
`&[char]`) is an Array of them, wherever it crosses: `Punycode.decode`
answers one, `Punycode.encode` takes one, and the label and TLD that idna
hands the `output_as_unicode` callback (`&[char]`, `src/uts46.rs:665`)
reach Ruby as one each, so `label.join` is the text. A callback that took
Strings would have two Ruby types for one Rust type, and a label that
`Punycode.encode` takes would have to be split into characters first. The
gem relies on magnus's `char` conversion, which raises `TypeError` for a
String of any other length and `EncodingError` for one that is not UTF-8
(magnus 0.9.4 `src/r_string.rs:1350-1368`), as Rust's type checker would
refuse the value.

## Errors

idna has one error type, `Errors`, a struct with no fields whose
`Display` is its `Debug` text, `Errors` (`src/lib.rs:63-84`). Ruby's
`Errors < StandardError` has that message and carries nothing else.
`Errors.default` is idna's `Default` (`#[derive(Default)]`,
`src/lib.rs:64`), as for every type that has it. `Errors.new` stays as
well, though idna's `Errors` has no `new`: Ruby's `raise` builds an
exception with `new`, so the class keeps its constructor, with the
message defaulting to idna's, and `default` answers what `new` does.

The gem raises `Errors` only for what idna returns. A panic inside idna
raises the gem's base class, `Ferro::Idna::Error`, with the message
`idna panicked: ...`, as the error rule in
[`translation.md`](../../../../docs/contributors/design/translation.md) has it. `Errors` is not a subclass
of `Error`: a caller who rescues `Error` to catch a panic does not catch
every bad domain with it.

idna implements std's `Error` for `Errors` with an empty body, twice, for
`std` and for `core` (`src/lib.rs:75`, `:78`), so the trait's defaults
answer. The gem binds it by the translation table's row for std's `Error`
on a type the crate defines: `source` answers `nil`, since `Errors` holds
no error; `description` answers std's text, `description() is deprecated;
use Display`, and warns as the gem's other deprecated items do ("The
deprecated Config and Idna"): `warn` with `uplevel: 1` and
`category: :deprecated`, with std's note after the name; and `cause` is
Ruby's `Exception#cause`, which the gem leaves alone. The native layer
calls the three methods on the crate's `Errors` (`errors_std`), as
`debug` does, and an impl that answered an error from `source` or
`cause` would raise the gem's base `Error`, naming it, since the gem has
no Ruby value for one. A Rust test pins the defaults. Overriding
`Exception#cause` to answer `source` was weighed and lost: it would change
what every `raise` inside a `rescue` sets. `ProcessingError`, which
idna's `Uts46::process` returns, implements no std `Error`, so it has no
such methods.

### A Result inside a tuple

`domain_to_unicode`, `Uts46::to_unicode`, `Uts46::to_user_interface`,
and the deprecated `Config::to_unicode` answer a pair whose second item
is a `Result<(), Errors>`. Raising the `Err` would lose the first item,
and idna keeps it on purpose: the text marks each error with U+FFFD for
a person to read. So each answers a two-element Array, `[text, nil]` for
`Ok(())` and `[text, errors]` with an `Errors` that is made but not
raised for `Err`. The RDoc of each carries idna's warning that the text
must not reach a network protocol when the second item is an error.

### ProcessingError

`Uts46::process` answers `Result<ProcessingSuccess, ProcessingError>`,
so it raises for an `Err`, as the `Result` row of the translation table
has it. `ProcessingError` is a fieldless enum with a derived `Debug` and
no `Display` (`src/uts46.rs:421-433`), so Ruby's
`Uts46::ProcessingError < StandardError` has a subclass per variant whose
message is the variant's `Debug` text, `ValidityError` or `SinkError`.
Raising loses nothing: with `ErrorPolicy::MarkErrors`, the output idna
wrote before the error is in the caller's sink. `SinkError` is raised
when a sink's `write` raises, with that exception as its `cause`
("Sinks").

`ProcessingError` derives `PartialEq`, which compares variants alone, so
`ProcessingError#==` answers whether the other object is an instance of
the same variant class. Ruby's `Exception#==` would also compare messages
and backtraces, and two `ValidityError`s raised in different places would
differ. `ProcessingError` derives `Eq` and no `Hash`
(`src/uts46.rs:422`), so its `eql?` and `hash` are Ruby's. `Errors`
derives no `PartialEq` and keeps `Exception#==`. "Equality", under
Values, has every other type.

### Inputs idna panics on

magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so every call into idna runs under
`catch_unwind`, and the inputs idna is known to panic on never reach it.
The derived impls the gem calls outside a function's `guarded` block
(`Errors`' `Default` and `Debug`, the `Debug` of `ProcessingSuccess` and
`ProcessingError`, and `AsciiDenyList`'s `PartialEq`) run under it too,
through wrappers in `lib.rs` (`debug_text`, `equal`, and `defaulted`).
None of them can panic, by idna's source, so a Rust test drives each
wrapper with a value whose impls do.

- `AsciiDenyList::new` asserts that its deny list holds no non-ASCII
  byte, dot, hyphen, digit, or letter (`src/uts46.rs:301-321`). The native
  layer checks each byte first, in that order, and raises `ArgumentError`
  with the assertion's message. idna has no error variant to refuse it
  with. A Rust test drives idna's real panic for each kind of byte and
  compares the messages, so a change to idna's wording fails the build.
- The deprecated `Config::use_idna_2008_rules` asserts that its argument
  is `false` (`src/deprecated.rs:204-214`). `true` raises `ArgumentError`
  with idna's message, pinned the same way.

The other panics in idna's source cannot be reached from Ruby. The
`unreachable!` arms on `ProcessingError::SinkError`
(`src/uts46.rs:584`, `:689`; `src/deprecated.rs:103`, `:126`) run only for
a sink that fails, and the sinks the gem hands idna, a recording writer
for `process` and Rust Strings for the deprecated `Idna`, never fail: a
Ruby sink's failure is raised after idna returns ("Sinks").
`From<PunycodeEncodeError> for ProcessingError` is `unreachable!`
(`src/uts46.rs:441-447`) because idna caps the input it encodes
(`PUNYCODE_ENCODE_MAX_INPUT_LENGTH`, `src/uts46.rs:44`). The remaining
`unwrap`s and `panic!`s guard idna's internal invariants, such as at least
one label in a domain (`src/uts46.rs:811`), and `catch_unwind` covers
them.

### verify_dns_length

`uts46::verify_dns_length` has two traps.

It asserts that its argument is ASCII with `debug_assert!`
(`src/uts46.rs:465`), which a release build compiles to nothing. rb_sys
builds a gem that RubyGems installs in release mode, whatever
`RB_SYS_CARGO_PROFILE` says (rb_sys 0.9.130 `cargo_builder.rb:33-37`,
`:114-116`; `mkmf.rb:404-408`), so a non-ASCII argument gets idna's
length verdict, counted in bytes; an extension compiled from a checkout
with `RB_SYS_CARGO_PROFILE=dev` raises `Error` (`idna panicked:
assertion failed: bytes.is_ascii()`). The RDoc says only what an
installed gem does, since a debug build is how a contributor builds the
gem, not something a caller of it can choose.

idna's doc comment inverts the second argument: it says the trailing dot
is allowed when the argument is `false` (`src/uts46.rs:458`), and the
code allows it when the argument is `true` (`src/uts46.rs:466-470`). The
gem binds the code, and its RDoc states what the code does. Read the
code, not the comment, when either changes.

## Values

### AsciiDenyList

idna's `AsciiDenyList` keeps its bits in a private field
(`src/uts46.rs:269-274`), so Ruby cannot hold them. A Ruby
`AsciiDenyList` holds a `Native::AsciiDenyList`, which wraps idna's value
and is frozen and shareable. The native class has no allocator, so a
native deny list comes only from idna's three constants, `EMPTY`, `STD3`,
and `URL`, or from `new`, which refuses first what idna would panic on
("Inputs idna panics on").

`==` is idna's `PartialEq`, so `AsciiDenyList.new(false, "") ==
AsciiDenyList::EMPTY`. idna derives no `Hash`, so `eql?` and `hash`
stay Ruby's identity, and two equal deny lists are two Hash keys.

### Enums

`Hyphens`, `DnsLength`, `ErrorPolicy`, and `ProcessingSuccess` are
classes whose only instances are frozen constants, one per variant, with
`new` private. Each derives `PartialEq` on unit variants, so `==` by
identity is idna's equality. A Marshal copy would otherwise be a second
instance, unfrozen and not `==` to its constant, which every method
would still accept, since the native layer reads only a value's name.
So each class writes the variant's name in `_dump`, and `_load` answers
the constant of that name, as ferro-global_hotkey's `HotKeyState` does,
and raises `ArgumentError` for any other name. None derives `Ord` or
`Hash`, so none is `Comparable`. Each has `to_i`, the integer a Rust
caller reads with `as` (the translation table's row for a fieldless
enum's integer value), which the native layer answers by casting the
variant, so the number cannot drift from idna's: idna gives no variant a
discriminant, so they count from 0 in declaration order. `ProcessingError`
has it on each variant class, as it has `debug`. idna marks `Hyphens`, `DnsLength`, and `ErrorPolicy`
`#[non_exhaustive]` (`src/uts46.rs:354-401`), which Ruby has nothing to
translate to, so their RDoc says a later idna may add variants.

### Equality

Each type compares as idna 1.1.0 derives, by the equality rows of the
translation table, and the gem has no `Data` class.

- `ProcessingError` is under Errors: its `==` is the derive's, and its
  `eql?` and `hash` are Ruby's.
- `AsciiDenyList` derives `PartialEq`, `Eq`, and `Copy` and no `Hash`
  (`src/uts46.rs:270`), so its `==` calls the crate's, as
  "AsciiDenyList" has it, and its `eql?` and `hash` are Ruby's.
- `Hyphens`, `DnsLength`, `ErrorPolicy`, and `ProcessingSuccess` derive
  `PartialEq` and `Eq` (`:355`, `:379`, `:392`, `:404`) and are frozen
  constants, one per variant, which `dup`, `clone`, and Marshal answer
  as themselves ("Enums"), so identity is their value equality.
- `Uts46`, `Idna`, and `Config` derive no `PartialEq` and define none.

### Copies

Every idna type that derives `Copy` (`AsciiDenyList`, the four enums, and
the deprecated `Config`) answers itself for `dup` and `clone`, as the
`Copy` row of the translation table has it. A Rust copy equals its
original, and Ruby's `Object#dup` would make an unfrozen object that no
Ractor may share.

`Uts46` derives nothing (`src/uts46.rs:488-491`), and the deprecated
`Idna` derives only `Default` (`src/deprecated.rs:65`), so neither is
`Clone`, and Rust code cannot copy one. Both are frozen and shareable,
so the translation table's row for a value that implements `Send` and
not `Clone` gives another Ractor the object itself, and a copy is
something the crate lacks. So `initialize_copy` raises `TypeError`, in
the words Ruby uses for a `Thread`, as ferro-rfd's `Future` does, and
`dup` and `clone` raise with it. Ruby's `Object#dup` would answer an
unfrozen copy, which another Ractor would then be handed as a copy
rather than refused. A Ruby `Uts46` holds nothing of idna's (the native
layer calls `Uts46::new` for each method call, a `const fn` over
compiled data), so a copy would behave as `Uts46.new` does, but behavior
alone does not decide a translation: the crate has no copy to translate.

### Debug and inspect

A type that implements `Debug` has a `debug` method answering idna's
text, and `inspect` stays Ruby's, as the translation table has it.

| idna type | `Debug` | Ruby |
|---|---|---|
| `Errors` | derived (`src/lib.rs:64`) | `Errors#debug`, `"Errors"` |
| `ProcessingSuccess` | derived (`src/uts46.rs:404`) | `#debug`, `"Passthrough"` or `"WroteToSink"` |
| `ProcessingError` | derived (`src/uts46.rs:422`) | `#debug` on each variant class |
| `AsciiDenyList`, `Hyphens`, `DnsLength`, `ErrorPolicy`, `Uts46` | none | no `debug` |
| `Config`, `Idna` | none (`src/deprecated.rs:65`, `:132`) | no `debug` |

The Ruby classes for these hold no Rust value, so each `debug` calls a
native function that rebuilds the Rust value from the variant's name and
formats it with `{:?}`. The text therefore cannot drift from idna's, and
Rust tests pin each one.

## Callbacks and sinks

### output_as_unicode

`to_user_interface` and `process` take idna's
`FnMut(&[char], &[char], bool) -> bool`, which idna calls for each label
that needs a decision. Ruby takes it as the translation table's closure
row says: `to_user_interface`, whose closure is its last parameter,
takes a block or any object that answers `call`, exactly one of them;
`process` takes it positionally, because its two sinks follow it. A
block given to `process` is ignored, as Ruby ignores a block that a
method does not take; the error rule raises only for a breach of Ruby's
rules, and this is none. Each call gets the label and the TLD as Arrays of
one-character Strings ("Strings and encodings") and the bidi flag, and a
truthy answer means Unicode. ToASCII is
`->(*) { false }` and ToUnicode `->(*) { true }`, as idna's docs say
(`src/uts46.rs:716-720`).

idna calls the closure inside its processing, on the calling thread, with
the GVL held, so Ruby code runs in the middle of idna's work. magnus calls
Ruby under `rb_protect`, so a Ruby exception, or a `throw`, comes back to
Rust as an `Err`, and Ruby's raise never jumps across idna's frames.
The gem keeps the first such `Err`, answers `false` (Punycode) for every
later label without running Ruby, and raises the kept exception once
idna returns, dropping the text idna computed.

### Sinks

`process` writes to a `W: core::fmt::Write`, which the caller reads
afterwards. Ruby's `sink` and `ascii_sink` are each a mutable String,
which the call appends to, or any object that answers `write`, which it
gives each piece idna wrote; `ascii_sink` may be `nil`, Rust's `None`.
This is ferro-time's design for `format_into`
([ferro-time's design](../../../time/docs/contributors/design.md), "Formatting and parsing"), so the two gems give
a Ruby sink what a crate writes the same way: the extension hands idna a
writer that records each `write_str` (`Pieces`, in `src/uts46.rs`), and
Ruby gives the sinks what it recorded once idna returns, `sink` first
and then `ascii_sink`, which is the order idna writes them in
(`src/uts46.rs:935`). `fmt::Write::write_char` makes a `write_str` of the
character, so a piece is what one `write_str` was given, and one of no
text is a piece, as a Rust writer would see it.

The sink's `write` is called once for each piece, in order, with a
UTF-8 String. An exception it raises ends the calls, as a `fmt::Error`
ends idna's writing, and is raised as `ProcessingError::SinkError`, with
the exception as its `cause`: raising `SinkError` inside the `rescue`
sets the `cause` as Ruby does for any exception. The later pieces and
the other sink are never written, and the failure takes the place of
`ValidityError`, since in Rust the sink's failure comes first. Only a
`StandardError` stands for the `fmt::Error`; an exception that is not
one, a `Interrupt` or a `throw` among them, passes through, as it does
from ferro-time's sink, since no Rust writer reports one. The sink's
answer is not read, as `write_str` reads none.

Recording rather than calling the sink inside idna keeps the sink's
exception whole: idna's `fmt::Error` carries nothing, so an exception
raised beneath idna's frames would come back to idna as a `fmt::Error`
and be lost, so the gem calls no Ruby sink beneath idna. It has two
costs, which the RDoc states. The sink hears nothing until idna
has finished, so `output_as_unicode` runs for every label even when the
sink would have failed at an early one, where Rust would have stopped
calling it. An exception the callback raises comes out before any sink
is written to, where Rust would have met a sink's failure first if the
sink failed earlier.

A String sink takes all the pieces at once, with `<<` and not
`append_as_bytes`, as it always has: the output is UTF-8, so the append
follows Ruby's rules for `<<`, and a sink Ruby cannot append to (a
non-empty UTF-16 String for any output, or a binary one holding a high
byte for output that is not ASCII) raises `Encoding::CompatibilityError`
in place of the answer or of `ValidityError`, after idna ran, and
`sink` already holds its output when the append to `ascii_sink` fails.
The RDoc states those cases, and tests pin the order. A frozen String
raises `FrozenError` and an object that is neither a String nor answers
`write` raises `TypeError`, both before idna runs, so a refused call
leaves both sinks as they were.

A Rust test drives idna to `SinkError` with a failing sink written in
Rust, and the recorder's pieces equal what a `String` sink receives.

## The deprecated Config and Idna

idna marks `Config` and `Idna` `#[deprecated]` (`src/deprecated.rs:64-67`,
`:131-135`), and the gem binds both, as the translation table's row for a
deprecated item has it. Ruby marks a deprecated constant with
`deprecate_constant`, so naming `Ferro::Idna::Config` or
`Ferro::Idna::Idna` warns when `Warning[:deprecated]` is on, in Ruby's
words for a deprecated constant. idna's two deprecated items are both
types, which a deprecated constant fits. Code inside the gem names
`Config` through a private alias, `ConfigType`, so that the gem itself
never warns.

They are idna's only way to ask for transitional processing (`ß` to
`ss`), which `Uts46` does not offer (`src/uts46.rs:20`).

`Config`'s four flags are private fields (`src/deprecated.rs:135-140`).
Ruby holds them in a frozen `Config`, and each native call rebuilds the
Rust `Config` from `Config::default()` through idna's setters, so a
flag reaches idna only by the path a Rust caller takes. Each setter
answers a new frozen `Config` and leaves the receiver as it was, as
Rust's setters do on a `Copy` value.

`Idna::to_ascii` and `Idna::to_unicode` append to a `&mut String` the
caller holds. Ruby takes a mutable String, hands the native layer its
text, and appends to the String what idna added, then raises `Errors` if
idna failed. The native layer answers the text after the length the
String had, which idna only appends to, so the String keeps its encoding:
a binary one stays binary, taking the bytes as they are, and any other
takes the text with `<<`, whose rules the RDoc gives. A frozen String, or
anything but a String, raises before idna runs. A String that is not
UTF-8 text reaches the native layer transcoded, or raises `EncodingError`,
as for every `&str` ("Strings and encodings").

`Idna::to_ascii` checks the DNS length, when its `Config` asks, over
different text depending on idna's outcome. When idna rewrites the
domain into the String, it checks all of the String, including what the
caller had there before (`src/deprecated.rs:96-101`), and on failure the
rewritten text stays appended. When the domain passes through unchanged,
it checks the domain alone and appends nothing on failure
(`src/deprecated.rs:89-95`).

## The GVL and Ractors

Every call keeps the GVL. Each is CPU work over tables already in memory,
too short for releasing and retaking the lock to pay off, and the callback
runs Ruby code in the middle of the call, which needs the lock anyway.

The extension marks itself Ractor-safe with `rb_ext_ractor_safe(true)`,
and the `SAFETY` comment on that block in `ext/ferro_idna/src/lib.rs`
gives the reasons from Ruby's `extension.rdoc`: idna keeps no mutable
state, the extension keeps no Ruby value in a static besides magnus's
class lookups, and its one wrapped type holds a `Copy` value that nothing
changes.

`Init_` resolves magnus's lazy class lookup for the one wrapped type,
`Native::AsciiDenyList`, on the main Ractor. The gem's Ruby makes the three
deny list constants while it loads, which resolves the lookup too, so no
Ractor that starts after `require` could race for it; the line holds for a
Ractor that starts while `require` is still running, and for a gem that
loads the extension alone
([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ractors", has the hang that
Ractors racing for a lookup caused there). `test_class_lookups.rb` loads
the extension alone and fails if the first deny list it wraps looks a
class up.

Every value of idna's that the gem holds is frozen when made, and
shareable: deny lists, `Uts46` instances, enum values, `Config`, and
`Idna`. So another Ractor receives the object itself, and nothing has to
copy one. That matters on Ruby 4.1, which copies an unshareable typed
data object for another Ractor only through `_dump_data` and
`_load_data` (Ruby v4.1.0-preview1 `ractor.c:2484-2493`), and the gem
defines neither. A value that a later change leaves unfrozen would need
them, as the translation table's Ractor rows say. The four enums answer
`_dump` and `_load` for Marshal alone. Their constants are their only
instances and are shareable, so no copy of one exists for a Ractor to
receive, and Ruby's master, which copies a plain object field by field
and asks it for no hook, never has one to copy. What a call answers is
the caller's own and not frozen: its Strings, the `Errors` in a
`to_unicode` pair, and the exceptions it raises, which are plain Ruby
objects that Ruby copies for another Ractor.

On Windows, the Ractor tests run in a child Ruby, because Ruby 4.0.9's
Windows scheduler can hang when a Ractor starts a garbage collection
while the main Ractor has another thread asleep and its main thread
waits in `Ractor#value`. [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor
barrier on Windows", traces the bug through Ruby's source, and the gem's
README describes it for users.

## Conformance data

The tests port idna's tests: `tests/uts46.rs` and `tests/deprecated.rs`
over `IdnaTestV2.txt`, `tests/punycode.rs` over its JSON files, and
`tests/unit.rs` and `tests/unitbis.rs`. They read idna's test data from
the idna source Cargo unpacked to build the gem, at the version
`Cargo.lock` pins, so the answer key moves with the lock.

idna 1.1.0 ships `IdnaTestV2.txt` for Unicode 16.0.0 (its header), while
the ICU4X 2.4 data that Cargo locks was generated from Unicode 18.0.0
(icu_properties_data 2.4.0 `README.md:7`). Unicode 18 assigns code points
that some lines of the file expect to be disallowed (status `V7`), so
idna's conformance tests fail at this lockfile:
`tests/uts46.rs` on 7 lines, and `tests/deprecated.rs` on 17. The Ruby
port lists those lines (`RUST_FAILS_UTS46` and `RUST_FAILS_DEPRECATED`
in `test/test_uts46_conformance.rb`) and asserts that the binding fails
exactly them and no others, so it agrees with Rust on every line,
including the ones where the data moved on. When `Cargo.lock` moves idna
or its data, run idna's `tests/uts46.rs` and `tests/deprecated.rs`
against the changed lock and replace both lists with what they fail.

## Builds and dependencies

The extension depends on idna `=1.1.0` with its default features,
magnus 0.9.4 with its `bytes` feature, for `RString::to_bytes`, which
reads a String's bytes whatever its encoding (magnus 0.9.4
`src/r_string.rs:1327-1332`), and rb-sys 0.9.130. It depends on nothing
else.

The gem carries magnus 0.9.4 in `vendor/magnus_idna`, patched to pass and read
Ruby 4.1's lengths at their width on Windows, and `extconf.rb` keeps
rb_sys's Makefile from passing, on Windows, environment variables whose
names differ only in case. Every Ferro gem carries the same change, for
the reasons in [`repository.md`](../../../../docs/contributors/design/repository.md), "Builds", and the
comments in `Cargo.toml` and `extconf.rb` say when each goes.

With the workspace's release profile, Cargo keeps symbols and leaves
out debug information, so a backtrace from an installed gem lists the
names of Ferro's and idna's functions.

## What the gem does not bind

The gem binds every public item of idna 1.1.0, the deprecated API
included, and defers nothing. idna has no `#[doc(hidden)]` item and no
`#[cfg(target_os)]` item, so the gem has no platform signature file.

These items have no Ruby counterpart, because Ruby has nothing for them
to mean:

| idna 1.1.0 | Citation | Why |
|---|---|---|
| `From<Errors> for Result<(), Errors>` | `src/lib.rs:68-72` | a conversion into `Result`, which Ruby expresses by raising |
| `Error` for `Errors`, from `std` or from `core` | `src/lib.rs:74-78` | translated: `Errors < StandardError` |
| `From<fmt::Error>` and `From<PunycodeEncodeError>` for `ProcessingError` | `src/uts46.rs:435-447` | conversions idna applies inside `process`; Ruby code never holds either source type |
| `Send` and `Sync` on every type | auto traits | translated: the extension is Ractor-safe and every value is shareable |

idna's crate-private items (`to_ascii_from_cow`, `map_transitional`,
`Decoder`, `PunycodeCaller`, `PunycodeEncodeError`, `AlreadyAsciiLabel`,
the masks) are not part of its public API.

### The Unicode back end

idna reads Unicode's data through idna_adapter, and a Rust application
chooses idna's Unicode back end by pinning a release line of idna_adapter
in its own `Cargo.lock`: 1.2.x for ICU4X, 1.1.x for unicode-rs, 1.0.x for
none (idna 1.1.0 `README.md:31-33`; idna_adapter 1.2.2 `README.md:5-7`).
idna has no Cargo feature for the choice, since Cargo has no features
that exclude one another across a build. The release a build uses is a dependency's
version, not a Cargo feature, so the translation table's row for a Cargo
feature does not reach it, and the gem does not offer it at install. The
gem builds `--locked` against the latest idna_adapter release, 1.2.2,
whose back end is ICU4X, and moves with each new one as it does with
idna. The RDoc says so once, under "The idna crate".

### Cargo features

idna has three features (`Cargo.toml`, `[features]`), and the gem builds
all three in and offers none.

- `compiled_data` is a default, and idna does not compile without it
  (`src/lib.rs:48-49`).
- `std` is a default, and turns on `alloc`. It only chooses which `Error`
  trait `Errors` implements (`src/lib.rs:74-78`), which Ruby cannot see.
- `alloc` is off by default; `std` turns it on, and idna does not
  compile without it (`src/lib.rs:42-43`).
