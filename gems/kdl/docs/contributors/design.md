<!--
SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-kdl

ferro-kdl binds kdl, the crate that reads and writes KDL documents and
keeps their formatting. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md).
This document explains what spans more than one file of this gem: how
the Ruby and Rust halves share a call, why kdl's unbounded recursion
shaped so much of the native layer, the traps in each, and what the gem
leaves unbound. Citations are `file:line` in the kdl release
`Cargo.lock` pins, unless they name another crate.

## What the gem does not bind

A build with `v1` has six `From` impls from kdl 4.7.1's types, such as
`From<kdlv1::KdlDocument>` (`src/document.rs:458`). kdl does not
re-export kdl 4.7.1, no Ferro gem binds it, and magnus raises
`TypeError` for a value another extension wraps (ADR 010), so no Ruby
value can hold one of those types, and each impl is impossible to bind.
`parse_v1` is the parse and the conversion in one call, which is how a
Ruby caller gets the same tree.

`detect_v1` and `detect_v2`, which kdl's tests call, are
`pub(crate)` (`src/document.rs:475`, `:507`), so they are outside the
crate's public API.

## The crates

`ext/ferro_kdl_dylib` is a Rust `dylib` that depends on kdl from crates.io,
re-exports it, and holds what another gem's Rust needs to use it as this gem
does: the native objects behind Ruby's values, the conversions of kdl's
values to and from Ruby's, the exceptions for its errors, and the call that
runs kdl without the GVL. `ext/ferro_kdl` is the extension Ruby loads, a
`cdylib`, for the reasons ferro-rb_sys's design document gives for the same
pair
([`gems/rb_sys/docs/contributors/design.md`](../../../rb_sys/docs/contributors/design.md),
"Two crates"). `ext/ferro_kdl_core` holds the Rust that calls nothing in
Ruby: catching a panic, the trees and the places in them, the large stack,
the refusals of inputs kdl panics on, and the trees that stand for Ruby's
data in `de` and `se`. The library links the core, and rustc has the
extension take it from there. A file of one name in two crates holds the
halves of one part, and this document names a file without its crate.

The native objects are in the library, not the extension, so that a process
holds one type record for each, and every Ferro gem's extension that uses the
library takes the objects this gem makes
([ADR 010](../../../../docs/contributors/adr/010.md)). Their methods stay in
the extension.

The extension and the library run on the shared libraries of `std`, rb-sys,
and magnus, with bytes below magnus, and build as each of those gems' design
documents lists for a gem that uses it, ferro-magnus's among them
([`gems/magnus/docs/contributors/design.md`](../../../magnus/docs/contributors/design.md),
"A gem that uses ferro-magnus"). kdl takes miette, with cfg-if and
unicode-width below it, num-traits, and serde, with serde_core below it,
from the libraries of their gems, and in a build with `v1` memchr and
once_cell too. `needs.yml` lists the gems of every build, since a gemspec
has one list of dependencies, so an install without `v1` brings
ferro-memchr and ferro-once_cell too, and its library uses neither.

rustc links the crates that only kdl uses into the library: winnow 0.7, and
in a build with `v1` kdl 4.7.1, miette 5, nom 7, minimal-lexical, and
thiserror 1. Other gems' programs contain other releases of winnow, nom, and
thiserror, which Cargo's version rules treat as other crates. tao depends on
thiserror 1 for Android alone, a system Ferro has no gems for, so no gem
holds that crate (`cargo tree --target` for each system CI tests).

An extension or library that links magnus's shared library can't build a
Rust test binary, since that library leaves Ruby's C API for the process to
supply (#554). The core has no magnus, so its unit tests, those that drive
kdl's panics among them, stay Rust tests. Test hooks, the other way to keep
them, would have put a native function and a Ruby test behind each.

The hooks the gem does have, which count and hold the calls made without the
GVL, are in the extension, around its calls into the library. A feature of
the library that turned them on would change the names of its symbols, and an
extension built as another gem's is wouldn't find them.

## Where the library is found

- Linux: the library's soname is its file name, which `build.rs` gives it,
  and the extension carries a run-time search path of `$ORIGIN`.
- macOS: the library's install name is `@rpath/libferro_kdl_dylib.dylib`,
  and the extension carries an rpath of `@loader_path`.
- Windows: `lib/ferro/kdl.rb` adds the extension's folder to the DLL search,
  with ferro-std's `DllFolders`, before it requires the extension.

Beside a library it wasn't built against, the extension imports names the
library lacks, and Ruby raises `LoadError` as it requires the gem, on every
system: on macOS because `build.rs` links the extension with
`-bind_at_load`.

## Values in another gem

Every class whose values Ruby holds is written in Ruby. A `KdlDocument`,
`KdlNode`, `KdlEntry`, `KdlIdentifier`, `FormatConfig`, or
`FormatConfigBuilder` holds a native object in an instance variable, and the
others, such as a `KdlValue` or a `KdlError`, hold plain Ruby values, so
magnus has no type record for any of them. The library holds their
conversions, as ferro-global_hotkey's does
([`gems/global_hotkey/docs/contributors/design.md`](../../../global_hotkey/docs/contributors/design.md),
"Plain Ruby objects", has the ways that lost): `RubyValue` (`values.rs`)
gives each of kdl's types `from_ruby` and `into_ruby`, which carry every
field across. The extension builds and reads the parts of each value with the
functions `values.rs` calls (`parts.rs`), so the gem's tests are tests of the
conversions too.

- **A document, node, or entry crosses as a copy,** since Rust owns what it
  takes, and a Ruby reader's object is a place in a tree that others share
  ("Readers"). kdl's `Drop` recurses once for each level, which a Ruby
  thread's stack can't hold for a deep document, so a gem that keeps one
  holds it in the core's `Tree`, as this gem does. A gem that only reads one
  calls `values::read`, which lends it where it is, without the GVL and on
  the large stack, and copies and drops nothing.
- **A `De::Error` holds the crate's `de::Error`,** in a private native
  object, since kdl gives no way to build one with a span and a label
  (`src/de.rs:213-283`), and an error rebuilt from Ruby's fields would lose
  both. Marshal copies that object as the error's message, so that
  `Marshal.dump` takes a `De::Error` as it takes any exception. The copy
  keeps every field in Ruby, and crosses to Rust with its message alone.
- **A `FormatConfig` crosses as `Fields`,** which owns the text that kdl's
  `FormatConfig<'a>` borrows ("Formatting configuration").
- **kdl's iterators don't cross.** `EntryIter<'a>` and the others borrow the
  node they read, so no Rust function can answer or keep one apart from it.

Any other call that another gem makes into kdl goes through `gvl::deep`, which
releases the GVL, runs kdl on the large stack ("Stack overflow"), and raises a panic
as `Ferro::Kdl::Error`. kdl's errors raise with `Raise::into_error`, as the
exceptions this gem raises for them.

## A gem that uses ferro-kdl

Another gem's Rust uses this library when its build matches the library's.
`test/fixtures/dependent` stands for such an extension, and
`test/test_sharing.rb` builds it and loads it with ferro-kdl and without it.
Such a gem uses every gem `needs.yml` lists, and does for each what its
design document lists. For kdl it:

- holds `ferro_kdl_dylib` at `ext/ferro_kdl_dylib` and `ferro_kdl_core` at
  `ext/ferro_kdl_core`, the paths they have here, since Cargo hashes a path
  into the names of their symbols, both copied from the ferro-kdl it requires
  with ferro-rb_sys's `FerroRbSysLibraryCrate`;
- depends on `ferro_kdl_dylib` and refers to it in its code;
- takes, makes, and raises kdl's values and errors, and calls kdl, as
  "Values in another gem" says;
- asks kdl for no feature the library lacks;
- locks kdl and every crate below it, kdl 4.7.1 among them, at the versions
  this gem's `Cargo.lock` locks;
- builds with this gem's release profile, gives every crate
  `-C prefer-dynamic`, and uses ferro-std's toolchain;
- builds with the features the installed ferro-kdl was built with, and
  records them ("Cargo features");
- requires ferro-kdl at its exact version, and requires `ferro/kdl` before
  its extension; and
- checks its record against `Ferro::Kdl::FEATURES` before it requires its
  extension.

## How the halves divide the work

Ruby owns the public API. A native function that can fail answers the
value, or `[input, diagnostics]` for kdl's `Err`, and Ruby raises the
`KdlError`, so the native layer defines Ruby classes only for the native
values it wraps.

Every function on `Native` is named for what it takes, such as
`document_to_s`. A singleton function named `to_s` or `hash` would
replace that method of the `Native` module itself.

Wherever an answer is kdl's, the native layer gets it from kdl: it
rebuilds the crate's value from what Ruby holds and calls the crate's
method. `debug`, the `Diagnostic` and std `Error` answers, `KdlValue`'s
`Display`, equality, and ordering, and `v1_to_v2` all work this way. Ruby
holds every field it would need to compute most of them, but computing
them in Ruby would copy rules a kdl release can change, and the gem's
answer would then drift from the crate's. The cost is a copy of the text
to Rust on each such call.

One answer cannot be read back directly. `related` yields `&dyn
Diagnostic`, which kdl fills with its `KdlDiagnostic` values, and the
trait gives back less than the struct holds: `Unexpected error` and
`here` stand for a missing message and label as well as for those
texts. So the native layer builds each possible struct and keeps the
one whose `Debug` text, which prints every field, matches
(`diagnostic.rs`).

## Readers

kdl's readers answer `&` references into a tree, and the gem answers a
frozen copy of each. A copy made by `Clone` would cost a read of a
20,000-level document a copy of everything under it, so a native object
holds a place instead: the tree's `Arc` and a path of node indices
(`place.rs`). A place reads, compares, and prints exactly as a clone
would, so a caller cannot tell the two apart.

### Iterators

kdl defines `EntryIter`, `ChildrenIter`, and their mutable siblings in
`node.rs` and re-exports them at its root (`src/lib.rs:194`), so a Rust
caller names `kdl::EntryIter`. The gem defines them as
`Ferro::Kdl::EntryIter` and so on, with no alias under `KdlNode`, which
would be a namespace kdl lacks.

`KdlDocument#each` is kdl's `IntoIterator`, which uses the document up.
Its nodes are copies the caller owns, so nothing is taken from the
document, and it stays usable, as a `From` impl into a standard type
consumes nothing in Ruby. `KdlDocument` does not include `Enumerable`,
since kdl does not implement `Iterator` for a document.

## Changes

Nothing changes a tree that more than one place holds. A change runs on
a tree its object holds alone, at the top; otherwise it first clones the
value at its place into a tree of its own (`Held::change`). So a reader's
copy, a `dup`, a print running without the GVL, and another Ractor's
copy never see a value change under them.

The trap is a reader's copy that is still alive, which the garbage
collector frees only when it runs: the next change copies the whole tree
again. Code that alternates reading a large document and changing it
copies the document each time. That is the price of readers that cost a
path rather than a copy; a run of changes with no reader between them
copies nothing.

A change keeps the GVL while it holds the place's lock. Releasing the
GVL there would let another Ruby thread wait for the lock with the GVL
held while the change waited for the GVL.

## Borrows

kdl's `&mut` accessors are bound as methods that take a block, by the
translation table's `&mut` rows and the decision on setdef/Ferro#273.
What is particular to this gem is how a loan interacts with the shared
trees, with threads, and with the mutable iterators.

### The loan

While an accessor's block runs, its receiver refuses every other change,
from any thread, since a change made during the block would be lost when
the block's copy is stored over it. The loan lives in the native value,
under the same lock as every change (`Held`, `place.rs`). A check in Ruby
could be separated from the change it guards by a thread switch. The
store that ends a loan changes the place and ends the loan under one lock
(`Loan::Ends`), so no change can come between them.

Each step of a loan, its start, each store, and its release, runs with
asynchronous exceptions deferred (`Loan`, `internal/loan.rb`). An
exception from `Thread#raise`, `Timeout`, or Ctrl-C that arrived between
the loan's start and the `ensure` that releases it would leave the
receiver refusing every change for good, and one that arrived between a
store and the mark that it happened would make the release end a loan
another thread had started since.

The copies `get_mut`, `nodes_mut`, `entries_mut`, `entry_mut`, and
`ensure_children` lend each sit in a tree of their own, so the
receiver's tree is not shared while the block runs, and the store
changes it in place instead of copying it.

### Iterating with a loan

`iter_mut` and `iter_children_mut` return iterators that hold `&mut` to
the node while they live. Ruby cannot see an iterator's life end, and an
abandoned Enumerator's Fiber never runs its `ensure`, so each method
takes a block, the iterator's life, lends the node once for the whole
block, and stores each item in its place once it stops being the current
item. Other designs lost:

- Writing each item back at the following `next` drops the change to the
  last item when the caller stops early. So the block's end stores the
  current item too.
- Lending and releasing the node for each item lets another thread's
  change shift the indexes between two items, lending one twice or
  skipping one.
- Yielding each item to the block in turn keeps both cases right, but
  leaves `EntryIterMut`, `ChildrenIterMut`, and their `Debug` unbound.
- Storing every item only at the block's end holds every copy until then,
  and leaves the node reading items the caller has finished with as they
  were. Storing an item when it stops being current makes a later change
  to it raise `FrozenError` instead of being lost.

## Formatting configuration

kdl's `FormatConfig<'a>` borrows its `indent` and is `#[non_exhaustive]`,
so the native values own the four fields and build the crate's value
with the crate's builder when a call needs it (`format_config.rs`).

`autoformat_config` refuses only the `indent_level` at which kdl's
addition overflows. A large level that the crate can add one to writes
the indent that many times per line, and one no machine's memory holds
aborts the process when an allocation fails. The gem refuses neither,
since either refusal would be a limit kdl lacks.

## Errors

A diagnostic's span is a Range of byte offsets. kdl's field comment says
the offset counts characters (`src/error.rs:72`), but its parser counts
bytes, as the span test kdl ships shows (`src/document.rs:953-1079`). A
maintainer who trusts the comment would convert the span wrongly.

## Values

`KdlValue` is a module that a class per variant includes, as the
tuple-variant row has it. Ruby's String, Integer, Float, `true`,
`false`, and `nil` would have been simpler for a caller, but kdl's
methods, `Display`, equality, and ordering on a value would then have
needed a refinement of a core class, and `nil` would have stood for both
`Null` and the `None` that `get` answers for a missing entry.

## Identifiers

kdl gives an identifier two Strings: `Display`, its written form or its
quoted value, and `From<KdlIdentifier> for String`, its bare value
(`src/identifier.rs:129-137`, `:161-165`). The translation table would
make both `to_s`. Every other type's `to_s` is its `Display`, so that one
keeps `to_s`, and `value` answers the `From` impl's text, which kdl's
`value()` also answers. `to_str` was rejected because it would make an
identifier convert to a String wherever Ruby expects one, which kdl does
not promise.

An identifier's parse doesn't read child blocks, yet it runs on the large
stack, as an entry's does. `a/*` followed by a 20,000-level comment
ended a child Ruby with `SIGSEGV` on Windows when it ran on the calling
thread. Reading the parser suggests why, though nobody has traced it:
`/` and `*` are identifier characters, so the text is one identifier with
no value terminator after it, and the recovery that skips to a terminator
(`badval`, `v2_parser.rs:835-839`) reads a block comment from each `/*`
it passes (`node_space`, `:841-851`, `:890-892`).

## Panics

Every call into kdl runs under `catch_unwind`, and a panic nobody
foresaw raises `Ferro::Kdl::Error`. The gem refuses each known
panicking input first, by the translation table's error rule:

- `KdlNode#[]` with an argument or property the node lacks, and `[]=`
  with an argument it lacks, raise `IndexError` or `KeyError` with kdl's
  panic text (`src/node.rs:781-810`).
- `insert` and `remove` raise `ArgumentError` or `IndexError` with
  kdl's text (`src/node.rs:603`, `:615`, `:628`, `:719`), checked under
  the same lock as the change.
- std's sort panics for some comparisons that are not a total order, and
  no check can find one first, so the caught panic, known by its whole
  text, raises `ArgumentError`. The panic hook stays silent inside
  `quietly` (`lib.rs`), so the expected panic prints nothing.
- An `indent_level` whose addition overflows, the span `0..=usize::MAX`,
  and a print that would pass Rust's 16-bit format width (`print.rs`)
  raise `RangeError` with the panic's text.

No other input is known to panic. The parser's one `unwrap` is on a
value a `&str` input cannot make `None` (`src/v2_parser.rs:49`), and the
`\u{...}` escape's `expect` cannot fail, since one to six hex digits fit
a `u32`. So no check runs before the other calls.

## Stack overflow

kdl doesn't limit nesting, and recurses once for each level in its
parser and in `Display`, `Clone`, `Drop`, `PartialEq`, `Hash`, and
`Debug`, and its parser once for each token inside a block comment
(`commented_block`, `src/v2_parser.rs:1680-1695`). An overflow ends the
process, and `catch_unwind` cannot catch it. The gem doesn't add one,
since a limit would be a rule kdl lacks. It gives kdl a stack on which any
document a Rust program's main thread could handle fits.

### What a level costs

Each figure is the deepest document a call handled, found by halving the
gap between a depth that worked and one that did not, to within 1%, in a
Rust program built as the gem is (release, kdl 6.7.1, Rust 1.99.1), on
Linux x86-64, macOS arm64, and Windows x64. The document is `a {`
repeated n times, then `}` n times; the comment is `/*`, then `*a`
repeated, then `*/ node`.

| Stack | Linux | macOS | Windows |
|---|---|---|---|
| A Rust program's main thread | 1,336 levels (8 MiB, `ulimit -s`) | 1,304 (8 MiB) | 318 (2 MiB, the reserve in the program's PE header) |
| A Ruby thread, 1 MiB | 165 | 164 | 156 |
| 256 MiB | 43,008 | 41,984 | 41,472 |
| A comment, 1 MiB | 2,144 characters | 2,048 | 1,904 |
| A comment, 256 MiB | 557,056 characters | 524,288 | 507,904 |

A parse takes about 6.4 KB of stack a level on every system. The other
calls take far less: on a 1 MiB stack on Linux, `Display` reaches 4,320
levels, `PartialEq` 8,128, `Hash` 9,280, `Debug` 1,016, and `Drop`
10,816. A Ruby thread's machine stack is 1 MiB on every system, so the
gem cannot run kdl's recursion on the thread that calls it.

### A thread with a large stack

A parse runs on a thread of its own with a 256 MiB stack while the
calling thread waits without the GVL. `to_s`, `debug`, `==`, `hash`, and
deep changes do the same when the tree nests more than 64 levels, a
count `Tree` keeps without recursion. Starting and joining a thread took
40 to 85 microseconds across the three systems. Printing, comparing, or
hashing a document of a few nodes took 0.2 to 6 microseconds from Ruby,
so a shallow tree skips the thread for those calls. A parse of such a
document took 27 microseconds on Linux, so a parse pays for the thread
every time, rather than guess its depth before reading it.

256 MiB is 32 times a Rust main thread's stack on Linux and macOS, and
128 times Windows'. It costs address space until kdl touches it: Rust
reserves it on Windows without committing it, and Linux and macOS give a
page when the thread first touches it. A thread that parsed 20,648
levels held about 165 MB more than one whose stack was untouched, on
each system. A larger stack would let a hostile document hold more
memory for a call's length; a smaller one would end the process at a
depth a real file with a long comment can reach.

Switching the calling thread to a stack the gem allocates, as the
`stacker` crate does, would avoid the thread's start. It lost because it
needs a dependency and would run kdl on a stack that Ruby's signal
handler and garbage collector do not know.

Ruby frees a document on whichever thread its garbage collector runs, so
`Tree` takes a document apart in its `Drop` instead of letting kdl's
`Drop` recurse (`stack.rs`). Dropping is invisible from Ruby, so this
changes nothing a caller can see.

### The stack guard

A typed read can make kdl recurse on one node without end ("serde's data
model"), and no stack holds that. Each level of the recursions that pass
through the gem's serde code asks `stack::room` first, and the call stops
with `ArgumentError` once the thread the gem started has less than its
margin left. kdl's recursion that does not pass through the gem's
code, the parse above all, stays unguarded, so the parse's depth remains
the limit. The guard measures only the stacks the gem starts. Other ways
lost:

- A limit on the levels of a read. It is a rule kdl lacks, and the stack
  a level takes differs by type and system, so any count that never ended
  the process would refuse documents a parse reads.
- The `stacker` crate's `remaining_stack`, which measures any thread's
  stack. It adds a dependency and psm's assembly, built for each target,
  to every precompiled gem, for the one case the gem's measure misses: a
  call that runs on the calling thread because no thread could start.
- Ruby's `ruby_stack_check`, for that case. It keeps 16 KB, less than a
  level of kdl's read may take, and writes the thread's stack end into
  Ruby's execution context, which a garbage collection on another thread
  reads while the read runs without the GVL.

### Why a Ruby thread hangs on an overflow

On a Ruby thread's stack, an overflow on a thread other than the
main one hangs the process on Linux and macOS when the
`SystemStackError` leaves the thread, which is another reason the gem
runs kdl on a thread it starts. Ruby's handler for a fault near the stack
pointer raises `SystemStackError` by jumping to the thread's latest tag
(`signal.c:806-867` at Ruby v4.1.0-preview1). With the GVL released,
that tag is the `rb_protect` that `gvl.rs` wraps around
`rb_thread_call_without_gvl`, so the jump skips the end of the blocking
region (`thread.c:194-206`), which takes the GVL back. The thread then
runs Ruby code still marked as sleeping, and when it ends, the main
thread waiting in `join` is never woken. A probe on Linux saw the worker
gone and the main thread waiting on a futex; the rest of this reading
comes from the source, not a debugger. On Windows the same overflow ends
the process. On the gem's thread, which Ruby does not know, no tag
catches the fault.

### KDL 1

A build with `v1` parses KDL 1 with kdl 4.7.1's parser and converts the
tree. Measured as the table in "What a level costs" was:

| Call | Linux | macOS | Windows |
|---|---|---|---|
| kdl 4.7.1's parse, levels to a MiB | 424 | 416 | 396 |
| the conversion to kdl 6.7.1's tree, levels to a MiB | 504 | 520 | 468 |
| a KDL 1 block comment, pairs of `*a` to a MiB | 1,696 | 1,568 | 1,432 |
| `ensure_v1`, levels to a MiB | 2,032 | 2,000 | 1,760 |

Memory, not the stack, bounds `parse_v1` and `v1_to_v2`. kdl's
conversion clones each node's children as it converts
(`src/document.rs:461-462`, `src/node.rs:423`), so each level clones its
whole subtree: about 0.49 KB times the depth squared (34 MB at 250
levels, 492 MB at 1,000, 4.38 GB at 3,000), and time with it. The gem
keeps kdl's behavior and the RDoc sizes KDL 1 input by that memory.

## The GVL

A parse, a print, `De.from_str`, and `Se`'s serialization release the
GVL, since they take time in proportion to the document. `debug`, `==`,
and `hash` keep it: for a tree of 64 levels or fewer they take about as
long as giving the GVL back does, and a deeper tree waits for a thread
anyway. The work runs on Rust values alone; arguments become Rust values
first, and Ruby values are built after the call returns.

## Ractors

An unfrozen document, node, or entry sent to another Ractor is copied by
sharing its tree, through `initialize_copy` on Ruby 4.0 and the
`Native::Snapshot` hooks on Ruby 4.1 (`place.rs`). The copy-on-write of
"Changes" then keeps either side's change from reaching the other. A
lender sent during its block is copied without its loan. `KdlIdentifier`
and the format configuration types hold native values that nothing
changes once made, so a frozen one is shared with no copy. `Init_`
resolves magnus's class lookup for every wrapped type, as
`translation.md`, "Ractors", explains.

## Deserializing

kdl's deserializer recurses once for each level, and a Ruby object may be
made only on a Ruby thread. So `De.from_str` runs kdl on the large stack
without the GVL, into `Data`, a Rust tree that stands for the Ruby values
to make, and the calling thread then builds the Ruby values with an
explicit stack (`de.rs`). `Data` drops without recursion wherever it
drops, including when an interrupt ends the call inside the released
region, since sending it back to the large stack to drop would cost a
thread for every call.

On macOS, `De.from_str` read 41,900 levels, the depth a parse reaches
there, so the parse, not the read, sets the limit.

## Serializing

Ruby walks the value first, on the calling thread, with an explicit
stack and a check for a container on the current path, into a flat Array
of tokens (`Tokens`). The native layer reads the tokens into `Data`,
which kdl serializes on the large stack without the GVL. Walking the
Ruby objects from Rust instead would keep them as raw values in Rust's
heap, where compaction could leave one pointing at a moved object; the
token Array is reachable from the Ruby frame that passed it.

On a Ruby thread's 1 MiB stack, kdl's serializer handled 500 levels of
nested Hashes and overflowed at 1,000 (macOS arm64). On the 256 MiB
stack, `Se.to_document` wrote 225,000 levels, and 250,000 ended the
process with `SIGILL` before the stack guard existed.

## serde's data model

kdl reaches most of what it does beyond Ruby's data (the special field
names, enum variants, tuples, a struct's skipped fields) only through
what the caller's type asks serde for. So `De.from_str` and
`Se.to_string` take the type as a leading argument, a description in
serde's data model, by the translation table's row for it. A struct is a
`Data` class, whose members are the field names.

Ruby writes a description as a flat list of nodes, each naming its
children by index (`Model`), so a type that holds itself is a node that
holds its own index, and the list stays finite.

serde takes names as `&'static str` and a struct's fields as `&'static
[&'static str]`. Each name is a static Symbol's, which Ruby keeps for the
life of the process, so the gem doesn't leak any name. Each distinct list of
names is leaked once, by an exception to the repository's ban on
`Box::leak` in `clippy_exceptions.rb`, since no value Ruby's garbage
collector owns can lend a `'static` slice. The memory is bounded by the
types a program describes, and the RDoc says to describe types in code,
not from untrusted input.

### Reading

Some pairs of a type and a document make kdl read one node without end.
kdl hands an option's value and a newtype struct's from the deserializer
that holds them, and names a node's enum variant by the node itself where
nothing else names it (`src/de.rs:994-1000`). So
`struct Looped(Option<Box<Looped>>)` reads `""` to an end and `a 1`
without one. Whether a read ends depends on the pair, not on the type,
and kdl never shows a type its node, so no check of the description can
tell the two apart. The stack guard stops such a read as it runs ("The
stack guard"). kdl doesn't catch an error a type returns, so a read the guard
stopped always fails.

A finite document never reaches the guard's floor: kdl parses the whole
document before it reads any of it, on the same stack, and the parse
takes more stack a level than the read (43,122 levels read, against a
parse that ended the process at 43,276, on Linux).

### Writing

A typed write can be refused before kdl is called. An option holding a
value and a newtype struct hand the value on whole, so a type that holds
itself through those alone walks one value without end. The walk of a
type and a value is the same each time, so `Tokens.pass` refuses a type
it reaches a second time without using up part of the value. That is
exact: such a walk never ends, and every other walk uses up part of a
finite value at each step.

### What lost

- A `Data` instance as a struct, and a Symbol as a unit variant, without
  a description. Ruby's data cannot say which variant kind a one-pair
  Hash is, nor a struct's field types, a tuple, bytes, or an integer's
  width, so the paths kdl reaches only through those would stay
  unreached, and Ruby's data would have two meanings for one value.
- A `Data` class alone as the type, its members typed `:any`. Options,
  enums, and nested structs would stay unreached.
- Ruby's `Struct` beside `Data`: two classes for one Rust kind.
- A class per variant, or a module per enum. Ruby has no sum type to tell
  a variant's class from a struct's, and the description already holds
  each variant's kind.
- The type as a keyword argument, `De.from_str(text, as: Type)`. The
  const-generic row puts a compile-time parameter first, as Rust's
  turbofish does, and a keyword adds a name kdl lacks.
- A schema the gem invents. serde's data model is the vocabulary every
  serde format and type already share.
- Refusing, when a description is compiled, a type that holds itself
  through an option, a newtype struct, or a newtype variant alone, as
  the gem did at first. kdl reads documents into such types to an end
  (`Looped` from `""`, and `enum Expr { Neg(Box<Expr>), Lit(i64) }` from
  `Neg { Lit 1 }`), so the refusal turned away reads the crate makes.
- Telling a read without end from the type's path, by noting that kdl
  came back to a type without moving through the document. kdl moves to a
  child inside its `VariantAccess` where the type sees nothing, so a
  repeat in the path does not show that kdl stayed on one node.

## Dependencies

The core and the library depend on miette, and all three crates on serde, at
the versions `Cargo.lock` locks for kdl, with kdl's features for each.

- miette, because kdl's error structs hold miette's `SourceSpan` and
  `Severity`, and only miette builds them, which the native layer needs
  to rebuild a `KdlError` or `KdlDiagnostic` for `debug` and the trait
  answers. It adds nothing to `Cargo.lock`, since kdl already locks it.
- serde, for `Deserialize`, `Visitor`, and `Serialize`, which `Data`
  implements. kdl does not re-export it. Turning on kdl's `serde` feature
  adds serde and serde_core to `Cargo.lock`, and ferro-serde's library asks
  serde for `derive`, which adds serde_derive and syn.

Declaring `v1` adds kdl 4.7.1 and its dependencies (miette 5,
miette-derive, thiserror, thiserror-impl, and once_cell) to
`Cargo.lock`. Only a build with `v1` uses them.

## Cargo features

kdl's features are `span` and `serde`, its defaults, and `v1` and
`v1-fallback` (`Cargo.toml:46-53`), with `kdlv1`, the feature Cargo makes
for the optional dependency, which only `v1` turns on and nothing is
gated on. By `cargo-features.md`'s sorting:

- `span` and `serde` are built in, on the dependency line, so no install
  option removes them. Each adds what Ruby reaches and excludes nothing.
  Other gems drop a crate's `serde` feature, because there it only adds
  serde's traits to the crate's types, which Ruby cannot reach; kdl's
  gates the `de` and `se` modules, functions a Ruby caller can use on
  Ruby's data.
- `kdlv1` is dropped.
- `v1` and `v1-fallback` change behavior, so the gem offers them at
  install. The gem's `v1-fallback` is `["v1", "kdl/v1-fallback"]`, since
  the gem's `v1` is what compiles `parse_v1` and its siblings: forwarding
  only to kdl's would leave kdl with `parse_v1` and the gem without it.
  CI checks `v1` on every system and `v1-fallback` on Linux alone
  ([`gate.md`](../../../../docs/contributors/design/gate.md), "The systems
  that check an option set").

The library is built with the installer's choice, so a process's one kdl has
it. A gem that uses the library builds with the same choice, from the record
that `extconf.rb` keeps with ferro-std's `LibraryFeatures`, and raises
`LoadError` once ferro-kdl has been installed with another
([`gems/std/docs/contributors/design.md`](../../../std/docs/contributors/design.md),
"The features a library was built with"). So with `v1-fallback` that gem's
Rust falls back to KDL 1 too, as every crate of a Rust program does once one
asks kdl for the feature. A precompiled gem holds the default build, so
whoever installs ferro-kdl with `v1` installs each gem that uses its library
from source.

Other ways to serve the three builds lost:

- **One library with `v1` for every build,** and only the Ruby methods left
  out of the default. `v1` changes what the default build does: `autoformat`
  of an entry with a kept format calls `ensure_v2` only with it
  (`src/entry.rs:184-185`).
- **A library for each choice,** under file names of their own. A gem built
  for one choice, beside a ferro-kdl of another, would put two copies of kdl
  and of its type records in a process, and each gem would refuse the other's
  documents.
- **kdl patched so that `v1` and the fallback are choices at run time.** No
  names would differ, but the gem would bind a kdl that isn't the release,
  and every default build would hold kdl 4.7.1 as well.
- **Neither feature,** the rule for a crate that gems share. Whoever installs
  the gem with `v1` today would lose it.
