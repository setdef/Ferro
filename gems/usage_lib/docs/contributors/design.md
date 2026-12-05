<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-usage_lib

ferro-usage_lib binds usage-lib, the library behind usage
(https://usage.jdx.dev): it reads a usage spec, the KDL that describes a
program's commands, flags, and arguments, parses a command line by that
spec, renders the program's help, man page, and Markdown reference, and
generates completions and clients. This document explains the gem to the
people who change it: how its Ruby and Rust halves divide the work, why
each translation from Rust is the one it is, where the traps are, and
what the gem leaves unbound. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md); this document records how
ferro-usage_lib applies them and the cases they leave to the gem.

usage generates parsers for Go and clients for TypeScript and Python,
and nothing for Ruby. A Ruby program that describes its command line in
a spec, and must accept exactly what the spec's generated reference
says, needs usage-lib's parser. Issue #3 holds that request and where
the gem has to run.

## Sources

The gem binds usage-lib 7.5.0, the latest release. To read it, run
`cargo metadata --format-version 1` in `gems/usage_lib` and open the
directory of usage-lib's `manifest_path`; `Cargo.lock` pins it, with
tera 2.4.0, which renders the help and Markdown templates, and
usage-argv 7.5.0. magnus 0.9.4, from the gem's
`vendor/magnus_usage_lib`, and rb-sys 0.9.130 are the versions every
Ferro gem locks.

Citations are `file:line` under `src/` in usage-lib 7.5.0 unless they
name another crate. usage-lib is `MIT`, "Copyright (c) 2025 Jeff Dickey"
(the `LICENSE` in its repository; the package ships none), so the gem's
code is too, and prose or code taken from usage-lib sits between SPDX
snippet comments with that line. The package's `NOTICE.md` says that
`src/kdl/` is a trimmed copy of kdl-rs 6.7.1, that `src/miette.rs` is
modeled on miette 7.6.0 and holds none of its code, and that
`src/case.rs` and `src/shell_words.rs` adapt heck 0.5.0 and shell-words
1.1.1. usage-lib takes that code under Apache-2.0, whose text it ships
as `third-party/LICENSE-APACHE-2.0` ("Precompiled gems").

## Names

usage-lib's package name differs from its library name: its
`Cargo.toml` has `[lib] name = "usage"`, and Rust code writes
`use usage::...`. The gem takes its name from the package, as the
translation table's row for such a crate has it: the gem is
`ferro-usage_lib`, its folder, rake tasks, and commit scope are
`usage_lib`, its tags `ferro-usage_lib/vX.Y.Z`, its require path
`ferro/usage_lib`, its module `Ferro::UsageLib`, its native crate
`ext/ferro_usage_lib`, and its extension
`lib/ferro/usage_lib/ferro_usage_lib`. The doc comments, the README, and
this document call the library "usage-lib", and keep "usage" for the
project, its command-line program, and its spec format.

A gem named after the library, `ferro-usage`, would be the gem of
crates.io's `usage`, an unrelated crate. Were Ferro to bind that crate,
both gems would define `Ferro::Usage` and could not load together, as a
Rust program cannot name both `usage` crates without renaming one in its
`Cargo.toml`.

The gem was `ferro-usage-lib`, with `require "ferro/usage"` and the
module `Ferro::Usage`, in `gems/usage-lib`, through its 0.5.0 release,
and those releases keep their tags under that name
(`ferro-usage-lib/v0.5.0`).

## How the halves divide the work

Ruby holds the public API: every class, constant, RDoc, and RBS
signature. The extension defines one private module,
`Ferro::UsageLib::Native`, holding a function per usage-lib call, and
the wrapped types that hold usage-lib's values (the spec model, the
builders, the parse output, and the renderers). The readers and writers
of the wrapped types are defined natively, beside the conversions they
are, and documented on their attribute declarations in `sig/`.

A private Ruby module, `Arguments`, converts what every method takes
before the native layer sees it: text to UTF-8 ("Text and paths"), a
path through `File.path`, an environment as a Hash of Strings, a `char`
as a one-character String, a `usize` with magnus's `RangeError` texts.

A native call that can fail answers `[:ok, value]` or
`[:error, path, message, debug, fields]`. Ruby raises the class at
`path` under `Ferro::UsageLib`, built from usage-lib's `Display` and
`Debug` texts and the variant's fields
(`ext/ferro_usage_lib/src/failure.rs`,
`lib/ferro/usage_lib/internal/arguments.rb`). So every exception is made
in Ruby, where its class is defined, and the native layer never needs a
Ruby class to build one.

## Module paths

Each Rust module is a Ruby module of the same name, and an item
usage-lib's root re-exports (`src/lib.rs:5-28`) is the same class at
both paths: `Ferro::UsageLib::SpecFlag` is
`Ferro::UsageLib::Spec::Flag::SpecFlag`, and `Ferro::UsageLib::Parser`
is `Ferro::UsageLib::Parse::Parser`, and `Ferro::UsageLib::SpecUse` is
`Ferro::UsageLib::Spec::Flagset::SpecUse`; the class is named for the
root's path, as every re-exported class is. Three pairs of Rust names
fall on one Ruby name, which the translation table does not cover:

- The module `usage::spec` and the type `usage::Spec` are both `Spec`.
  Ruby has one constant, so the class `Spec` holds the module's items
  too. `Spec::Cmd::SpecExample` exists only at that path, as in Rust.
- The module `usage::error` is `Error`, the name every Ferro gem gives
  the base class a caught panic raises (the error rule). So
  `Ferro::UsageLib::Error < StandardError` is that class and holds the
  module's items, `Error::UsageErr` and `Error::EnumParseError`.
  usage-lib's error types are not its subclasses: a caller rescues them
  by name, and rescuing `Error` catches panics alone.
- The function `usage::parse` and the module `usage::parse` are
  `Ferro::UsageLib.parse` and `Ferro::UsageLib::Parse`, which Ruby keeps
  apart.

## The spec model

Most of the spec model is `#[non_exhaustive]` (`Spec`, `SpecFlag`,
`SpecArg`, and most of the rest), and `SpecCommand`, which is not, has
two `pub(crate)` fields, `uses` and `subcommand_lookup`
(`src/spec/cmd.rs:65`, `:247`). So no code outside usage-lib can write
one as a struct literal, not even with `..Default::default()`: Rust code
gets one from a parse, `Default`, a constructor, or a builder, then
changes its fields in place. usage-lib takes the values back
(`Parser::new`, `render_help`, `merge`), so each type is a class whose
object wraps the native value, as the translation table's row for such a
struct has it, and hands it back with no conversion. A `Data.define`
would drop the private state and add a constructor from the fields,
`with`, and `to_h`, which Rust code outside usage-lib cannot write.

### Owned values

Rust code changes a spec through a place:

```rust
let mut spec = Spec::from_str(text)?;
spec.cmd.help = Some("Builds the project".into());
```

A Ruby method call cannot name a place. `spec.cmd` is a call that
answers an object, and whatever a writer does to that object, `spec`
keeps the value it holds unless that object is the storage inside
`spec`. So each object owns its Rust value, as a Rust binding owns one,
and a caller changes a nested value by copying it, changing the copy,
and writing it back:

```ruby
cmd = spec.cmd.dup
cmd.help = "Builds the project"
spec.cmd = cmd
```

What a Ruby caller sees that a Rust caller would not:

- A reader answers a frozen copy, deeply: a nested object, an Array, a
  Hash, and each String in them. A Rust `&` borrow can be read and not
  written through, and a Ruby copy that could be written would lose the
  write without a word, so `spec.cmd.help = "x"` raises `FrozenError`.
  The copy is a snapshot: a later write to the parent does not change a
  copy read before it, where Rust would not let the two exist at once.
- A writer stores a copy of its argument. Rust's assignment moves the
  value in, so Rust code never sees whether the spec and the old binding
  share it. Ruby keeps the caller's object usable, so the spec takes a
  copy, and a later change to the caller's object leaves the spec as it
  was.
- An object a parse, a constructor, `Default`, or a builder answers is
  the caller's own and not frozen, as every value a Rust function
  returns is its caller's to change. `freeze` makes one shareable.
- `dup` and `clone` copy the value as usage-lib's `Clone` does: `dup`
  answers an unfrozen copy, and `clone` one frozen as its original is. A
  type usage-lib does not make `Clone` (`ParseOutput`, `Parser`) raises
  `TypeError` for either.
- A writer on a frozen object raises `FrozenError`, as on any frozen
  object.

Three other designs were weighed. Frozen values with `with` invent a
method usage-lib lacks: a non-exhaustive struct cannot be updated
functionally outside its crate. Views that write through to their parent
need a proxy for every `Array` and `Hash` method that changes its
receiver, and a view that outlives `spec.cmd = other` writes to a value
the spec no longer holds, a case Rust's borrow checker refuses and Ruby
would have to invent an answer for. A tree of Ruby objects whose readers
answer the same child each time lets two parents hold one child, an
aliasing Rust's moves and clones never allow, and usage-lib's `&mut`
methods (`restamp`, `merge`) would change the Rust tree under every Ruby
child. Owned values add no method usage-lib lacks, nothing aliases, and
usage-lib's `&mut self` methods change the receiver with no copying
back.

### How an object holds its value

The native layer holds each value as `Mutex<Option<Arc<T>>>`
(`ext/ferro_usage_lib/src/held.rs`). A reader takes the `Arc` and converts
the field with the lock released. A writer changes the value in place
when nothing else holds its `Arc`, and copies it first otherwise
(`Arc::make_mut`), so `dup` costs a pointer until one side is written. A
parse that runs without the GVL holds a clone of the `Arc`, so a writer
on another thread never waits for it and never changes the value under
it.
The lock is held only to clone or replace the pointer, and no code
panics while holding it.

The classes have allocators, because Ruby allocates the object it then
copies into, through `initialize_copy` or a Ractor's `_load_data`. An
object allocated but not yet given a value raises `TypeError`
(`uninitialized Ferro::UsageLib::SpecFlag`), as `Time.allocate.year`
does. `allocate` is private, and so is `new` where usage-lib has no
`new` ("Default, new, and constructors").

### Readers and writers

A reader converts what Rust's field holds: a String for `String`, `nil`
for `None`, an Array for a `Vec`, a Hash for an `IndexMap` in its order
or a `BTreeMap` sorted as Rust sorts it, a one-character String for a
`char`, an Integer for `usize` and `i64`, `true` or `false` for a
`bool`, an object of the gem's classes for a nested struct, and a
constant for a fieldless enum. A writer converts the other way. A wrong
type raises `TypeError` in Ruby's words, an Integer outside the Rust
type's range raises `RangeError` in magnus's, and a String that is not
one character raises `TypeError`, as magnus converts a `char`.

The native crate depends on indexmap 2.14.2, the version usage-lib
already locks, so it adds no crate to the build: usage-lib keys
subcommands, completers, views, and parse values by `IndexMap` without
re-exporting it, and a writer builds one.

### Default, new, and constructors

Every type with `Default` answers `Klass.default`, a value of the
caller's own, including the `Data` classes `SpecChoice` and
`SpecChoiceAlias` and the three builders. `new` exists only where
usage-lib has a `new` (`SpecExample.new(code)`, `SpecOutput.new(name)`,
`SpecConfig.new(props)`, and the rest); elsewhere it is private, so
`SpecFlag.new` raises `NoMethodError` and `Spec.default` is how Ruby
writes `Spec::default()`. A type with neither, such as `SpecUse`, comes
only from a spec, and a caller copies it.

### Constructors on a subclass

A class method that makes a value answers an instance of its receiver
(`docs/contributors/design/translation.md`, the rows for a class method on a
subclass). For the classes that hold a usage-lib value, the native layer takes
the receiver and wraps the value into it (`wrap_as`, through
`model::owned_as`), and the Ruby methods that call it pass `self`. A receiver
that is not the wrapped class or a subclass of it raises `TypeError`, since
`wrap_as` does not check.

The copies a reader answers are a different case. `spec.cmd` answers a frozen
copy of the crate's type whatever class `spec` has, as the table's row for a
method that derives a value from an instance has it.

`SpecFlag.builder` on a subclass answers a `SpecFlagBuilder` that keeps the
subclass in an instance variable whose name has no `@` (`built`), so no Ruby
code can read or set it, `inspect` does not show it, and a caller's own
`@built` is another variable. Its `build` answers an instance of the
subclass, and `dup` carries the variable. The builder classes' `new` and
`default` answer an instance of their receiver, as the other constructors do.

A fieldless enum has no value to make, so `Sub.default` and `Sub.from_str`
answer the parent's constants, which `ErrorVariant` and `FieldlessEnum` find
through the class that declared them. The native layer identifies each variant by
that class's name, which a subclass does not have, so an error variant's `new`
on a subclass reads the fields and Rust text from the declaring class
(`ErrorVariant.variant_class`).

### Comparison

A type usage-lib compares answers `==`, and one it hashes `eql?` and
`hash`, by usage-lib's impls; one it does not keeps Ruby's identity.
`SpecFlag` and `SpecArg` compare and hash by `name` alone
(`src/spec/flag.rs:1649-1659`, `src/spec/arg.rs:1172-1182`), so a flag
read from a command equals the same flag a parse handed out.

The translation table's equality rows govern the rest, checked here
against usage-lib 7.5.0's derives, every `Data.define` class and every
`==`, `eql?`, or `hash` in `lib/` included. usage-lib derives `Hash`
only for `SpecFlag` and `SpecArg`, by hand. The `Data` classes
`SpecAdmonition`, `SpecChoice`, `SpecChoiceAlias`, `SpecRequiresIf`,
`SpecDefaultIf`, `SpecRequiredIfEq`, `Warning`,
`ValueOrigin::DefaultIf`, and `Selector`'s `Value` and `Present` derive
`PartialEq` and `Eq` and no `Hash`, so they keep `Data`'s `==` and
include `Model::HashByIdentity`, which gives `eql?` and `hash` back to
Ruby's identity. `ValueOrigin::Env`, `SpecConfigValue`, `SpecConfigType`
and its `Base::Custom`, `SourceOffset`, and `SourceSpan` derive
`PartialEq` and no `Hash`, so each defines `==` alone
(`Model::Positional` for the config types). `ParseValue`, the
`Parse::TokenRole` variants (`src/parse.rs:317`), `GoOptions`,
`CompleteOptions`, `SdkOptions`, `SdkFile`, and `SdkOutput` derive no
`PartialEq`, so the `Data` classes include `Model::ByIdentity` and
`ParseValue` defines nothing. The native classes of `SpecConfig` and the
other config structs, `SpecUnknownEnv`, and `SpecEnv`, define `==` through
the derive, and the error classes keep `Exception#==`.

### A field and a method of one name

Rust keeps fields and methods apart, and Ruby has one name for both.
Two shapes of the clash occur.

`SpecCommand`, `SpecFlag`, `SpecArg`, and `SpecClause` each have a
public field `usage` and a public method `usage()`, both taking no
argument (`src/spec/cmd.rs:48`, `:818`; `src/spec/flag.rs:120`, `:924`;
`src/spec/arg.rs:74`, `:538`; `src/spec/clause.rs:21`, `:108`). The
field keeps `usage` and `usage=` on the instance, as every field has a
reader and a writer. The method is a class method that takes the
receiver, `SpecFlag.usage(flag)`, as Rust code calls it fully qualified,
`SpecFlag::usage(&flag)`; the translation table has a row for this case.
usage-lib writes the field from the method when it reads a spec
(`src/spec/mod.rs:1273-1280`), so the two agree on a spec read from KDL
until a writer sets the field, or the spec gives a `usage` of its own.
`SpecGroup` and `SpecMount` have the method alone
(`src/spec/group.rs:129`, `src/spec/mount.rs:76`), which is their
instance method `usage`.

`SpecChoices` has the same pair twice: the field `run` and the method
`run()` (`src/spec/choices.rs:36`, `:105`), and, with
`unstable_choices_env`, the field `env` and the method `env()` (`:26-28`,
`:86-90`). The field keeps the name on the instance, and the method is
`SpecChoices.run(choices)`, or `SpecChoices.env(choices)` in the build
with the field. Without `unstable_choices_env` there is no field `env`, so
the method is `SpecChoices#env`, which answers `nil`, with no class method
beside it.

A builder method and a field of one name: `SpecExample` has fields
`header`, `help`, and `lang` and builder methods of those names, and
`SpecComplete` (`run`, `delegate`, `descriptions`), `SpecOutput`
(`framing`, `media_type`, `help`, `schema`), `SpecUnknownEnv` (`allow`),
`SpecEnv` (`help`, `help_long`, `default_note`, `deprecated`, `hide`),
`SpecConfigProp` (`env`, `help`), and `SpecGroup` (`required`,
`multiple`) do the same. Where the builder takes an argument, one Ruby
method serves both by arity, as the translation table's row has it: no
argument reads the field, and one argument is the builder, which changes
the receiver and answers it. `SpecGroup::required` and `multiple` take
no argument in Rust either, so the field wins, and the builder's whole
effect is the writer, `group.required = true`; their RDoc says so.

### Methods that change a spec

`restamp`, `merge(other)`, and `resolve_mount_outputs(outputs)` change
the receiver and answer `nil`, as Rust's `&mut self` methods do. `merge`
keeps usage-lib's name and meaning, which differ from `Hash#merge`'s,
and its RDoc says so. Each runs on a copy of the spec under
`catch_unwind` and stores the copy only if usage-lib returned, so a
panic leaves the spec as it was. `From<SpecCommand> for Spec`
(`src/spec/mod.rs:1696-1712`) is `Spec.from(cmd)`, as `SpecArg.from` is
`From<&str>`, which checks nothing where `SpecArg.from_str` raises.

### The deprecated parse_spec

`Spec::parse_spec` is `#[deprecated]` with no note
(`src/spec/mod.rs:372-375`), and the gem binds it as `Spec.parse_spec`,
as the translation table binds a deprecated item. Each call warns
through `Kernel#warn` in the `:deprecated` category, which Ruby prints
only when `Warning[:deprecated]` is on, as Ruby's deprecated methods
warn. It is usage-lib's only deprecated item.

### The config tree

`Spec#config` and the types of `spec::config` and `spec::config_type`
bind as the rest of the model. `SpecConfig`, `SpecConfigSource`,
`SpecConfigFile`, `SpecConfigChoice`, and `SpecConfigProp` are classes
with readers and writers. `SpecConfigFileScope`, `SpecConfigMerge`, and
`SpecConfigScope` are fieldless enums with `to_s` and `.from_str`.
`SpecConfigValue`'s tuple variants are positional classes with
`display`, and `.from` stands for its five `From` impls, chosen by the
Ruby class of the value. `Base` and `SpecConfigType` are enums whose
unit variants are constants and whose tuple variants are positional
classes; `SpecConfigType.from_str` raises `Error::UsageErr::InvalidInput`
as Rust's does, and `Base.from(name)` is `From<&str>`, which keeps an
unknown name as `Custom` rather than refusing it. A `Box<SpecConfigType>`
is the inner value, since Ruby has no box.

### Structs Rust code can build

An exhaustive struct with public fields is a `Data.define`, as the
translation table has it: `Warning`, `SpecAdmonition`,
`SpecRequiredIfEq`, `SpecChoice`, `SpecChoiceAlias`, `SpecRequiresIf`,
`SpecDefaultIf`, and `Selector`'s variants, and the renderers' options
("Renderers and generators"). Where a method takes one back, such as
`Warning#render`, the native layer rebuilds the Rust value from its
members, and `debug` formats usage-lib's derived `Debug` text from them.

### Enums

A fieldless enum is a class whose frozen constants are its variants,
with `new` private and `dup` and `clone` answering the constant, as for
a `Copy` type. Where usage-lib's `impl_string_enum!` gives `Display` and
`FromStr` (`src/enum_value.rs:7-33`), `to_s` gives usage-lib's word and
`.from_str` reads it, raising `Error::EnumParseError` with usage-lib's
message. `SpecCommandEffect` and `Framing` derive `Ord`
(`src/spec/output.rs:79-81`), so their variants are `Comparable` in
Rust's order.

`TokenRole`, `ValueOrigin`, and `ParseValue` are modules that each of
their variants includes: a unit variant is a frozen constant, a struct
variant a `Data.define` with usage-lib's field names, and a tuple
variant a class with positional fields (`deconstruct`, `to_a`), as the
table's tuple-variant row has it. A struct variant's `Data` answers
`deconstruct_keys` with usage-lib's field names, as the table's row for
a variant's named fields has it, which covers `TokenRole`'s,
`ValueOrigin`'s `DefaultIf`, and `Selector`'s variants; `UsageErr`'s
own, which are classes, define it ("Errors").

`ValueOrigin` and `TokenRole` are `#[non_exhaustive]`
(`src/parse.rs:282-284`, `:315-317`), so a variant a later usage-lib
adds is a value of the module that is none of the bound variants, whose
`debug` is usage-lib's text for it, as `UsageErr`'s falls back to its
base class. The module cannot be instantiated, so the value is of a
class private to the gem, `Unrecognized`, whose `name` is the first word
of that text and which compares equal to another of the same text.
usage-lib 7.5.0 has no such variant, so no Ruby call reaches it, and its
test builds the class directly. The native layer's other conversions of
`ParseValue` and `WarningKind` need no such class: `ParseValue` is
exhaustive, and `WarningKind`'s fallback is its own `Other`.

## Builders

`SpecFlagBuilder`, `SpecArgBuilder`, and `SpecCommandBuilder`
(`src/spec/builder.rs`) are owning builders: each method takes
`mut self` and answers `Self`. The Ruby method changes the builder and
answers it, as the translation table's owning-builder row has it, so a
chain reads as Rust's. `build` takes `self`, so afterwards the builder
raises `IOError`, as a used `Parser` does, unless it is frozen. A frozen
builder is not used up, as the consumed-value row has it, and `build` on
one answers a new value each time from a copy of the usage-lib builder;
its setters raise `FrozenError`. A builder built before it was frozen
stays used up. The copy is made under the lock the builder's slot has,
so Ractors that build from one shared builder at once never find it
empty, as they would between taking the usage-lib builder out and
putting it back. The builders are `Clone` and `Default`, so `dup` copies
one and `.default` answers an empty one, and an unfrozen builder reaches
another Ractor as a copy, through the same hooks as the model
("Ractors"). A method that takes `impl IntoIterator` (`shorts`, `longs`,
`aliases`) takes an Array. `require` and `alias` keep usage-lib's names,
and a caller calls them with a receiver, as Ruby requires for a keyword
or a private `Kernel` method's name.

## The macros

usage-lib's seven macros (`src/macros.rs:52-377`) are module functions
named for them, as the translation table's macro row has it:
`Ferro::UsageLib.spec_flag`, `spec_arg`, `spec_cmd`, `defaults`,
`shorts`, `longs`, and `aliases`. Each takes the macro's string literals
as Strings and its `key = value` pairs as keywords, and answers what the
macro expands to, through the builders the gem binds
(`lib/ferro/usage_lib/internal/macros.rb`).

- `spec_flag!("--output" => "<file>")` writes the flag's argument after
  `=>`. Ruby reads `"--output" => "<file>"` as a keyword, so the argument
  is the `arg:` keyword, and the RDoc shows the Hash form as a wrong
  example: it gives no flag, and raises `ArgumentError`
  (`wrong number of arguments (given 0, expected 1..2)`).
- A key the macro has no arm for raises `ArgumentError`
  (`unknown keyword: :global`), where rustc refuses it at compile time.
  A value of the wrong type raises the `TypeError` the builder method
  raises.
- `arg:` text that does not parse raises the `Error::UsageErr` that the
  parse returns, as the `Result` row translates it, where the macro
  panics on `.expect("invalid arg format")`.
- `defaults` takes `to_s` of each value, as the macro takes
  `to_string`. `shorts` takes one-character Strings, and any other raises
  `TypeError` (`"ab" is not one character, as a char is`), the text the
  builders give a `char`. `longs` and `aliases` take Strings only, since
  a literal is one. Each answers a new Array.

`spec_flag!`'s two-literal form computes each name with an expression
that can panic: `$short.chars().nth(1).expect("short flag must be -X
format")` and `&$long[2..]` (`src/macros.rs:57-58`). The extension
evaluates each as Rust does (`ext/ferro_usage_lib/src/macros.rs`), and
refuses an input on which it would panic with `ArgumentError` and the
panic's text, as the error rule has it: a short flag of one character,
a long flag shorter than two bytes, and a long flag whose second byte is
inside a character. The slice's panic text comes from Rust's standard
library (`library/core/src/str/mod.rs`, `slice_error_fail_rt`) and can
change with the toolchain, so a Rust test drives each real expression
over a table of inputs and compares its panic with the refusal; a
toolchain that rewords the panic fails that test, and the refusal's text
is changed to match.

The macros' `__spec_flag_attr!`, `__spec_arg_attr!`, and
`__spec_cmd_attr!` helpers are `#[doc(hidden)]` (`src/macros.rs:129`,
`:207`, `:279`) and stay unbound ("What the gem does not bind").

`miette!` and `bail!` (`src/miette.rs:286-303`), which usage-lib's
`miette` module re-exports, are module functions by the same row.
`miette!(...)` expands to `Error::msg(format!(...))`, so
`Miette.miette(message)` answers `Miette::Error.msg(message)`, and
`Miette.bail(message)` raises it, as `bail!` returns it in an `Err`. The
macros take `format!`'s arguments, and Ruby code builds the text with
string interpolation, so each function takes the finished message as a
String.

`bail_parse!` (`src/error.rs:248-262`) is `#[macro_export]` and not
hidden, so it is bound by the same row, as `Ferro::UsageLib.bail_parse`.
It expands to `$ctx.build_err(msg, span)` over a `SourceSpan` made from
`$span.offset()` and `$span.len()`, and `$ctx` is any expression, so a
caller whose type has a `build_err` method of that shape compiles it;
only usage-lib's own `ParsingContext` is private
(`src/spec/context.rs:30`), and the rest of the expansion uses public
items. The function takes the context, any object that answers `offset`
and `len` for the span, and the finished message, calls `build_err` with
the message and a `Miette::SourceSpan`, and raises what it answers, as
the macro returns it in an `Err`.

## Parsing

### Parser

Rust's `Parser<'a>` borrows its spec (`src/parse.rs:732-751`), so the
spec cannot change before the parse. The Ruby `Parser` holds a frozen
copy of the spec, taken at `new`, so a later change to the caller's
spec leaves the parse as it was. `with_env`, `with_mount_outputs`, and
`without_running_commands` set an option and answer the parser, as
Rust's answer `Self`. `parse`, `explain`, and `explain_refused` take
`self`, so each uses the parser up: the native call builds the Rust
parser from the spec and the options, runs it, and drops it, and any
later call on that parser raises `IOError`, as a closed IO does.
`Parser` is not `Clone`, so `dup` and `clone` raise `TypeError`: a copy
would let one parser read two lines. `input` is an Array of
Strings, `argv[0]` first, as Rust's `&[String]`.

A frozen parser is not used up, as the consumed-value row has it. The
native call already builds the Rust parser anew from the spec and the
options each time, so a frozen parser has nothing to lose, and Ruby sets
the mark that records a use only on an unfrozen one, since a frozen
object cannot record it. Its setters still raise `FrozenError`, since
they change it. A parser that read a line before it was frozen stays
used up, and raises `IOError`. `Ractor.make_shareable` makes a parser
every Ractor can use as the one object.

`Ferro::UsageLib.parse(spec, input)` is `Parser.new(spec).parse(input)`,
as Rust's is, and `Parse.parse_partial` and
`Parse.parse_partial_for_completion` take the spec as Rust's do.

### ParseOutput

`ParseOutput` is the caller's own, with a writer per field, as the
model's objects are. usage-lib does not make it `Clone`, so `dup` and
`clone` raise `TypeError`, and another Ractor takes one only frozen.

Rust's output keys `flags` and `args` by `Arc<SpecFlag>` and
`Arc<SpecArg>`, and `is_mounted_flag` compares a flag by its `Arc`'s
address (`src/parse.rs:469-473`). A `SpecFlag` the output hands out
holds that same `Arc` (`Held::shared`), and is frozen, so no writer
replaces it, and `is_mounted_flag` answers as Rust's does for a flag the
parse gave, and `false` for an equal flag read from a `SpecCommand`.
`flags` and `args` are Hashes whose keys compare by name, as Rust's
`IndexMap` does through `SpecFlag`'s `Hash` and `Eq`.

### ParseValue

A `ParseValue` is frozen, and `try_as_bool` and the rest do not consume
it, where Rust's take `self`: a frozen value cannot record that it was
used up, as the translation table's consumed-value row has it. Each
`_ref` form is the same method, since Ruby has no borrow. The `_mut`
forms (`try_as_bool_mut` and the rest, `src/parse.rs:548-614`) are
impossible ("What the gem does not bind"). A caller changes a parse's
value by writing a new `ParseValue` into the output, through
`ParseOutput#flags=` and the other writers.

## Errors

### UsageErr

`UsageErr` (`src/error.rs:10-169`) is `Error::UsageErr < StandardError`
with a subclass per variant, whose message is usage-lib's `Display` text
and whose `debug` is its `Debug` text, as the translation table has it.
A struct variant has a reader per field and takes its fields as keywords
and answers them by usage-lib's names from `deconstruct_keys`, as Rust's
`MissingGroup { group, members }` pattern gives them, and has no
`deconstruct`; a tuple variant has positional fields (`deconstruct`,
`to_a`) and takes them in order. Built either way, an error carries
usage-lib's message for its fields, so `in MissingArg[name]` reads as
Rust's pattern does.

A field holding another crate's value becomes Ruby's where Ruby has one:
an `io::Error` is the `SystemCallError` of its OS code, or `IOError`
when it has none; a `PathBuf` is a String; a `FromUtf8Error` is its
bytes, a binary String, from which Rust's `String::from_utf8` makes it
again; `FileError`'s `PathBuf` is a String of the bytes the operating
system has, in the filesystem's encoding, as the String `Dir` gives for
that name, so a name that is not UTF-8 keeps its bytes ("Text and
paths"); a `SourceSpan` and a `NamedSource` are the gem's `Miette`
classes. tera's error and the hidden `kdl` module's `KdlError` have no
Ruby class, so those fields read as `nil`, and the message carries
usage-lib's text: for a spec that is not KDL,
`Failed to parse KDL document: ` and the first problem the parser found.

`UsageErr` is `#[non_exhaustive]`, so a variant a later usage-lib adds
raises `Error::UsageErr` itself until the gem binds it. An error that
Ruby code built crosses back to the native layer as its class path and
fields, and the native layer rebuilds the Rust value to give `debug`;
for one whose fields hold no Rust value, such as a `KdlError`, `debug`
raises `TypeError`.

### Miette::Error

Rust's `Parser::parse` answers `usage::miette::Error`, a box around any
error, and folds every mistake but one that stops the parse into one
message (`src/parse.rs:784-797`). So `Parser#parse` raises
`Miette::Error`, not `UsageErr`. Its message is usage-lib's text, and
`downcast_ref(klass)` answers the error it holds when that is a `klass`,
as Rust's does: the `UsageErr` the parse stopped at, or the
`MietteError` holding the folded message, such as
`Missing required arg: <run>`. A caller that needs each mistake apart
uses `explain`, whose `errors` is an Array of `UsageErr` exceptions, as
Rust's `Vec<UsageErr>`. `Miette::Report` is the same class, as Rust's
type alias is.

`Miette::Error.new(error)` wraps any exception, as Rust's `new` wraps any
`std::error::Error`: its message is the exception's, and `downcast_ref`
answers the exception for a class it is an instance of.
`Miette::Error.msg(text)` wraps a `MietteError`, and
`Miette::Error.from(usage_err)` is `From<UsageErr>`.

Rust's `Debug` for `miette::Error` renders a `UsageErr`'s diagnostic,
with its source line and a marker, and follows the message with a
`Caused by:` line for each error in its `source` chain
(`src/miette.rs:145-164`). Ruby's counterpart of `source` is
`Exception#cause`. For one of usage-lib's errors, the native layer
rebuilds the Rust value from its fields and boxes it, so the diagnostic
is usage-lib's rendering. For any other exception, it formats an error
whose message is the exception's and whose sources are its causes'
messages. A Rust `source` chain cannot loop, and a Ruby `cause` can,
through a `cause` method that answers an exception already in the chain,
so the chain ends where it comes back. A `KdlError` or a `TeraError`
cannot be rebuilt, and usage-lib renders a `KdlError`'s diagnostic with
a `pub(crate)` method (`src/error.rs:181-206`) the native layer cannot
call from the exception alone, so `debug` of an `Error` around one
raises `TypeError`; its message and `downcast_ref` are whole.

`SourceSpan` and `SourceOffset` take what a `usize` holds: an Integer
from zero to `usize`'s largest, or anything that answers `to_int`, and
not a String, as magnus converts one.

### std's Error

usage-lib implements std's `Error` for four public types, and the gem binds
it on each, by the translation table's row for std's `Error` on a type the
crate defines: `EnumParseError` and `UsageErr`, which thiserror derives
(`src/error.rs:5-18`), and the `miette` module's `MietteError` and
`Error` (`src/miette.rs:119`, `:166`). thiserror writes only `source`, from
each `#[from]` and each `#[error(transparent)]` field, so `description` is
std's text, `description() is deprecated; use Display`, and `cause` is
`source()`. `description` is deprecated and warns as the gem's one other
deprecated item does ("The deprecated parse_spec"): `warn` with
`uplevel: 1` and `category: :deprecated`, with std's note after the name.
`cause` is Ruby's `Exception#cause` on all four, which the gem leaves
alone, so the native layer answers `description` and `source` alone.

A `UsageErr`'s source is `nil` for every variant but `Miette`, whose
`#[from] MietteError` thiserror makes the source: that answers a
`Miette::MietteError` with the message, made anew by each call, since
that class holds only a message. The other `#[from]` fields are
transparent, which forwards to their own `source`: an `io::Error` rebuilt
from an OS code or from text has none, `EnumParseError` and usage's `KdlError` have
none, and `FromUtf8Error` has none, so each answers `nil`. `FileError`'s
`io::Error` is no source, since no attribute makes it one. A
`Miette::Error` answers the source of the error it boxes
(`src/miette.rs:166-170`): the same as the boxed `UsageErr`, and, for an
exception that is none of usage's, its `cause`, since "`Miette::Error`"
already takes Ruby's `cause` chain for Rust's `source` chain: the native
layer asks a chain it builds of the exception's and its causes' messages,
and Ruby answers the exception's `cause` where the chain has a next link.

The native layer asks the crate's value (`std_error.rs`): the one it
rebuilds from the fields Ruby holds, as `debug` does (`error_std`, and
`miette_std` for a `Miette::Error`). A `UsageErr::KdlError` and a
`UsageErr::TeraError` hold a value only usage-lib makes, so the native
layer takes the answers when it raises one, with the answers of the
`Diagnostic` methods (`diagnostic::Report`, whose `description` and
`error_source` are std's: `Diagnostic` has `Error` as a supertrait), and
the exception keeps them. A report keeps the `Display` text of the error
`source` answered, since the gem has no Ruby value for one that usage-lib
alone holds. An error answered by `source` that is not a `MietteError` or
an error of that chain raises the gem's base `Error`, naming it, for the
same reason. Rust tests pin the defaults for every variant the gem can
rebuild, the `Miette` variant's source, the `miette::Error` answers, and
the report of a `KdlError`.

usage-lib's `shell_words::ParseError` and the `kdl` module's `KdlError` and
`KdlDiagnostic` also implement `Error`. They are in `#[doc(hidden)]`
modules (`src/lib.rs:34`, `:52-53`), so they are outside the crate's public
API ("Outside the public API"), and the gem binds nothing for them.
Overriding `Exception#cause` to answer `source` was weighed and lost: it
would change what every `raise` inside a `rescue` sets.

### Diagnostic

usage-lib's `miette` feature implements miette's `Diagnostic` trait for
`UsageErr` (`src/error.rs:208-244`): the eight methods miette's handlers read
to render a report (miette 7.6.0 `src/protocol.rs:20-70`). The gem builds
the feature in ("Cargo features") and binds the methods on `UsageErr`, so
every variant answers them, by the translation table's row for a trait of
another crate. It renders no report, as usage-lib renders none through
miette. What each answers:

| Method | `InvalidInput` | `InvalidFlag` | `KdlError` | `FileError` | `ShellError` | the rest |
|---|---|---|---|---|---|---|
| `code` | `nil` | `nil` | `nil` | `usage::file` | `usage::shell` | `nil` |
| `source_code` | the `NamedSource` it holds | its `input` | `nil` | `nil` | `nil` | `nil` |
| `labels` | its span, labeled with its message | its span, labeled with its reason | `nil` | `nil` | `nil` | `nil` |
| `related` | `nil` | `nil` | each diagnostic the KDL parser found | `nil` | `nil` | `nil` |
| `severity`, `help`, `url`, `diagnostic_source` | `nil` | `nil` | `nil` | `nil` | `nil` | `nil` |

The native layer calls all eight methods on the crate's value and answers
them at once (`diagnostic.rs`), so every answer is the crate's, the trait's
defaults included, and a release that changes an impl changes the gem's
answer with it. For a variant it can rebuild from the fields Ruby holds
(`failure::rebuild`, as `debug` of an error built in Ruby does), it asks when
Ruby calls the method. `KdlError` and `TeraError` hold a value only
usage-lib makes, so the native layer asks when it raises them
(`failure::reported`), and the exception keeps the answers beside its fields,
which still read `nil`. An instance with no variant, as one for a variant a
later usage-lib adds would be, has nothing to ask, and its methods raise
`TypeError`.

The answers' types follow the table's rows, as ferro-kdl's do: a boxed
`Display` (`code`) is the frozen String it writes, `labels` and `related`
an `Enumerator` over values made when the method is called, or `nil` where
Rust answers `None`, and a `LabeledSpan` a Hash `{label:, span:, primary:}`
with the span a Range of byte offsets. Two answers are not ferro-kdl's:

- **`&dyn SourceCode`** is the value Ruby has for what usage-lib hands over
  behind it: for `InvalidInput`, the `NamedSource<String>` it holds, which is
  `Miette::NamedSource`, and for `InvalidFlag`, its `input`, a String. The
  native layer reads it through the trait, as Rust code does, by asking for a
  span at offset 0 with no length and more lines after it than any text has,
  which reads every byte (miette 7.6.0 `src/source_impls.rs:8-93`). The
  contents a `NamedSource` reads report its name, and a `String`'s report
  none, which tells the two apart. ferro-kdl answers the text alone, since
  kdl's sources have no name; answering the text here would drop the name
  that `NamedSource` exists to carry.
- **`&dyn Diagnostic`**, which `related` yields, is a Hash of what the
  trait's methods answer for it, keyed by their names, with `message` for its
  `Display` text. usage-lib hands over the diagnostics of its hidden `kdl`
  module (`src/kdl/error.rs:64-118`), which the gem gives no class ("Outside
  the public API"), and Rust code reaches the value through the trait alone. A
  class would claim a name usage-lib does not document, and recovering the
  hidden type's fields to build a Hash of them would make the extension
  depend on a `#[doc(hidden)]` module. The Hash holds everything the trait
  gives, with the crate's defaults already applied: the label `here` for a
  diagnostic with none, and the `Display` text `Unexpected error` for one
  with no message. Each value is what the method of that name answers, so
  `labels` is an Enumerator and `source_code` a String, and a `&dyn Diagnostic`
  inside one is a Hash again.

Other ways lost:

- Hashes of `KdlDiagnostic`'s public fields (`input`, `span`, `message`,
  `label`, `help`, `severity`), as the table's struct row gives for a type
  with no class. The fields are reachable only through the hidden module,
  and a caller who renders a report would repeat usage-lib's defaults for
  `message` and `label`.
- A class of the gem's for the diagnostic, `Ferro::UsageLib::KdlDiagnostic`,
  which names a type usage-lib hides and that ferro-kdl's `KdlDiagnostic`
  already names for kdl.
- Answering `source_code` with the text alone, as ferro-kdl does, which
  loses the name.

### SourceCode

usage-lib's `miette` feature also implements miette's `SourceCode` for
`NamedSource<String>` (`src/miette.rs:79-98`): `read_span(span,
context_lines_before, context_lines_after)` reads a span of the text through
miette's impl for `String` (miette 7.6.0 `src/source_impls.rs:8-93`) and
answers `Box<dyn SpanContents>` with the source's name added, or
`MietteError`. The gem binds it as `Miette::NamedSource#read_span`, by the
translation table's row for a trait of another crate. It is the call
"Diagnostic" makes natively to read `source_code`, now open to Ruby code.

- **The span** is miette's `SourceSpan`, a parameter of type `&SourceSpan`,
  which usage-lib does not re-export. The gem takes what ferro-kdl takes for
  its `impl Into<SourceSpan>` parameters: an Integer (an offset, no length), an
  Array of an offset and a length, or a Range, in bytes, and passes the native
  layer the numbers and which of miette's three conversions makes the span
  (`Arguments.span`; miette 7.6.0 `src/protocol.rs:585-640`). A Range alone
  would be the row's value for a span of bytes, and is what `labels` answers,
  but no Range holds the span `(usize::MAX, 5)`, which a Rust caller can write:
  the Array keeps every `SourceSpan` reachable. The gem's own
  `Miette::SourceSpan` is usage-lib's type, not miette's, which has no
  conversion into it, so it is a `TypeError`, as a Rust caller converts with
  `(span.offset(), span.len())`. Two options lost: accepting
  `Miette::SourceSpan` as well, which would add a conversion usage-lib lacks, and
  taking a Range only, which cannot name every span. A caller who holds an
  `Error::UsageErr` writes `[span.offset, span.len]`, or reads the Range
  `labels` answers.
- **The counts of lines** are `usize`, read as `Arguments.usize` reads one
  (`RangeError` outside `0` to `2**64 - 1`).
- **The answer** is a Hash keyed by the seven methods of `SpanContents`
  (miette 7.6.0 `src/protocol.rs:426-452`), each asked of the crate's value
  as `Diagnostic`'s answers are: `data`, `span`, `name`, `line`, `column`,
  `line_count`, and `language`. `span` is a Range of byte offsets, as `labels`
  answers one. `language` is `nil`, since `MietteSpanContents::new_named`
  sets none. `name` is a frozen String, and always present for a
  `NamedSource`.
- **`data` is a binary String**, the translation table's row for `&[u8]`. The
  source is UTF-8, but the span counts bytes and the data can begin or end
  inside a character (`"é"` read at `(1, 1)` is the single byte `0xA9`).
  Answering a UTF-8 String when the bytes are valid and a binary one when they
  are not would make a String's encoding depend on the span, and a caller who
  decodes the result would have to handle both; the binary String says what the
  crate answers, bytes, and a caller calls `force_encoding` on a read that holds
  whole characters. The strings are frozen, as `Diagnostic`'s are, and each call
  makes a new Hash.
- **The error** is miette's `MietteError`, which has two variants,
  `IoError(io::Error)` and `OutOfBounds` (miette 7.6.0 `src/error.rs:13-21`).
  usage-lib does not re-export it, and the error rows give no class for it:
  the row for an error type that a crate re-exports from another crate's tree
  does not apply, since usage-lib does not, and a class per variant would name
  another crate's type at the gem's path. A second gem that binds a crate with
  the same error, or a later `ferro-miette`, would need its own for the same
  type, as for `LabeledSpan` (translation table, the row for a trait of another
  crate). The options weighed:
  - Classes per variant of a new tree under `Miette` (`Miette::OutOfBounds`).
    Lost for the reason above, and `Miette::MietteError` is already usage-lib's
    own type, a different one that holds a message.
  - usage-lib's `Miette::MietteError`. It is a different type, which holds only
    text, and a Rust caller does not `match` it for miette's variants.
  - The built-in class Ruby raises for the same failure, with miette's
    `Display` text, as the row for an error type from Rust's standard library
    has it (`ParseIntError` as `ArgumentError`). Chosen.

  `OutOfBounds` is `IndexError`, Ruby's class for an offset outside a String
  (`String#bytesplice`, `String#byteindex`), with miette's text, `The given
  offset is outside the bounds of its Source`. `IoError` is what an
  `io::Error` is elsewhere in the gem (`SystemCallError` of its OS code, or
  `IOError`), and `NamedSource<String>` never makes one, since reading a `String`
  fails only with `OutOfBounds`. The native layer maps it too, since the
  `match` over `MietteError` must cover both variants, and a Rust unit test and
  a Ruby test each pin one half of the mapping. miette's `Diagnostic` impl for
  the error (`code`, `help`, `url`) has nothing to attach to without a class,
  so Ruby code does not reach it.
- **Three inputs panic**, and the native layer refuses each first. The first
  two reach miette's impl, and are refused with `OutOfBounds`, the crate's own
  error, which the impl already answers for the spans beside each. The third is
  in miette's conversion of a Range. Calls run under `catch_unwind` as well, so
  a panic that is none of these is `Error`, "usage panicked: ...".
  - A span whose end, offset plus length, overflows `usize` (`(usize::MAX, 2)`,
    `(1, usize::MAX)`) overflows the additions at `src/source_impls.rs:38`,
    `:60`, and `:71`, which panic in a build that checks overflow and wrap in
    one that does not. No text is that long, so it is a span past the end, which
    miette answers with `OutOfBounds` for `(0, usize::MAX)`.
  - A span of no length one byte past the end of the text, with no line before
    it kept (`"foo"` at `(4, 0)` with `0` lines before), passes the check that
    the span was reached (`:71`) and slices the text from its start, past its
    end (`:79-81`): `range start index 4 out of range for slice of length 3`.
    The span two bytes past already answers `OutOfBounds`, and the same span
    with a line before it kept answers the text, so the refusal is the one
    input and the one condition (`would_panic`). A Rust test drives the real
    panics, and another checks over every span, count, and text of a small set
    that the refusals are exactly the inputs miette panics on and that every
    other read is miette's own.
  - miette's `RangeInclusive<usize>` conversion panics for `0..=usize::MAX`
    (`src/protocol.rs:621-623`), which is a Range whose length does not fit.
    It is refused first with `RangeError` and the panic's text, as ferro-kdl
    does for the same conversion.
- **The GVL** stays held: the read is computation over a value in memory,
  linear in the text, like the other calls over a value that "The GVL" says
  keep it.

The tests are miette's own for the `String` impl (`src/source_impls.rs:200-296`),
read through `NamedSource`, with the name and the answers of the other methods
added, which the crate's tests do not check: usage-lib has no test of its impl.

### Parse::Refused

`Parser::explain_refused` answers
`Result<ParseOutput, Vec<TokenBinding>>` (`src/parse.rs:813-845`). Ruby
raises only exceptions, so the gem adds `Parse::Refused`, whose `tokens`
is that Array. It is the one class the gem adds that usage-lib lacks.

### Errors that are only a message

`go::generate_with_types`, `go::ValueType::from_str`,
`help_template::check`, and `help_template::check_style` fail with a
bare `String`, which usage-lib gives no type. The gem raises
`RuntimeError` with usage-lib's text, as Ruby's `raise "text"` does and
as the translation table's `Result<T, String>` row has it.

## Text and paths

A String argument is encoded to UTF-8, as Rust's `&str` holds text, and
one that cannot be raises `EncodingError`. Text comes back as UTF-8. An
`env` argument is a Hash of Strings, as Rust's
`HashMap<String, String>`.

A path is a String or an object that answers `to_path`, through
`File.path`. magnus hands Rust a path's bytes on Unix, whatever the
String's encoding, and elsewhere its text transcoded to UTF-8, which
Rust hands Windows as UTF-16 (magnus 0.9.4
`src/try_convert.rs:343-364`). A path coming back is UTF-8 text where
the path is valid UTF-8, and otherwise its bytes, as magnus converts it.
`FileError`'s path is the exception: it is a String of the bytes the
operating system has, in the filesystem's encoding, as the String `Dir`
gives for that name, so a name that is not UTF-8 keeps its bytes. On
Windows a name is text that Ruby transcodes, as it does for `Dir`.
magnus alone would tag a Windows path with the filesystem's encoding, so
an `SdkFile`'s path, which usage-lib writes as an ASCII literal, crosses
as UTF-8 text on every system.

## Panics

magnus turns a panic into Ruby's uncatchable `fatal` (magnus 0.9.4
`src/error.rs:295-299`), so every call into usage-lib runs under
`catch_unwind`, and a caught panic raises `Ferro::UsageLib::Error` as
`usage panicked: ...` (`ext/ferro_usage_lib/src/lib.rs`). The gem
refuses first each input that makes usage-lib panic, as the error rule
has it, except where refusing would mean doing usage-lib's work before
usage-lib does.

### Inputs refused first

`spec_flag`'s two expressions ("The macros") are refused with
`ArgumentError` and the panic's text. A spec whose includes lead back to a
file being read is refused too, though usage-lib never panics on it
("Include cycles").

### Inputs refused when usage-lib panics

A `mount` whose `run` is not valid shell words, reached with a global
flag before the mounted command, panics in
`shell_words::split(..).expect(..)` (`src/spec/cmd.rs:1184-1185`). No
check before the parse can find it exactly. The `run` that panics can
come from a mount command's output, a spec usage-lib reads only after it
runs that command, and whether a global flag lands before a given
command is what usage-lib's parse works out as it walks the line. A
check of the spec alone would refuse too much: without a global flag,
the same `run` reaches `sh -c`, which accepts some strings `shell_words`
refuses.

So the parse runs, and its panic raises `ArgumentError` with the panic's
text, as the error rule has it for a known panic. The gem tells the
panic apart by its whole message,
`mount command should be valid shell syntax: ParseError`: `expect`'s
text and the `Debug` of usage-lib's `shell_words::ParseError`, which no
other code in usage-lib writes. Any other panic in a parse stays
`Error`. A Rust test drives the real parse and compares its panic with
that text, so a usage-lib release that rewords it or stops panicking
fails the test. Mounts the parse reached before the panic may already
have run their commands, as in a Rust program that panics there, and the
RDoc says so.

### Panics caught, not refused

One of usage-lib's panics is reached from Ruby and raises `Error`:

- A custom Markdown template that passes a value other than a String to
  usage-lib's `escape_md`, `escape_md_indented`, or `repeat` filter, or
  a `cmd` whose `full_cmd` holds one to its `source_code_link` function,
  panics in `as_str().unwrap()` (`src/docs/markdown/renderer.rs:319`,
  `:330`; `src/docs/markdown/tera.rs:21`, `:141`). No check can refuse
  it first: whether a value reaching one of them is a String is known
  only while Tera evaluates the template. Nor can the gem raise
  `ArgumentError` once it panics, as it does for a mount: the panic's
  text, ``called `Option::unwrap()` on a `None` value``, is what Rust
  writes for any such unwrap, so the gem cannot tell these four calls
  from any other by it. A panic hook that recorded where each panic
  happened would tell them apart, but it is process-wide machinery that
  changes nothing a caller can act on, so the panic stays the base
  `Error`.

The `Error` RDoc and the renderer's RDoc name these inputs, and a test
pins each.

### What ends the process

No `catch_unwind` stops an abort, and a call that never returns cannot
be caught at all. Two such inputs are reachable, and neither can be
refused first:

- `MarkdownRenderer#with_header_level` takes any `usize`, and usage-lib
  writes each heading as that many `#` characters. A level too large for
  memory ends the process when a page renders, because Rust aborts where
  Ruby would raise `NoMemoryError`. Where that begins depends on the
  machine's memory, so a fixed cap would refuse levels usage-lib renders
  on a larger machine, a limit usage-lib lacks.
- A spec's `source_code_link_template` and a custom template are Tera
  templates that usage-lib renders with the pages. One that asks for
  more than memory holds, as `repeat(count=1000000000000)` does, ends
  the process the same way, for the same reason. One that loops without
  end never returns, and no check can tell it from one that ends.

Both are hazards the RDoc and the README list, with the advice to render
only templates and specs from a source the caller trusts. What the gem
can do it does: a Markdown render runs without the GVL ("The GVL"), so a
long one leaves Ruby's other threads running.

### The fuzz test

`test/test_fuzz.rb` sends random specs and command lines through every
reading, parsing, and rendering entry point, random specs built and
changed through the builders and writers, random config types, and
random help templates, and fails on the gem's base `Error`, which only a
caught panic raises. A panic it finds is refused first, as the error
rule asks, unless it is one of the cases above.

## Stack overflow

usage-lib sets no limit on how deeply `cmd` blocks nest, and its code
calls itself once for each level when it reads a spec (its trimmed copy
of kdl-rs's parser), prints one (`Display` and `Debug`), copies one
(`Clone`), frees one (`Drop`), parses a command line by one, and renders
one as help, Markdown, a man page, completions, a Go parser, or an SDK.
A stack overflow ends the process, and `catch_unwind` cannot catch it.
The gem adds no limit, since a limit is a rule usage-lib lacks. It gives
that recursion a stack large enough that no spec a Ruby program can hold
overflows it (`ext/ferro_usage_lib/src/stack.rs`), as ferro-kdl does for
kdl ([ferro-kdl's design](../../../kdl/docs/contributors/design.md), "Stack overflow").

### What a level costs

A Ruby thread's machine stack is 1 MiB on every system
(`RubyVM::DEFAULT_PARAMS[:thread_machine_stack_size]`), and so is a
Windows process's main thread. Before the gem ran its calls on a stack it chose, each
call below handled this many levels on a Ruby thread of 1 MiB on Linux
x86-64 (the spec built on the main thread; the deepest one that worked,
found by halving the gap between a depth that worked and one that did not,
to within 2%):

| Call | Levels |
|---|---|
| `Spec.from_str` | 81 |
| `MarkdownRenderer#render_spec` | 97 |
| `ManpageRenderer#render`, `Docs::Cli.render_help` | 99 |
| `Complete.complete` | 193 |
| `Spec#to_s` | 196 |
| `Spec#cmd`, and a write to a copy of a spec | 243 |
| `Parser#parse` | 243 |
| `Go.generate` | 246 |
| `Spec#debug`, `Sdk::Python.generate` | 671 |

Reading a spec takes about 13 KB of stack for each level, and the renderers
about 10 KB. The other recursion takes less. In a Rust program on a stack
of 1 MiB, found the same way, `Clone`, `Display`, `Debug`, and `Drop` of usage-lib's
types reach:

| System | `Clone` | `Display` | `Debug` | `Drop` |
|---|---|---|---|---|
| Linux x86-64 | 246 | 194 | 734 | 12,826 |
| macOS arm64 | 242 | 196 | 742 | 10,873 |
| Windows x64 | 236 | 187 | 616 | 8,981 |

A parse also walks every level once for each word, and copies the
subtree below each command for its output, so its time and memory grow
faster than the depth: a spec of 600 levels parsed in about 9.5 seconds
on Linux. `from_str` holds the full command path of every command, so a
spec's memory grows with the square of its depth: 5.6 GB at 10,000 levels,
11 GB at 14,000, and 14.3 GB at 16,000, measured as the resident size of
the Ruby process on Linux. The Markdown renderer and `Go.generate` need
more: at 700 levels they took 7.2 and 8.0 seconds, and at 5,000 levels
both ended the process under a cap of 14 GB.

### A thread with a large stack

A call that recurses over a spec or a parse result runs on a separate
thread with a stack of 256 MiB, and the calling thread waits for it, with
the GVL released for the calls that released it before ("The GVL") and
held for the rest. `stack::over` runs a call on the calling thread when the
spec nests 8 levels or fewer, which `Nested::levels` counts without
recursion each time. Reading a spec cannot know its depth before it reads
it, so a read always takes the thread. Starting and joining a thread took
29 microseconds on Linux, 27 on macOS, and 57 to 61 on Windows, measured
around an empty call in a Rust program. That is more than a call over a
spec of a few commands takes (a parse, a `to_s`, and a `debug` took 2.5 to
25 microseconds on Linux), so the calls skip the thread for a spec of 8 levels
or fewer, where the worst of them, a render, takes about 80 KB of the
caller's stack. A read, which pays the thread, took 47 to 136 microseconds
against 6 before (different machines, so the figures are not paired). The
other way to give usage-lib a large stack, switching the calling thread to
a stack the gem allocates, needs a new dependency and runs usage-lib on a
stack that Ruby's signal handler and garbage collector do not know, as
`kdl.md` says, so the gem uses a thread.

256 MiB is 32 times what a Rust program's main thread gets on Linux and
macOS, and costs address space until a call touches it. A read of 16,000
levels worked on all three systems (11.7 seconds on Windows, 14.3 GB
resident on Linux), and on macOS one of 21,562 did, where the process
ended with `SIGILL` at 21,875. The memory of most machines runs out before
the stack does ("What still ends the process").

When no thread can start, the call runs on the calling thread, as
usage-lib would, since the gem's machinery is not a source of errors
(`translation.md`).

### What each call does with the stack

Every call that takes a `Spec`, a `SpecCommand`, or a parse's output
counts the levels first. The reads, the parses, `render_runtime_help`, and
the Markdown renders release the GVL and run through `gvl::released`
with that count; the rest run through `over` with the GVL held.
`Spec#to_s`, `#debug`, `#restamp`, `#merge`, `#view_for_program`, and
`#for_view`, `SpecCommand#usage`, `#all_subcommands`, `#find_subcommand`,
and `#max_effect`, the effective-value functions, the completion, SDK, and
Go generators, `Docs::Cli`, and the two renderers' constructors, copies,
`debug`, and `with_` methods use the same count. A copy usage-lib's
`Clone` makes (a reader that answers a command, a write to a value another
object shares, and a value read out of a Ruby object) is made on that
stack too (`held::cloned`). `==` and `hash` of a spec and a command are
Ruby's, since usage-lib derives neither `PartialEq` nor `Hash` for them.

### Dropping a spec

Ruby frees a spec on whichever thread its garbage collector runs, which
may be a Ruby thread of 1 MiB, and starting a thread there would make
every free pay for one. So `Held`, which holds every value of the spec
model, takes a spec apart without recursion when it drops the last
reference to it: `Nested::dismantle` moves each command's subcommands into
a list before the command drops, so no command that drops has any left to
recurse into. `Held#set` does the same for the value it replaces, and the
parse output does it for its commands. A call over a deep spec holds its
copies inside the thread that runs it, so they drop there.

Two types cannot be taken apart: `MarkdownRenderer` and `ManpageRenderer`
keep their spec in a private field, the man page's as a converted model
whose `Drop` takes about 13 KB of stack for each level. A renderer over
more than 8 levels hands the renderer to a detached thread with a stack of
256 MiB when it is freed, and drops it itself where no thread can start.
That is the one place the gem starts a thread while Ruby frees an object,
and only for a renderer over a deep spec.

### Include cycles

usage-lib reads an included file again each time an `include` names it,
with no check for a cycle (`src/spec/mod.rs:902-940`); its cycle check
covers a flagset's `use` only (`src/spec/flagset.rs:269-288`). A file that
includes itself, directly or through others, is read again without end,
and no stack is large enough: the 256 MiB thread overflowed in about a
quarter of a second (setdef/Ferro#283).

The gem refuses such a spec before the read, with `ArgumentError` naming
the files in the cycle, as the error rule has it for an input on which the
crate recurses without end. That is not a limit like a depth cap. A cycle
is a property of the input, so a larger machine reads it without end too,
and every spec usage-lib reads to the end reads here. A file that two
others include is no cycle, and reads as usage-lib reads it.

`ext/ferro_usage_lib/src/include_cycle.rs` walks the includes first, by
usage-lib's rules, since a check that resolved a path differently
would refuse a spec usage-lib reads or let one through:

- Each file's text is what usage-lib reads from it: its `#USAGE` comments
  when it opens with a shebang and has any, the whole file else, and for
  `Spec.parse_script`'s file the comments always. The walk parses that text
  with the KDL parser usage-lib ships (`usage::kdl`, which `Spec` reads with), so
  no dependency is added, and follows the top-level `include` nodes in
  order. Its path is the last `file` property.
- An include's path is expanded as `parse_str_with_path_and_env` expands it
  (`expand_include_env`, copied with its snippet, since it is private),
  then joined to the including file's folder if it is relative. Text given
  to `from_str`, `parse_script_str`, and `parse_spec` has no folder, so
  only absolute includes resolve, as in usage-lib.
- A file is told by its canonical path. usage-lib joins each path as
  written, so a file that includes `./self.usage.kdl` reads
  `dir/./self.usage.kdl`, then `dir/././self.usage.kdl`: no two spellings
  are alike, and only the file system says they are one file. A symlink to
  a file in the cycle is that file.
- The walk reads a regular file only. A pipe hands its bytes to one reader,
  and `Spec` reads an included pipe itself (`test_spec.rb` reads one
  slowly), so a walk that read it first would
  leave usage-lib nothing. A pipe, a device, or a folder is a leaf, and the
  walk follows nothing inside it. It tells them by what the file system
  says without opening the path, and a Windows device path (`\\.\pipe\`)
  by its prefix, since looking at a named pipe connects to it.
- The walk keeps its files in a list it grows, not on Rust's call stack,
  so a long chain of includes cannot overflow it, and it walks a file
  once, so a file many others include costs one walk.
- A failure ends the walk, and usage-lib raises it as it would have: a
  file that cannot be read or parsed, an `include` with no `file` string,
  an undefined variable, or a relative path with nothing to be relative
  to. usage-lib reads no further after any of them, and the walk follows
  the includes written before one first.

What the walk does not match: usage-lib rejects some nodes before it
reaches a later `include` (an unknown node, a malformed `arg`), and the
walk looks at `include` nodes alone. A file that has such a node above an
include that leads to a cycle raises `ArgumentError` where usage-lib would
have raised its error for the node first. Matching that would copy
usage-lib's validation of every node into the gem.

### What still ends the process

- Text that nests unknown KDL nodes about 100,000 levels deep, which is
  about 700 KB: `Spec.from_str` of `bin "a"` and then `foo {` and `}` that
  many times ends the process on Linux, and 40,000 levels raise
  `Error::UsageErr::InvalidInput`, as an unknown node should. usage-lib's
  trimmed copy of kdl-rs's parser recurses once for each level before the
  spec reader looks at a node's name, so the text holds no `cmd` level for
  the gem to count, and the 256 MiB stack ends first on Linux, where a
  level costs far less memory than a `cmd` level does (setdef/Ferro#283).
  ferro-kdl has the same hazard ([ferro-kdl's design](../../../kdl/docs/contributors/design.md), "Stack overflow").
- A spec that nests more than a read's stack holds, about 21,900 levels on
  macOS (not found on the other systems, which ran out of memory or time
  first), and a spec whose memory exceeds the machine's (about 28 GB at
  that depth, from the square of the 14.3 GB measured at 16,000 levels): the process ends with `SIGABRT` (Rust's allocation failure)
  or the system's out-of-memory kill, and no Ruby exception tells either
  apart from a crash.
- `Spec#to_s` and `Complete.complete` over a spec nested more than about 16,000
  levels, which print text whose size grows with the square of the depth
  and raise `NoMemoryError` (measured on macOS).
- A parse, a Markdown render, or `Go.generate` over a spec nested more than
  some hundreds or thousands of levels, whose time and memory grow faster
  than the depth, as above.
- A `SpecCommandBuilder` that holds a deep command copies it on each later
  call, and drops it, on the calling thread's stack. On a Ruby thread on
  Linux, `SpecCommandBuilder.new.subcommand(command).name("m")` worked with
  a command 200 levels deep and raised `SystemStackError` at 300. The
  builder's state is private, so the gem cannot count its levels or take
  it apart; a command that deep is not what a builder is for.
- A spec whose `source_code_link_template` or custom template asks for
  more than memory holds (see "What ends the process" under "Panics").

The RDoc and the README give the depth a read reaches, the memory it
needs, and the depth of unknown nodes that ends a read, and advise
reading a spec from an untrusted source only after limiting its size.

### Why a Ruby thread used to hang

Before the gem ran its calls on a stack it chose, an overflow on a Ruby thread other than
the main one hung the process on Linux and macOS (setdef/Ferro#279) where
the call released the GVL: Ruby's handler for a fault near the stack
pointer raises `SystemStackError` by jumping to the thread's latest tag,
and with the GVL released that tag is the `rb_protect` that `gvl.rs` wraps
around `rb_thread_call_without_gvl`, so the jump skips the end of its
blocking region, which takes the GVL back (`kdl.md`, "Why a Ruby thread
used to hang"). A call that held the GVL raised `SystemStackError` in
Ruby. On Windows the same overflow ended the process, on the main thread
too.

## The GVL

Reading a spec reads its file and the files it includes, and runs no
command. A parse resolves a `mount` by running its command once the line
reaches a word the mounting command does not know (`src/spec/cmd.rs:1172-1215`,
called from `src/parse.rs:1718` and the parse's other paths), and runs a
`choices run=` command to check a value (`src/spec/choices.rs:217-255`),
each through `sh -c` (`src/sh.rs:95-130`). Holding the GVL through those
would stop every other Ruby thread. So every spec read, every parse,
`Docs::Cli.render_runtime_help`, `SpecChoices#values_from_run` and
`#resolved_values`, and `Sh.sh` and `Sh.sh_with_env` run without the
GVL, and so does a Markdown render, whose templates can loop for as long
as they like ("What ends the process"). Each converts its arguments
before and its answer after, and touches no Ruby object meanwhile (`ext/ferro_usage_lib/src/gvl.rs`).

The work goes through `rb_thread_call_without_gvl` inside magnus's
`protect`, which catches an interrupt's `longjmp` and returns it as an
`Err` once every Rust value of the call has been dropped. usage-lib
offers no way to cancel a call, so no unblocking function is given:
`Thread#kill`, `Thread#raise`, and Ctrl-C take effect when the call
returns. The `unsafe` blocks in `gvl.rs`, which Ruby's
`rb_thread_call_without_gvl` and the call's data pointer need, have
`SAFETY` comments citing Ruby's source, and each call site has a test
that fails if its release is removed ("Test hooks").

Without `Parser#with_env`, usage-lib reads the process environment with
Rust's `std::env::var`, and Ruby changes `ENV` under a lock that Rust
does not take, so a thread that sets `ENV` during such a call races with
it. `with_env` keeps a parse off the process environment.

Every other call keeps the GVL: it is computation over a spec in memory,
and the other renderers, the generators, and `help_template` run no
command and no template of the caller's. `HelpTemplate.substitute` runs
Ruby code inside usage-lib's work, which needs the lock anyway. A call
over a spec that nests more than 8 levels waits, still holding the GVL,
for the thread that does its work ("Stack overflow").

### Test hooks

The GVL tests decide when a call ends, with no clock, through two private
singleton methods of `Native`: `gvl_releases` counts each piece of work
that started without the GVL, and `gvl_hold` holds work that starts, on
the thread that runs it without the GVL, until a test lets it go. The
hold sits in `gvl.rs` where Ruby calls the work, before the work moves
to a thread with a large stack, so a call over a deep spec is held too.
A test makes its call on a worker thread, waits until the count grows,
and lets the work go on (`UsageSuite#releases_during` and
`#assert_released`). The main thread can run meanwhile only because the
work released the GVL; work that held it would wait for a release that
no thread could make, until the watchdog (`tasks/test_watchdog.rb`)
ended the run. So a slow or loaded machine cannot fail a test, and each
call runs on a spec, a script, or a template of a few bytes.

Each of the six calls that release the GVL (`sh.rs`, `docs.rs`,
`spec.rs`, `model.rs`, `parse.rs`, `markdown.rs`) has a test that asserts
a release for each entry point that reaches it: `test_sh.rb`
(`Sh.sh` and `Sh.sh_with_env`), `test_docs.rb` (`render_runtime_help`),
`test_spec.rb` (the seven readers of a spec), `test_model.rb`
(`values_from_run` and `resolved_values`), `test_parse.rb` (`parse`,
`explain`, `explain_refused`, and the three module functions), and
`test_markdown.rb` (the six `render_` methods). `Spec#debug`, which
keeps the GVL, releases none, and a test says so
(`test_a_call_that_keeps_the_lock_releases_none`), so the helper's count
is not one that every call answers.

The tests do not count the wakes of a thread that sleeps a little at a
time, which a call that released the GVL does not promise: a thread back
from a released region takes the lock straight back when the thread it
woke has not started yet (`thread_pthread.c:846-867` and `:1055-1066` at
Ruby v4.0.9), so the wakes a call allows depend on how long it runs
without the lock, on the machine, and on its load. This gem's earlier
tests asked for more than five or ten ticks of a thread that slept 10 ms
while a call ran for a second, and a CI macOS runner gave 17 ticks in
that second where a quiet machine gives about 100 (setdef/Ferro#303).
ferro-kdl's, ferro-arboard's, and ferro-notify_rust's tests count
releases for the same reason ([ferro-kdl's design](../../../kdl/docs/contributors/design.md),
"Test hooks").

A gem adds nothing its crate lacks, so the hooks exist only in a build
with the empty `test-hooks` feature, which `extconf.rb` turns on for
`--enable-test-hooks` and only the repository's compile task passes (the
`bind-crate` skill, "Test hooks"). The feature is not one of
`Ferro::UsageLib::FEATURES`, and the Rust test that compares that list
with the `[features]` table leaves it out. Such a build defines
`Native::TEST_HOOKS`; `tasks/ferro_gems.rb` gives the gem
`test_hooks: true`, so the packaging check rebuilds the extension from
the package and its smoke script fails on the marker.

## Renderers and generators

### Markdown and man pages

`MarkdownRenderer` and `ManpageRenderer` take their spec by value in
Rust, so each holds a copy, and a later change to the caller's spec does
not reach its pages. Their `with_` methods change the renderer and
answer it, as the builders' methods do, but rendering takes `&self`, so
it does not use the renderer up, and an option set after a render
applies to the next. A frozen renderer renders and refuses its `with_`
methods with `FrozenError`. The renderers derive `Clone` and `Debug`, so
`dup` and `clone` copy one and `debug` is usage-lib's text, and an
unfrozen one reaches another Ractor as a copy. A `bool` argument is
`true` or `false`, and anything else raises `TypeError`, since magnus
would read any Ruby value's truth. `with_replace_pre_with_code_fences`,
the former name of `with_indented_blocks_to_code_fences`, is public and
not deprecated, so the gem binds it as any other method.

### Completions, SDKs, and Go

`CompleteOptions`, `SdkOptions`, `SdkOutput`, `SdkFile`, and `GoOptions`
are exhaustive public-field structs, so `Data` classes.
`CompleteOptions` copies and freezes the spec given to it, as Rust's
takes it by value. `SdkOutput`'s files come back frozen, and each
`SdkFile`'s `path` is a String ("Text and paths"). `SdkLanguage`,
`MarkdownTemplate`, `MarkdownTheme`, and `go::ValueType` are fieldless
enums. `Go.generate_with_types` takes a Hash of String keys to
`ValueType` constants, sorted as Rust's `BTreeMap` is.

### Help templates

`HelpTemplate::SECTIONS` and `STYLES` are frozen Arrays of frozen
Strings. `substitute(template)` takes its closure as a block or a
callable, as the translation table's closure row has it, and calls it
with each section's name, taking a String or `nil`. An exception the
block raises stops the substitution and propagates, as Ruby's iterators
let one through; usage-lib still asks for the sections after it, and the
native layer answers `None` for them without running Ruby again. An
answer that is not a String or `nil` is such an exception, `TypeError`.
`check` and `check_style` answer `nil` for Rust's `Ok(())`.

### sh

`Sh.sh` and `Sh.sh_with_env` run a shell, so without the GVL, and raise
`Error::UsageErr::ShellError` as Rust's do. `sh_with_env(script, nil)`
is `sh`, as Rust's `None`. On Windows, with no `sh`, usage-lib falls
back to `cmd /c` (`src/sh.rs:33`), and runs three of its tests on Unix
alone (`#[cfg(unix)]`, `src/sh.rs:219`, `:243`, `:262`), since their
scripts are written for `sh`. Their Ruby ports run on every system: each
script runs this Ruby on a file, a line that `sh -c` and `cmd /c` read
alike, so the tests check the same Rust code whichever shell usage-lib
finds.

## Ractors

usage-lib's types are `Send` and `Sync`, and the state usage-lib keeps
is thread-local or behind once-initialized statics, so the extension
marks itself Ractor-safe with `rb_ext_ractor_safe(true)`, and its
`SAFETY` comment in `ext/ferro_usage_lib/src/lib.rs` gives the reasons
from Ruby's `extension.rdoc`.

A frozen object is shareable, and another Ractor receives it as it is.
An unfrozen one implements `Send`, so another Ractor receives a copy, as
the translation table's `Send` rows have it. Ruby 4.0 makes the copy
with `clone`, through the native `initialize_copy`. Ruby 4.1 makes it
only through a Marshal hook, so each owned class answers private
`_dump_data`, a frozen, shareable snapshot of a frozen copy, and
`_load_data`, which copies the snapshot into the object the receiving
Ractor allocated (`Model::Owned` in
`lib/ferro/usage_lib/internal/model.rb`). usage-lib gives its values no
serialized form, so `Marshal.dump` of one still raises the `TypeError`
Ruby raised before the hooks. The model, the builders, and the renderers
take this path. `ParseOutput`, which is not `Clone`, has no copy to
give, so another Ractor takes one only frozen. `Parser` is a plain Ruby
object whose `initialize_copy` raises, which is all Ruby 4.0 needs to
refuse it. Ruby 4.1 copies a plain object field by field and runs
neither `initialize_copy` nor a Marshal hook, so a `Parser` holds a
`Native::NoClone`, a typed data object with nothing in it and no hook,
and Ruby 4.1 refuses the object that holds one with `Ractor::Error`, as
ferro-url's builders do ([ferro-url's design](../../../url/docs/contributors/design.md), "Builders that borrow a
Url"). A frozen `Parser` is not used up, and `Ractor.make_shareable`
makes one that every Ractor can parse with, as "Parser" says. It needs
no marker, and one would keep it from being shareable, so `freeze` drops
the marker. `Ractor.make_shareable` calls `freeze` before it looks at
the parser's instance variables (`ractor.c`, `make_shareable_freeze`).

`Init_` resolves magnus's lazy class lookup for each wrapped type on the
main Ractor (`resolve_classes` in `ext/ferro_usage_lib/src/lib.rs`, and
`resolve_wrapped_classes`, which the macro that makes the model's wrappers
writes with them), so that Ractors which each make their first object at
once never race for it ([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ractors",
has the hang). The test helper's `ClassLookups.watch` fails a test in which
magnus looks a class up, so a wrapped type left out of the list fails the
suite that wraps it.

On Windows, the seven Ractor tests run their script in a child Ruby
(`run_ractor_script` in `test/test_helper.rb`): two builder tests, the
spec's `Change`, the manpage renderer's, and three parse tests. Elsewhere
they run in the test process. The reason is a bug in Ruby 4.0's Windows
VM barrier: a full suite keeps threads asleep in the test process, and a
GC inside a Ractor then waits for them forever.
`gems/arboard/docs/contributors/design.md`, "Ruby 4.0's Ractor barrier on
Windows", has the bug. The child reads its program from standard input,
because Ruby on Windows brace-expands and globs its command-line
arguments, and the parse test's script, which holds a whole spec, would
expand into hundreds of millions of patterns given as `-e`.

## Cargo features

usage-lib's features (its `Cargo.toml`, `[features]`), sorted as
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md) sorts them:

- **Built in:** `miette`, which implements the miette crate's `Diagnostic`
  trait for `UsageErr` (`src/error.rs:208-244`) and `SourceCode` for
  `NamedSource<String>` (`src/miette.rs:79-98`), and nothing else in the
  build changes (`src/kdl/error.rs:52-118` gives the same trait to the hidden
  `kdl` module's types). The gem binds the `Diagnostic` methods
  ("Diagnostic") and `NamedSource#read_span` ("SourceCode"). Ruby code reaches the
  feature and the feature excludes nothing, which
  `cargo-features.md` sorts as built in. It is on the native crate's
  dependency line, so `--no-default-features` cannot leave it out.
- **Dropped:** the optional `clap` dependency, which converts clap's
  `Command` into usage-lib's types (`src/spec/mod.rs:1663-1694`,
  `src/spec/cmd.rs:1553`). It reaches only Rust code that holds another
  crate's values.
- **Offered:** `validation`, which evaluates an argument's `validate=`
  expression with usage-validation, where usage-lib built without it
  refuses every value of such an argument with
  `expression validation requires   the 'validation' feature`
  (`src/parse.rs:3613-3655`, `src/spec/arg.rs:519-527`); and
  `unstable_choices_env`, which reads choices from an environment
  variable and adds `SpecChoices::env` and `set_env` and
  `SpecArgBuilder::choices_env` (`src/spec/choices.rs:26-28`,
  `:86-103`); and the default, `docs`, with `markdown`, `manpage`,
  `roff`, and `cli-help` under it. `cli-help` builds `docs::cli` and the
  help a parse answers `--help` with, where usage-lib built without it
  answers with the word `help` (`src/parse.rs:4681-4730`), and brings
  tera, whose error is `UsageErr::TeraError` (`src/error.rs:88-90`).
  `markdown` and `manpage` build their renderers and each needs
  `cli-help`, so a build leaves `cli-help` out only with them. Each
  changes behavior a Ruby caller sees, so each is offered at install,
  with usage-lib's default.

The defaults are offered as two option sets. `--no-default-features`
leaves every renderer out, and
`--no-default-features --features=cli-help` keeps the help pages and
leaves out the Markdown and man page renderers, which bring
`pulldown-cmark` and `roff`. The gem defines each Ruby counterpart only
where usage-lib has its item: `Ferro::UsageLib::Docs` and `Docs::Cli`
and `UsageErr::TeraError` with `cli-help`, `Docs::Markdown` with
`markdown`, and `Docs::Manpage` with `manpage`, as the translation
table's feature row has it. The native modules are compiled under the
same `cfg`s. Their signatures sit in files of their own (`docs.rbs`,
`tera_error.rbs`, `docs/markdown.rbs`, `docs/manpage.rbs`, and the
`native_` and `internal_` files beside them), which `feature_sigs`
leaves out of the builds that lack them.

An installer chooses an offered feature as Cargo's `--features`
(`gem install ferro-usage_lib -- --features=validation`, or Bundler's
`build.ferro-usage_lib`). `ext/ferro_usage_lib/Cargo.toml` forwards each to
usage-lib's, `extconf.rb` passes the flags to rb_sys, and
`Ferro::UsageLib::FEATURES` lists the features the extension was built
with, read with `cfg!(feature = ...)`; a Rust test checks that it lists
exactly the `[features]` table. `tasks/ferro_gems.rb` gives the gem an
option set per feature, each built and tested as
[`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md), "Tests and CI build every
offered option", says. `validation` needs a C compiler, for its
parser's stack guard.

With `unstable_choices_env`, `SpecChoices#env=`, `#set_env`,
`SpecChoices.env`, and `SpecArgBuilder#choices_env` exist, and
`SpecChoices#env` reads the field. Without it the four are undefined and
`#env` answers `nil`, as Rust's does, and a test branches on `FEATURES`
for each side. The
signatures of each side are in files of their own,
`sig/ferro/usage_lib/spec/choices_with_env.rbs` and
`choices_without_env.rbs`, which `feature_sigs` in `tasks/ferro_gems.rb`
lists for the option set, as [`cargo-features.md`](../../../../docs/contributors/design/cargo-features.md)
describes; `SpecChoices#env` answers a different type in each build, so
it has a signature in both.

## Builds and dependencies

The native crate depends on `usage-lib = "=7.5.0"`, indexmap 2.14.2
("Readers and writers"), miette 7, magnus 0.9.4, and rb-sys 0.9.130, and
on nothing else. miette is the crate whose `Diagnostic` and `SourceCode`
traits usage-lib's `miette` feature implements, which usage-lib does not
re-export, so the extension names them to call their methods
("Diagnostic"). It takes no default features, as usage-lib's own
dependency on it does, so the build links miette 7.6.0 and unicode-width
0.1.14, the crates usage-lib's feature adds beside it, and no other. usage-lib's default features come from the native crate's
`[features]` table, not the dependency line, so `--no-default-features`
reaches them ("Cargo features"). usage-validation 7.5.0 and its
dependencies, which `validation` adds, are in `Cargo.lock`, and the
default build links none of them.

The gem carries magnus 0.9.4 in `vendor/magnus_usage_lib`, patched to
pass and read Ruby 4.1's lengths at their width on Windows, and `extconf.rb`
keeps rb_sys's Makefile from passing, on Windows, environment variables
whose names differ only in case. Every Ferro gem carries the same
change, for the reasons in [`repository.md`](../../../../docs/contributors/design/repository.md),
"Builds".

usage-lib's help, Markdown, and man page renderers, which its default
features build, are most of the extension's size, and most of the time
Windows takes to load it. The gem adds no machinery usage-lib lacks to
load faster.

## Precompiled gems

CI builds the gem precompiled for each platform that "Precompiled
gems" in [`repository.md`](../../../../docs/contributors/design/repository.md) lists, in every run, and a
release tag's run puts those gems in the release. Its `LICENSE-DEPENDENCIES.md` quotes usage-lib's
`NOTICE.md` and the `third-party/LICENSE-APACHE-2.0` the NOTICE points to,
which usage-lib's package holds below its top level, since the
extension holds the kdl-rs, heck, and shell-words code those files
cover while usage-lib declares `MIT` alone. A precompiled gem
carries the default features.

## Tests

The tests port usage-lib's tests: those that drive the API Ruby reaches,
from `src/parse.rs`, `src/spec/`, `src/docs/`, `src/complete/`,
`src/sdk/`, `src/go/`, `src/help_template.rs`, `src/sh.rs`,
`src/miette.rs`, `src/macros.rs`, and `src/warn.rs`, each between SPDX
snippet comments citing its source. usage-lib's completion and SDK tests
compare against snapshot files its package leaves out, so their ports
check what each script and file must hold. The Markdown and man page
tests with inline snapshots are ported as they are, and the kitchen-sink
spec they share (`src/test.rs:11-67`) is the fixture
`test/fixtures/kitchen_sink.usage.kdl`.

`test/fixtures/proof.usage.kdl` is the spec of Proof, the program issue
#3 asks for, at setdef/Proof `dfe8c169`, under Proof's `MIT` license
("2026 setdef"). The tests that read a real program's command line read
it.

## What the gem does not bind

The gem binds usage-lib 7.5.0's public API but for the items below.
usage-lib has no `#[cfg(target_os)]` item in its API, so the gem has no
platform signature file.

### Outside the public API

These are `#[doc(hidden)]` or cannot be used outside usage-lib, so the
translation table's hidden-item row leaves them unbound, and none is a
deferral:

| usage-lib 7.5.0 | Citation | Why |
|---|---|---|
| the `kdl` module | `src/lib.rs:34-35` | `#[doc(hidden)]` |
| the `shell_words` module | `src/lib.rs:52-53` | `#[doc(hidden)]` |
| `Spec::multicall_set` | `src/spec/mod.rs:185-187` | a `#[doc(hidden)]` field |
| `__spec_flag_attr!`, `__spec_arg_attr!`, `__spec_cmd_attr!` | `src/macros.rs:129`, `:207`, `:279` | `#[doc(hidden)]` helpers of the macros |
| `spec::helpers::NodeHelper` | `src/spec/helpers.rs:119-203` | its fields and every method are `pub(crate)`, and its constructor takes the private `ParsingContext` |
| `Diagnostic` for the hidden `kdl` module's `KdlError` and `KdlDiagnostic` | `src/kdl/error.rs:52-63`, `:91-118` | impls on `#[doc(hidden)]` types. What they answer reaches Ruby through `UsageErr#related` ("Diagnostic") |
| `From<&SpecCommand>`, `From<&SpecFlag>`, `From<&SpecArg>`, and the other model types' `From` impls `for KdlNode` | `src/spec/cmd.rs:1249`, `src/spec/flag.rs:975`, `src/spec/arg.rs:593`, and beside each type | converts into the hidden `kdl` module's type |

### Rust machinery

These have no meaning in Ruby, so nothing in Ruby stands for them:

| usage-lib 7.5.0 | Citation | Why |
|---|---|---|
| `Serialize` on the spec types, and `Deserialize` on `SpecChoices`, `SpecChoice`, `SpecChoiceAlias`, and `SpecComplete` | `src/spec/mod.rs:49`, `src/spec/choices.rs:10`, `:57`, `:68`, `src/spec/complete.rs:9` | serde's traits, which only Rust code that holds a serializer reaches |
| `usage::Result`, `usage::error::Result`, `miette::Result` | `src/error.rs:170`, `src/lib.rs:43`, `src/miette.rs:123` | type aliases, which only Rust code writes; `Report` is a type alias too, and is the same class as `Miette::Error` |
| `IntoDiagnostic` | `src/miette.rs:178-189` | a trait on Rust's `Result`; Ruby code wraps an exception with `Miette::Error.new` |
| `Send` and `Sync` on every type | auto traits | translated: the extension is Ractor-safe ("Ractors") |

### Impossible

| usage-lib 7.5.0 | Citation | Why |
|---|---|---|
| `ParseValue::try_as_bool_mut`, `try_as_string_mut`, `try_as_multi_bool_mut`, `try_as_multi_string_mut` | `src/parse.rs:548-614` | each answers `Option<&mut T>`, a place inside the value. Ruby holds every enum variant as a value that does not change, by the translation table's tuple and struct variant rows, and a `Bool`'s payload is `true` or `false`, which no Ruby reference can point into, so the translation table's row for such a method calls it impossible |

### Cargo features

`clap` is dropped ("Cargo features"): it reads another crate's Rust types,
which only Rust reaches. `miette` is built in, and its `Diagnostic` impl and
its `SourceCode` impl for `NamedSource` are bound ("Diagnostic", "SourceCode").
