<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-4.0
-->

# ferro-kdl

ferro-kdl binds kdl, the crate that reads and writes KDL documents and
keeps their formatting. This document explains the gem to the people who
change it: how its Ruby and Rust halves divide the work, why each
translation from Rust is the one it is, where the traps are, and what the
gem does not bind. The rules every gem follows are in
[`translation.md`](../../../../docs/contributors/design/translation.md); this document records how
ferro-kdl applies them and the cases they leave to the gem.

The gem was built in slices, each recorded on setdef/Ferro#273: reading
and printing a document, with the crate's error; the value types; the tree's
readers; the `&mut` API; the constructors and the formatting configuration;
the `de` and `se` modules; and the `v1` and `v1-fallback` features. "What the
gem binds" lists the result.

## Sources

The gem binds kdl 6.7.1, the latest release. Read the source Cargo
unpacks: run `cargo metadata --format-version 1` in `gems/kdl` and open
the directory of kdl's `manifest_path`. `gems/kdl/Cargo.lock` pins the
package's checksum (`082ddf81b2acd76fe04412655d17befedfff1837db772f8e74c38050d25ed670`),
and the gem's tests read the same unpacked directory for the test cases
kdl ships. magnus 0.9.4 and rb-sys 0.9.130 are the versions every Ferro gem
locks. Citations are `file:line` in kdl 6.7.1 unless they name another
crate.

kdl is `Apache-2.0` (`Cargo.toml:36`) and its `NOTICE` reads "kdl-rs,
Copyright 2020 Kat Marchán". So the gem's code is `Apache-2.0`, code and
prose derived from the crate sit between SPDX snippet markers that carry
`SPDX-SnippetCopyrightText: 2020 Kat Marchán`, and the gem ships the
crate's `NOTICE` byte for byte as `NOTICE`, with a `NOTICE.license`
beside it, since Apache-2.0 section 4(d) asks that a derived work carry
the notice. `test_gem.rb` compares the gem's copy with the crate's. kdl
reaches Ruby through miette's `SourceSpan`, `Severity`, and `LabeledSpan`,
and its `Diagnostic` trait, none of which kdl re-exports, so the Ruby API
refers to none of them ("Errors", "Diagnostic"). The extension depends on
miette 7.6.0 directly, for the reason "Errors" gives, and on serde 1.0.229,
for the reasons "Deserializing" and "Serializing" give.

## What the gem binds

Bound: `KdlDocument.parse`, `parse_v2`, `from_str`, `to_s`, `debug`, `==`,
`eql?`, `hash`, `dup`, `clone`, and the readers `nodes`, `get`, `get_arg`,
`iter_args`, `iter_dash_args`, `span`, `format`, `len`, and `is_empty`;
`KdlNode.parse`, `from_str`, and the readers `name`, `ty`, `span`,
`entries`, `entry`, `get`, `[]`, `children`, `format`, `len`, and
`is_empty`, with `to_s`, `debug`, `==`, `eql?`, and `hash`, and the
iterators `iter` and `iter_children`; `KdlDocument#each`; `KdlEntry.parse`,
`from_str`, and the readers `name`, `ty`, `value`, `span`, `format`, `len`,
and `is_empty`, with `to_s`, `debug`, `==`, `eql?`, and `hash`; the three
format types; `KdlError`; `KdlDiagnostic`; `KdlValue`; `KdlIdentifier`; and
`NodeKey`. Of the `&mut` API, the methods that change a value in place
("Changes"): on `KdlDocument`, `set_span`, `set_format`, `clear_format`,
`clear_format_recursive`, `autoformat`, `autoformat_no_comments`, `autoformat_config`, and
`ensure_v2`; on `KdlNode`, `set_name`, `set_ty`, `set_span`,
`set_children`, `clear_children`, `set_format`, `clear_format`,
`clear_format_recursive`, `autoformat`, `autoformat_no_comments`,
`autoformat_config`, `ensure_v2`, and `clear`; on `KdlEntry`, `set_name`, `set_value`,
`set_ty`, `set_span`, `set_format`, `clear_format`, `keep_format`,
`autoformat`, and `ensure_v2`. And the `&mut` accessors ("Borrows"):
`KdlDocument`'s `get_mut`, `get_arg_mut`, `nodes_mut`, and `format_mut`,
`KdlNode`'s `name_mut`, `ty_mut`, `entries_mut`,
`entry_mut`, `get_mut`, `children_mut`, `ensure_children`,
`format_mut`, `iter_mut`, and `iter_children_mut`, with the iterators
`EntryIterMut` and `ChildrenIterMut` they yield, and `KdlEntry`'s
`name_mut`, `value_mut`, `ty_mut`, and `format_mut`. And what edits a node's entries ("Editing entries"):
`KdlNode`'s `push`, `insert`, `remove`, `retain`, `sort_by`,
`sort_by_key`, and `IndexMut` (`[]=`), and `KdlEntry`'s `From` impls
(`KdlEntry.from`). And the constructors ("Constructors"): `KdlDocument.new`
and `.default`, `KdlNode.new`, `KdlEntry.new`, and `KdlEntry.new_prop`. And
the formatting configuration ("Formatting configuration"): `FormatConfig`
and `FormatConfigBuilder`, and `autoformat_config`. And `Debug` for the two
error types ("Errors"): `KdlError#debug` and `KdlDiagnostic#debug`. And
the crate's `de` module ("Deserializing"): `De.from_str`, which is
`de::from_str` read through `deserialize_any`, or into a type the caller
describes in serde's data model ("serde's data model"), and `De::Error`,
with `span`, `diagnostic`, `debug`, its `From<KdlError>` (`De::Error.from`),
and serde's provided constructors (`De::Error.missing_field` and its six
siblings, "De::Error").
And the crate's `se` module ("Serializing"): `Se.to_string` and
`Se.to_document`, which are `se::to_string` and `se::to_document` handed
Ruby's data or a value of a described type, and `Se::Error`, with `debug`
and serde's `custom` (`Se::Error.new`).
And miette's `Diagnostic` trait on the three types kdl implements it for
("Diagnostic"): `code`, `severity`, `help`, `url`, `source_code`, `labels`,
`related`, and `diagnostic_source` on `KdlError` and `De::Error`, and on
`KdlDiagnostic`, where `help` and `severity` are the class methods
`KdlDiagnostic.help` and `.severity`, since its fields have those names.
And std's `Error` on the four types that implement it ("std's Error"):
`source` and the deprecated `description` on each, and the deprecated `cause`
on `KdlDiagnostic`.
In a build with the `v1` feature ("Cargo features"), `parse_v1` on
`KdlDocument`, `KdlNode`, `KdlEntry`, and `KdlIdentifier`
(`src/document.rs:377`, `src/node.rs:352`, `src/entry.rs:218`,
`src/identifier.rs:111`), `KdlDocument.v1_to_v2` and `.v2_to_v1`
(`src/document.rs:386`, `:395`), `ensure_v1` on `KdlDocument`, `KdlNode`,
and `KdlEntry` (`src/document.rs:413`, `src/node.rs:373`,
`src/entry.rs:291`), and `Ferro::Kdl::FEATURES`. In a build with
`v1-fallback` ("Falling back to KDL 1"), every `parse` and the `from_str` of
all but `KdlNode` falls back to KDL 1.
The gem leaves out the six `From` impls from kdl 4.7.1's types, which are
impossible to bind ("Converting from kdl 4.7.1's types"). `detect_v1` and
`detect_v2` are `pub(crate)`, so they are outside the crate's public API
("Cargo features").

The gem's own code builds a wrapper around a native value with a private
`wrap` class method on each of the four classes, not with `new`, which is
the crate's constructor ("Constructors").

## How the halves divide the work

Ruby owns the public API (`lib/ferro/kdl`, with its RDoc and RBS in
`sig/`). The native layer (`ext/ferro_kdl/src`) defines `Native::Document`
and the functions on `Ferro::Kdl::Native`, which Ruby calls and which the
gem keeps private. `KdlDocument` is a plain Ruby class holding one
`Native::Document`, so Ruby builds every exception, where its class is
defined, and the native layer needs no Ruby class beyond the native values it wraps
(`Native::Document`, `Native::Node`, `Native::Entry`, `Native::Identifier`,
`Native::FormatConfig`, and `Native::FormatConfigBuilder`) and
`Native::Snapshot`, which copies one for another Ractor ("Ractors"). The
native functions that can fail answer the document, or `[input,
diagnostics]` for the crate's `Err`, and `KdlDocument.settle` raises the
`KdlError`. A function named `to_s`, `hash`, or `debug` on `Native` would
replace `Module#to_s`, `hash`, or `inspect` for the module, so each is
named for what it takes: `document_to_s`.

## Readers

The crate's readers answer `&` references into a tree, and the
translation table's struct row answers a frozen copy for each, deeply
(`translation.md`, "Structs, enums, and builders"). The native layer does
not clone what it reads. Nothing changes a tree that two places hold
("Changes"), so `Native::Document` and `Native::Node` hold the tree's
`Arc` and a path into it, the index of a node in each document on the way
down (`place.rs`), and a reader answers the place of what it reads:
`nodes` answers a `Native::Node` for each index, and `children` the
`Native::Document` at the node's path. A reader of a document 20,000
levels deep therefore costs a path, not a copy of the subtree, and
dropping what a reader answered drops no part of the tree.
A node parsed alone is the top of a tree of its own (`Root::Node`). An
equal copy would read, compare, and print the same, so a caller cannot
tell the shared place from a clone.

Ruby wraps each place in a frozen `KdlDocument` or `KdlNode`, and wraps
what the place holds in frozen values: an identifier in a frozen
`KdlIdentifier`, a format in its `Data` class with frozen Strings, and a
list of nodes in a frozen Array. So everything a reader answers is
shareable between Ractors, as `test_ractor.rb` shows. A reader answers the
crate's type whatever the receiver's class, since the native layer makes
the value (`translation.md`, the row for a method that derives a value from
an instance), and `KdlNode.parse` and `from_str` answer an instance of
their receiver, as `KdlDocument.parse` does.

`KdlDocument#get` calls the crate's `get` and finds the node it answers
by address among the document's nodes, rather than repeating its search,
so a crate release that changed which node `get` finds changes the gem's
answer with it.

`KdlDocumentFormat`, `KdlNodeFormat`, and `KdlEntryFormat` are `Data`
classes, by the public-field struct row, and keep `Data`'s `==`, `eql?`,
and `hash`, since the crate derives `PartialEq`, `Eq`, and `Hash` for each.
`debug` sends the fields to the native layer, which builds the struct and
formats it; `autoformat_keep` goes through `Arguments.boolean` first, since
magnus converts any Ruby object to a `bool` by its truth.

`Native::Entry` is an entry's place: the spot of its node and the entry's
index there, or the top of a tree that holds an entry parsed alone. A value
crosses as the `[tag, field]` pair `value.rs` reads, and Ruby makes the
frozen variant from it. `KdlNode#entry` and `#get` take what `NodeKey.from`
takes, by the `impl Into<NodeKey>` row, and, like `KdlDocument#get`, call
the crate's method and find the entry it answers by address.
`KdlDocument#iter_args` and `#iter_dash_args` answer `impl Iterator`, so a
plain `Enumerator`, by the iterator row, over the values the crate's
iterator yields when the method is called.

### Iterators

`KdlNode#iter` and `#iter_children` answer `EntryIter` and `ChildrenIter`,
which the crate defines with a derived `Debug` and no `Clone`, so each is an
`Enumerator` subclass named for it that adds `debug`, and whose `dup` and
`clone` raise `TypeError` (`translation.md`, the iterator rows). Each holds
the frozen copies of its items, taken when the method is called, and a
position. `next` and `peek` move along the copies as ferro-url's `Parse`
does, and `each` walks from the position without moving it, as a Rust `for`
loop over a used iterator yields what is left. `debug` asks the native layer
for the crate's iterator over the node, advanced past as many items, and
formats it, so the text is Rust's `EntryIter(Iter([...]))` or
`ChildrenIter(None)` where the iterator stands. A Rust test pins the shape
of those texts.

`KdlDocument#each` is the crate's `IntoIterator`, which yields owned nodes
and uses the document up (`src/document.rs:554-561`). The Ruby nodes are
copies that the caller owns, unfrozen, so nothing is taken from the
document, and `each` leaves it as it was, as `From<Url> for String`
consumes nothing in ferro-url (`translation.md`, the row for a `From` impl
into a type of Rust's standard library). Without a block it answers a plain
`Enumerator`, since `vec::IntoIter` is std's. `KdlDocument` does not include
`Enumerable`, as ferro-global_hotkey's receiver does not: the crate gives
the document no iterator methods of its own.

The four classes are `Ferro::Kdl::EntryIter`, `ChildrenIter`,
`EntryIterMut`, and `ChildrenIterMut`, because kdl 6.7.1 defines them in
`node.rs` (`src/node.rs:482-525`) and re-exports them at its root with
`pub use node::*` (`src/lib.rs:194`): a Rust caller names `kdl::EntryIter`
and never a path through `KdlNode`. Crate fidelity, the first tier of
AGENTS.md's design precedence, rules out a namespace the crate lacks, so
`KdlNode` has no constant for any of them and the gem defines no alias.

Another Ractor is refused an iterator, as the rows for a value without
`Clone` have it: Ruby 4.0 copies no `Enumerator`, and Ruby 4.1 copies one
only through a Marshal hook, which none of the four iterator classes
defines, `EntryIterMut` and `ChildrenIterMut` ("Iterating with a loan")
included.
`test_ractor.rb` shows it.

### Index

`KdlNode#[]` is the crate's `Index<usize>` and `Index<&str>`
(`src/node.rs:781-801`): an Integer reads an argument and a String a
property, and any other class, a `NodeKey` included, raises `TypeError`,
since the crate has no `Index` for a `NodeKey`. Each impl panics where
`get` answers `None`, so the gem calls `get` and raises instead, with the
panic's text: `IndexError` ("Argument out of range.") for an argument the
node does not have, and `KeyError` ("No such property.") for a property,
with the node as its `receiver` and the String as its `key`, as
`Hash#fetch` sets them. The error rule names `ArgumentError` and
`RangeError` for a refused panic, the classes Ruby raises for a bad
argument; an index or a key the receiver lacks is the failure `Array#fetch`
and `Hash#fetch` raise `IndexError` and `KeyError` for, so the rule names
those classes for it (`translation.md`, "The error rule"). `entry.rs`
holds both texts, and its Rust tests drive the real panics to pin them.

## Changes

The crate's methods that take `&mut self` and answer `()`, such as
`set_name` and `autoformat`, change the receiver in place and answer
`nil`, by the translation table's row for them (`translation.md`,
"Structs, enums, and builders"). A setter takes what the crate's
`impl Into<T>` parameter takes ("Conversions") and stores a copy, as the
table's writer rule has it, so a `KdlDocument` passed to `set_children`
stays the caller's to change. A frozen document, node, or entry refuses
every change: the Ruby class raises `FrozenError` with itself as the
`receiver`, and the native function refuses a frozen native value through
magnus's `check_frozen` as well, so no Ruby object that shares a frozen
native value can reach it.

`KdlEntry#set_value` changes the value and not the text a parsed entry
keeps for it in its format's `value_repr`, which `Display` prints while
there is a format (`src/entry.rs:404-448`), so the entry prints the old
value until `clear_format` or `autoformat`. That is the crate's behavior,
and the RDoc of `set_value` says so, as `KdlIdentifier#set_value`'s does
for its `repr`.

### How a change reaches a tree

Each native object holds its place behind a `Mutex` (`Held`,
`place.rs`). A reader takes a clone of the place, the tree's `Arc` and a
path, and reads through it with the lock released, so a print that runs
without the GVL keeps the tree it started with. A change runs on a tree
that the object holds alone, at its top. When anything else holds the
tree (a reader's copy, a `dup`, a print without the GVL), or the
object's place is inside a tree (a node that `KdlDocument#each` yielded),
the change first clones the value at the place into a tree of its own,
and changes that. This is the copy on write of ferro-usage_lib's `Held`,
with the place added. So nothing changes a tree two places hold: what a
reader answered keeps the value it read, a copy changes apart from its
original, a print never sees a change, and a frozen native value can be
shared between Ractors.

A run of changes copies the tree once at most. The trap is a reader's
copy that is still alive, which the garbage collector frees only when it
runs: the next change after it copies the whole tree again, so code that
alternates a reader of a large document and a change to it copies the
document each time. The copy is the cost of giving the reader a value
that does not change; cloning in every reader instead would make each
read cost a copy of what it reads, which a read of a document 20,000
levels deep cannot afford ("Readers").

The lock is held only while a place is cloned or replaced and while kdl
changes the tree, and nothing of Ruby's runs under it. A change keeps
the GVL, as `debug` does ("The GVL"): releasing it while holding the
lock would let another Ruby thread wait for the lock with the GVL held,
while the change waits for the GVL to return.

### The levels of a changed tree

`Tree` counts the levels its document nests when it is made, and the
calls that recurse trust the count to choose the calling thread's stack
or a large one ("Stack overflow"). So each change says how far it
reaches (`Reach`). A flat change touches one value and nothing it nests,
such as `set_span` or an entry's `set_value`, and runs on the calling
thread. A deep change recurses over the levels (`autoformat`,
`clear_format_recursive`, `ensure_v2`) or replaces or drops what nests
(`set_children`, `clear_children`, whose old children kdl drops
recursively), so it runs on the large stack when the tree is deep, and
the tree counts its levels again afterwards, whether kdl finished or
panicked part of the way through. A tree that a change nested more
deeply than the count says would otherwise print on a Ruby thread's
1 MiB stack and end the process; `test_stack.rb` and `place.rs`'s Rust
tests pin both. The clone a change makes of a shared value, and the copy
`set_children` takes of its argument, run on the large stack too, since
`Clone` recurses. A copy of an argument, or of what a block had, is made
before the check that can refuse the change, so it stays in a `Tree`
until the change takes it out to store it ("Dropping a document"): a
change that a loan or a frozen receiver refuses drops the copy without
recursion on the calling thread, where kdl's `Drop` of a copy 12,000
levels deep would overflow a Ruby thread's stack (`test_stack.rb`).

A change can nest a tree more deeply than any parse could, one level at
a time, and a tree deeper than the 256 MiB stack holds ends the process
when it is printed, as a parse of one would ("What still ends the
process").

## Borrows

The crate's `&mut` accessors lend a place inside a value until the
reference goes out of scope. The decision on setdef/Ferro#273 binds each
as a method that takes a block, the reference's scope, and sorts them by
what Ruby holds the place as:

- A place the gem wraps in a class, or a `Vec`, lends a copy that is the
  caller's, unfrozen, an Array of copies for a `Vec`, and the gem stores
  the copy in the place when the block ends, however it ends, and
  freezes it: `KdlDocument`'s `get_mut` and `nodes_mut`, `KdlNode`'s
  `name_mut`, `entries_mut`, `entry_mut`, and `ensure_children`, and
  `KdlEntry`'s `name_mut` and `ty_mut`.
- A place Ruby holds as a frozen value, a `KdlValue`, a format's `Data`
  class, or an `Option<T>` the crate lends whole, yields that value and
  stores what the block answers: `KdlDocument`'s `get_arg_mut` and
  `format_mut`, `KdlNode`'s `ty_mut`, `get_mut`, `children_mut`, and
  `format_mut`, and `KdlEntry`'s `value_mut` and `format_mut`.

`KdlNode::ty_mut` lends `&mut Option<KdlIdentifier>` (`src/node.rs:108`)
and `KdlEntry::ty_mut` lends `Option<&mut KdlIdentifier>`
(`src/entry.rs:106`), so the node's is the second kind, whose block can
answer `nil` to remove the annotation, as Rust assigns `None`, and the
entry's is the first, which answers `nil` without calling the block where
there is none. Without a block each accessor answers a frozen copy, as a
reader does, so `node.entries_mut.push(entry)` raises `FrozenError`
instead of changing a copy that is then lost.

These choices inside the decision were made while building it:

- The method answers what its block answers, as `File.open` and
  ferro-url's `path_segments_mut` do; Rust's accessor answers the
  reference, which has no Ruby counterpart once the block ends.
- A value the block answers for a frozen-value place must be of the
  place's class, or `nil` where the place is an `Option`, since Rust's
  assignment through `&mut` takes exactly that type and converts nothing:
  `node.get_mut(0) { 2 }` raises `TypeError` and stores nothing. A block that raises
  or breaks has answered nothing, so nothing is stored.
- A copy that cannot be stored, an Array with an item that is not a
  `KdlEntry`, stores nothing and raises `TypeError`, unless the block is
  already raising, whose exception goes on unchanged.
- The copy is frozen deeply once stored, items and their native values
  included, so an entry the caller put into the Array is frozen too, as
  Rust's move into the `Vec` leaves the caller nothing to change. A copy
  that is not stored is not frozen ("The loan").
- `ensure_children` makes the children before it lends them, as the
  crate's does, so it changes the node without a block too, and raises
  `FrozenError` on a frozen node either way.
- A frozen receiver refuses a block with `FrozenError`, since the block
  would change it; without a block the accessor is a reader and answers.

### Iterating with a loan

`KdlNode::iter_mut` and `iter_children_mut` (`src/node.rs:533-536`,
`:544-548`) return `EntryIterMut` and `ChildrenIterMut` (`:493-502`,
`:515-524`): public types with a derived `Debug`, `Iterator::next`, and no
`Clone`, which hold `&mut` to the node while they live. A Rust caller
calls `next`, stops early, uses adapters, and prints one with `{:?}`. Ruby
cannot see an iterator's life end: an iterator kept after the call would
leave the node lent until the caller reached `StopIteration`, and an
abandoned Enumerator's paused Fiber never runs its `ensure`. So each method
takes a block, the iterator's life, as Rust's scope is, and yields the
iterator to it once: `EntryIterMut` and
`ChildrenIterMut`, `Enumerator` subclasses by the translation
table's row for an iterator type with a `Debug` of its own, which add
`debug` and nothing the crate lacks. The method answers what the block
answers, as the `&mut` accessors do. Without a block each answers what
`iter` and `iter_children` answer, frozen copies, as a `&mut` accessor
without a block is a reader. The crate has no test of either method.

The node is lent once for the whole block, through the loan below, so a
change to it from the block or another thread raises `RuntimeError` naming
`iter_mut` or `iter_children_mut` until the block ends, however it ends,
and no item moves from the index it is lent from. Each item the iterator
gives is a copy in a tree of its own, which the caller owns, unfrozen, and
which the gem stores in its place, frozen, once it stops being the current
item, by a store that keeps the loan (`Loan::Kept`):

- `next` stores the item it gave before, then lends the following one, or
  raises `StopIteration` at the end, so the last item is stored by a
  `next` that finds nothing more as well as by the block's end.
- `each` stores each item when that call of its block ends, a `break`
  included. It walks from where the iterator stands and moves it, as a
  Rust `for` loop over `iter.by_ref()` does, so a second `each`, or a
  `next` after it, finds what is left, and no item is lent twice.
  Enumerable's methods go through `each`, so one that keeps items past
  their call, such as `to_a` or `each_slice`, keeps frozen copies.
- `peek` lends the item `next` answers next, the same object, so a change
  to it before `next` is kept. Rust's `Peekable` takes an item from the
  iterator to show it, so `debug` counts a peeked item as taken.
- The block's end, however it ends, stores the current item and a peeked
  one, and uses the iterator up.

The block's end stores the item the iterator gave last because no later
`next` stores it when the caller stops early: a design that wrote each
item back only at the following `next` dropped that change, and lost for
it. Lending and releasing the node for each item lost too: another
thread's change between two items shifted the indexes, which lent one
item twice or skipped one. Yielding each item to the block in turn, the first
build of the block form, kept both cases fixed but left `EntryIterMut`,
`ChildrenIterMut`, and their `Debug` without a Ruby counterpart, so the
gem failed the 1.0.0 test (setdef/Ferro#273). Storing every item only at
the block's end was the other way to keep a change made to an item after
the next one is taken, as Rust's borrow allows; it held every copy until
the block ended and left the node reading items the caller had already
finished with as they were before, so an item is stored once it stops
being current, and a later change to it raises `FrozenError` rather than
being lost.

`rewind` raises `TypeError` ("can't rewind ...: kdl's EntryIterMut yields
each item once"). Rust's iterator cannot go back, and an `Enumerator`'s
`rewind` starts over, which here would lend an item a second time in one
loan. A `rewind` that stored the lent items and stayed where it stood would
answer as if it had gone back. The translation table's row says the
subclass keeps `rewind`, as `EntryIter`'s re-reads its frozen copies; a
mutable iterator is the case it does not cover. `size` answers `nil`, as
`Enumerator#size` does, since the crate's iterator has no exact size.

`debug` is the crate's `Debug` text where the iterator stands: the native
layer gives a node of its own a copy of the entries, or of the children,
calls the crate's `iter_mut` or `iter_children_mut` on it, advances it
past every item lent, and formats it (`node.rs`), so the text is
`EntryIterMut(IterMut([...]))`, `ChildrenIterMut(Some(IterMut([...])))`, or
`ChildrenIterMut(None)`, with the items the node holds, which nobody has
changed yet. A Rust test compares it with the crate's own iterator over
the node, advanced as far.

`Lending` (`lib/ferro/kdl/internal/lending.rb`) holds what the iterator has
lent: its position, the current item, a peeked one, and whether the block
has ended. Each step takes its lock, so two threads that move one iterator
at once each get an item of their own, and none runs the caller's code
under it. Each step also runs inside `Thread.handle_interrupt(Object =>
:never)`, as the loan's do, so an item taken from the current place is
stored in the same step, and an asynchronous exception arrives after the
store rather than between the two, where the item would be neither lent
nor stored. The loan ends once, as for every accessor: the stores keep it,
and the accessor's `ensure` releases it after the block's end has stored
what is lent and marked the iterator used up, in a step of its own.

After the block every method raises `IOError`
("Ferro::Kdl::EntryIterMut consumed by KdlNode#iter_mut"), in
the words of the gem's other used-up values, as the consumed-value row
has it for a value Rust has moved out of reach. `next`, `peek`, `rewind`, `size`, `feed`, and `debug` check it, and
so does the generator `each` runs, which `Enumerator#with_index` and its
siblings call without `each`. `inspect` stays Ruby's. A block that never
ends keeps the node lent, as "The loan" says of `enum_for(:iter_mut).next`.
A Fiber over the iterator's `each` that the caller abandons inside the
block never ends its call, so the item it gave stays current and the
block's end stores it, and resuming the Fiber afterwards raises `IOError`.

A frozen iterator cannot move, as a frozen `Enumerator`'s `next` raises
`FrozenError`: `next`, `peek`, and `each` raise `FrozenError` naming it.
Its state lives in `Lending`, not in the iterator, so the block's end
still stores what a frozen iterator lent. A store into a node frozen
during the block raises `FrozenError`, as "The loan" has it, and leaves
the item unfrozen; a `next` whose store is refused lends nothing.
`dup` and `clone` raise `TypeError`, and another Ractor is refused the
iterator, as for `EntryIter` ("Iterators"). `iter_children_mut`'s store
changes a child, so it reaches deep like `nodes_mut`'s.

### The loan

While a block runs, its lender refuses every other change with
`RuntimeError`, as the decision has it, from any thread: a change made
during the block would otherwise be lost when the copy is stored over it.
The loan lives in the native value's state, beside the place, under the
same lock as every change (`Held`, `place.rs`), so a check in Ruby that a
thread switch could separate from the change does not decide it. The
accessor lends the place, reads the copy, yields it, and stores it
through a function that changes the place and ends the loan under one
lock (`Loan::Ends`), so no change can come between the block's end and
the store. `ensure_children` makes the children and starts its loan
under one lock too (`Loan::Starts`). The message names the accessor,
`can't change the receiver of Ferro::Kdl::KdlNode#entries_mut during its
block`. A second accessor on the lender is a change, and is refused.
Reading the lender is not a change, and reads it as it was before the
block, as a frozen copy a reader answered does. In a nested edit each
lender refuses changes until its own block ends, which Ruby's stack of
blocks ends inner first, as Rust's borrows end.

A loan ends exactly once. A store ends it only once the store is done, so
a store that fails, as a copy of another class does, leaves the loan to
the accessor, which releases it in `ensure` unless its store completed
(`Loan`, `lib/ferro/kdl/internal/loan.rb`). Ruby delivers an
asynchronous exception, from `Thread#raise`, `Thread#kill`, `Timeout`, or
Ctrl-C, at almost any point, so the accessor starts the loan and marks it
started, runs each store and marks it done, and releases a loan still
open, each inside `Thread.handle_interrupt(Object => :never)`: such an
exception waits until that step is done and arrives after it, with the
loan ended by the store or released. One that arrived between the loan's
start and the `ensure` that releases it would leave the lender refusing
every change for good, and one between a store and its mark would leave
the release to end a loan another thread had started since. The block
itself runs with the caller's handling of such exceptions. A block
that never ends cannot release its loan: one suspended in a Fiber that is
never resumed, as `enum_for(:iter_mut).next` leaves it, or a sort whose
comparison suspends in an `Enumerator`'s Fiber, keeps the lender refusing
changes for as long as the lender lives, since Ruby runs no `ensure` of an
abandoned Fiber. The RDoc says so.

A store first checks that the Ruby receiver is not frozen, so a block
that freezes its lender, as `Ractor.make_shareable` does, raises
`FrozenError` naming the lender and stores nothing, as `Array#map!`
raises for an Array frozen during its block, unless the block is already
raising, whose exception goes on unchanged. The copy is frozen only once
it is stored: a copy refused with `TypeError` or `FrozenError` is left as
the block left it, so an object of the caller's that the block put in a
lent Array is never frozen by a store that refused it. The native values
a store reads are the exception, and freeze just before the read, once
the copy is known to be storable (`Owned.hold`, `Owned.hold_all`, which
checks an Array's items first): another thread holding the copy could
otherwise change it between the store's read and the freeze, and the
frozen copy would read what the node does not hold.

The copies `get_mut`, `nodes_mut`, `entries_mut`, `entry_mut`, and
`ensure_children` lend are each in a tree of their own from the start, so the node's tree is not
shared while the block runs, and the store changes it in place rather
than copying it ("How a change reaches a tree"). The store clones the
copy into the place, so the frozen copy keeps reading what it held.

A copy of a node, which `get_mut` and `nodes_mut` lend, and the store
of one recurse over its levels, so both run on the large stack when the
tree is deep, and the store recounts the document's levels ("The levels
of a changed tree").

`test_compliance.rb` runs the crate's own compliance test as the crate
runs it (`tests/compliance.rs:117-230`): it normalizes each of the
suite's documents with an expected file through `nodes_mut`,
`ensure_children`, `children_mut`, `entries_mut`, `value_mut`, and
`name_mut`, and compares the text with the expected file, so every
store is checked against what Rust's references change. The crate's
`examples/insert-node.rs` says in a comment that `autoformat` keeps a
node's comment, but kdl 6.7.1 drops it, which a Rust test in `node.rs`
pins, and `test_borrows.rb` expects what the crate prints.

Another Ractor sent a lender during its block gets a copy through
`Native::Snapshot`, which holds the place and no loan, so the copy
changes freely and the sender's block stores into the sender's value
alone (`test_ractor.rb`).

## Editing entries

`push` and `insert` take an `impl Into<KdlEntry>`, which the conversion
row reads as what `KdlEntry.from` takes: `KdlEntry`'s two `From` impls
(`src/entry.rs:450-467`), a value for an argument and a `(K, V)` tuple,
which a Ruby caller writes as a two-item Array, for a property, besides
a `KdlEntry` itself. The decision on setdef/Ferro#273 binds
`KdlEntry.from` with them. An Array of another length raises
`ArgumentError`, as the tuple row has it.

`insert` and `remove` panic for some inputs (`src/node.rs:603`, `:615`,
`:628`, `:719`), and the gem refuses each first with its text, by the
error rule: `ArgumentError` for a name that does not fit (`Property name
mismatch`, and a property under an Integer key), `IndexError` for an
index past the arguments. The check runs under the same lock as the
change, on the entries the change would see (`edit.rs`), and the Rust
tests drive each real panic to pin its text. `IndexMut<usize>` panics
where `Index<usize>` does, and is refused as `[]` is; `IndexMut<&str>`
adds a missing property, as the crate's does. `[]=` takes exactly a
`KdlValue`, the type `IndexMut` lends, as the decision has it.

`remove` with a String compares the key, a `KdlIdentifier` made from the
String, with each property's name by `KdlIdentifier`'s `PartialEq`,
which compares the written text as well as the value
(`src/identifier.rs:17-22`). A parsed name keeps its text and the key
has none, so the crate finds a parsed property only once its name's
format is cleared. The gem keeps that, and its RDoc says so.

`retain` and the sorts call the block from inside the crate's call, and
the block may read the node, so neither runs Ruby under the node's lock.
`retain` lends the node, asks the block about each frozen entry in
order, and then runs the crate's `retain` with those answers, since
`Vec::retain` visits each element once, in order. The sorts run the
crate's `sort_by` and `sort_by_key` on a copy of the entries in a node of
the gem's own, with each entry's index as its span's offset, so the
comparison finds the Ruby entry it stands for wherever the sort has
moved it; the spans go back before the sorted entries return to Ruby,
which stores them as `entries_mut`'s store does, after the same check
that the node was not frozen during the block ("The loan"). A block's
error, or a
`break`, stops calling Ruby, answers `Equal` from then on, and is raised
once the sort returns, and nothing is stored. The comparison's answer is
read as `Array#sort` reads its block's answer, by Ruby's own `rb_cmpint`,
so a Float or a Rational sorts as an Integer does and `nil` raises
`ArgumentError` in the words of the Ruby that runs it (`translation.md`,
the row for a closure answering `Ordering`). A sort's key compares by
Ruby's `<=>`, whose answer is read the same way, as `Array#sort_by`
compares keys. `rb_cmpint` can raise, so the native layer calls it under
`rb_protect`, in an `unsafe` block whose `SAFETY` comment cites both.

std's sort panics for some comparisons that are not a total order
(`user-provided comparison function does not correctly implement a
total order`). No check before the sort can find one, so by the error
rule's fourth bullet the caught panic, known by its whole text, raises
`ArgumentError` with it. The gem catches that panic without printing it,
through a panic hook that stays silent inside `quietly` (`lib.rs`), as
ferro-time's does, and prints every other panic as Rust's default hook
would. `quietly` puts back the setting it found, so a sort called from
inside another's comparison leaves the outer sort quiet, and each call
into Ruby from a comparison runs with the hook printing (`loudly`), since
that Ruby code can run anything on the thread, another Fiber's code
included, and no panic there is the one `quietly` expects. std finds only some such comparisons, so a Rust test and a Ruby
test try seeded comparisons until one panics.

## Constructors

`KdlDocument.new` and `.default` (kdl 6.7.1 `src/document.rs:59` and `:46`),
`KdlNode.new` (`src/node.rs:56`), `KdlEntry.new` (`src/entry.rs:43`), and
`KdlEntry.new_prop` (`:131`) are the crate's constructors, and each answers
an unfrozen instance of its receiver, a subclass included
([translation.md](../../../../docs/contributors/design/translation.md), the row for a class method that makes
a value). `new` is Ruby's `Class#new` with an `initialize` that calls the
native constructor, so a subclass reaches it with `super`. `new_prop` and
`default` are class methods. The crate has no `Default` for `KdlNode` or
`KdlEntry`, so neither gem class has a `default`.

A parameter that is `impl Into<T>` takes what `T.from` takes, as the
decision for values and identifiers has it: `KdlNode.new(name)` takes a
String or a KdlIdentifier, `KdlEntry.new(value)` what `KdlValue.from`
takes, and `new_prop(key, value)` both. `KdlEntry.from` is these two, with
its Array form calling `new_prop`.

The gem builds its own wrappers around native values with a private `wrap`
class method on each of KdlDocument, KdlNode, KdlEntry, and KdlIdentifier.
It allocates an instance of the receiver and holds the native value without
calling `initialize`, so `new` is free to be the crate's constructor, and
each class answers a subclass's instance the same way. `EntryIter`,
`ChildrenIter`, `EntryIterMut`, and `ChildrenIterMut` keep a private `new`,
since the crate has no constructor for any of them.

## Formatting configuration

kdl's `FormatConfig<'a>` (`src/fmt.rs:3-21`) is `#[non_exhaustive]`, with
four public fields and a derived `Debug` and no `Clone` or `PartialEq`,
and `FormatConfigBuilder<'a>` (`:37-112`) is an owning builder with a
derived `Debug` and `Default`. Both are `Send` and `Sync`, which
`format_config.rs` asserts at compile time. A struct that is
`#[non_exhaustive]` and that the crate takes back into itself is a class
that wraps the native value, with a reader and a writer for each public
field, as the translation table's row for it has it, so `FormatConfig` has
`indent_level`, `indent`, `no_comments`, and `entry_autoformate_keep`, the
last spelled as the crate spells it, and `=` writers for the same four.
`FormatConfig.default` is `Default` and answers an instance of its receiver
(the row for a class method that makes a value), `FormatConfig.builder`
answers a `FormatConfigBuilder`, and `debug` is the crate's `Debug` text.
The crate has no `new` for it, so `FormatConfig.new` and `allocate` are
private.

`FormatConfigBuilder` is the owning-builder row: `new` (with `initialize`,
as the constructors have it), `default`, the six setters, `build`, and
`debug`. Each setter changes the builder and answers it, `build` uses it up,
and a later call on the used builder, `debug` included, raises `IOError`
"Ferro::Kdl::FormatConfigBuilder consumed by build", as arboard's builders
do. A frozen builder is not used up, as the consumed-value row has it, and
every setter raises `FrozenError`. A `maybe_*` method takes `nil` for
`None`, where `nil` keeps what the builder holds. The builder has no method
for `entry_autoformate_keep`, so a builder cannot set it, and the writer is
the way. Each parameter takes the crate's type and no conversion: an
`indent_level` is an Integer (a Float raises `TypeError`, as the index of a
`NodeKey::Index` does), a Boolean is `true` or `false`, and an `indent` is a
String read as UTF-8 text.

The native values own the four fields (`Native::FormatConfig` and
`Native::FormatConfigBuilder`, one `Fields` struct), since the crate's
struct borrows its `indent`, which Ruby cannot, and a struct literal of it
is closed to code outside the crate. A call that needs the crate's value
builds it with the crate's own builder, and sets `entry_autoformate_keep`
by assignment to the public field. Each builder method that Ruby calls runs
the crate's method on a builder made of the held fields, and holds what it
builds. Nothing changes a native value once it is made: a writer makes a new
one and the Ruby object holds that, as `KdlIdentifier` does, so a frozen
native value is shareable between Ractors.

Neither type has `Clone`, so `dup` and `clone` raise `TypeError`
("can't copy Ferro::Kdl::FormatConfig: kdl's FormatConfig is not Clone"),
and `==`, `eql?`, and `hash` are Ruby's identity, by the equality rows.
Ractors follow the row for a value that is `Send` and `Sync` and not
`Clone`: another Ractor is refused an unfrozen one, with the `TypeError` of
`initialize_copy` on Ruby 4.0, and with `Ractor::Error` on Ruby 4.1, which
copies a plain object field by field and refuses a typed data object with
no Marshal hook, which the unfrozen native value is. `freeze` freezes the
native value too, so a frozen one is shareable (`frozen_shareable`) and
another Ractor gets the object itself. `NotClone`, a private module, holds
the `freeze` of both classes, each of which defines its own
`initialize_copy`, and `Init_` resolves magnus's class lookup for both native types.

`FormatConfig.default` and `FormatConfigBuilder.new` and `.default` take
their defaults from the crate (`FormatConfig::default`,
`FormatConfigBuilder::new`, `FormatConfigBuilder::default`), and a Rust test
pins the default and ports the crate's `builder` test (`src/fmt.rs:157-174`).

### autoformat_config and the indent level

`KdlDocument#autoformat_config` and `KdlNode#autoformat_config`
(`src/document.rs:253`, `src/node.rs:277`) are the `&mut self` row: they
change the receiver, answer `nil`, take a `FormatConfig` (`TypeError` for
anything else, a `FormatConfigBuilder` included), and reach deep, so they
run on the large stack ("The levels of a changed tree").

`indent_level` is a `usize` the crate repeats the indent for, with no limit.
The gem refuses only the input kdl panics on. `src/node.rs:319` formats the
children of a node at `indent_level + 1`, which panics in a build that
checks overflow, and wraps to zero in the release build the gem ships, where
the level is `usize::MAX`. The gem counts the most levels of nodes with
children that the receiver nests, and where adding that many to
`indent_level` passes `usize::MAX` it raises `RangeError` with the
panic's text, `attempt to add with overflow`, and changes nothing (the
error rule's `RangeError` and verbatim text). A Rust test drives the real
panic on a node with no format, whose children it formats at the largest
level, and a second pins the boundary for one to three levels, so the count
is where kdl panics and nowhere else. Ruby tests reach both sides of the
boundary on a tree with no formats, which kdl formats at once at any level
that its addition allows.

A level short of that is not refused. The crate writes the indent once per
level for the leading text of each node and for the closing brace of a node
with children, so a large level uses memory in proportion to the level times
the indent's length, and an empty indent writes nothing that many times,
which runs about as long as the level. A level kdl can add one to and no
machine's memory holds ends the process: the loop grows a `String` one
`push_str` at a time until an allocation fails, and Rust aborts on that
(measured with `String::reserve(1 << 50)`: "memory allocation of
1125899906842628 bytes failed", `SIGABRT`). The RDoc says so. A refusal of
that case would be a limit the crate lacks. kdl's other panic here, a
"capacity overflow" when the repeated indent passes `isize::MAX` bytes, is
not reachable: the buffer grows by doubling, so an allocation fails first
(`String::reserve(usize::MAX)` is the only call that raises it), and the gem
does not refuse it.

A parsed document with children, at `usize::MAX`, is refused before it
repeats the indent `usize::MAX` times, which kdl would otherwise do first.

## Errors

kdl returns a `KdlError`, a struct with public fields, in `Err`
(`src/error.rs:36-43`), so the error rows of the translation table apply
to it as an exception: `Ferro::Kdl::KdlError < StandardError`, with the
crate's `Display` text as its message (`:45-49`) and a reader for each
field. Its `==` compares the fields, as the derive does, and not as
`Exception#==` does. kdl derives no `Hash`, so `eql?` and `hash` stay
Ruby's. `KdlError.new(input:, diagnostics:)` builds one from the fields,
as Rust code builds one with a struct literal.

`KdlDiagnostic` (`:67-86`) has public fields and the crate never returns
it in `Err`, so it is a `Data` class, not an exception, with the crate's
`Display` as `to_s` (`:88-96`). It derives `PartialEq` and `Eq` without
`Hash`, so `==` is `Data`'s, and `eql?` and `hash` are Ruby's identity
(`HashByIdentity`).

A diagnostic's `input` is the error's `input`, the same frozen String.
kdl's parser builds every diagnostic from one `Arc<String>`
(`src/v2_parser.rs:46-58`), so the native layer sends the text once.
`KdlError.new` takes any input per diagnostic, as the Rust struct does,
and a diagnostic built by hand can name another text. Each field of the
error, of a diagnostic, and of the three format classes is checked for its
class where the value is made (`Arguments.typed`, `.text_or_nil`, `.texts`),
since Rust's type checker takes only a value of the field's type and
Ruby's `Data` holds any: the error rule's breach of Ruby's own rules, a
wrong type, raises `TypeError` at once, where the value would otherwise be
negated or fail later in `debug` with a `NoMethodError`.

The `span` is miette's `SourceSpan`, an offset and a length. The gem
answers a Range of byte offsets, `offset...offset + length`, which
`String#byteslice` reads, and gives no class named for a miette type,
since kdl does not re-export it and a gem binding miette would own the
name. kdl's field comment says the offset counts characters
(`src/error.rs:72`), but the parser counts bytes, as the span test kdl ships
shows (`src/document.rs:953-1079`, which slices the input by bytes around
a multibyte character), and `test_errors.rb` pins the bytes with an
emoji before the fault. The `severity` is miette's `Severity`, read by
its `Debug` text, which for a fieldless enum is the variant's name, so the
gem answers `:Advice`, `:Warning`, or `:Error` without naming the type
(miette 7.6.0 `src/protocol.rs:186-198`). Symbols do not order as the
variants do; the RDoc says so. The parser gives every diagnostic
`Severity::Error` (`src/v2_parser.rs:58`).

The crate gives both types miette's `Diagnostic` trait, which the gem
binds on each ("Diagnostic").

Both types derive `Debug` (`src/error.rs:36`, `:67`), and the derive
prints miette's `SourceSpan` and `Severity`. So `debug` needs the value
back in Rust. The native layer rebuilds the crate's struct from the Ruby
fields and formats it (`ext/ferro_kdl/src/error.rs`), rather than holding
the crate's error beside them, so a `KdlError` made by hand has `debug`
too, and the text is Rust's for whatever the fields hold. The span's
numbers go to the conversion `set_span` already uses (`span.rs`).
Code builds a `Severity` only by its variant's path (miette 7.6.0
`src/protocol.rs:186-198`), and a symbol that is none of the three
variants' names raises `ArgumentError`.

That is the reason for the one dependency the extension adds beyond kdl,
magnus, and rb-sys: miette, at `=7.6.0`, the version `Cargo.lock` locks for
kdl, with `default-features = false`, as the dependency line in kdl's
`Cargo.toml` has it.
Nothing but miette builds a `SourceSpan` or a `Severity`, and kdl does not
re-export either. It adds no crate to `Cargo.lock` (39 packages before and
after; `cargo tree` gains only the edge from `ferro_kdl` to miette), and
it shows nowhere in the Ruby API.

A `KdlError` with no diagnostics can exist: `try_parse` returns one when
the parser answers no value and no error (`src/v2_parser.rs:34-39`). No
input is known to do it, and `KdlError.new(input:, diagnostics: [])` makes
one.

### Diagnostic

kdl implements miette's `Diagnostic` trait for `KdlError`, `KdlDiagnostic`,
and `de::Error` (`src/error.rs:52-62`, `:99-118`, `src/de.rs:287-313`):
the eight methods miette's handlers read to render a report (miette 7.6.0
`src/protocol.rs:20-70`). The gem binds them on the three classes, by the
translation table's row for a trait of another crate, and renders no
report, as kdl renders none. What each answers:

| Method | `KdlError` | `KdlDiagnostic` | `De::Error` |
|---|---|---|---|
| `code`, `url`, `diagnostic_source` | `nil` | `nil` | `nil` |
| `severity` | `nil` | the field (`KdlDiagnostic.severity`) | `:Error` |
| `help` | `nil` | the field (`KdlDiagnostic.help`) | `nil` |
| `source_code` | `input` | `input` | the text parsed, or `nil` |
| `labels` | `nil` | the span, labeled `label` or `here` | the span, if any, labeled with the first diagnostic's `label`, `nil` included |
| `related` | each diagnostic | `nil` | each diagnostic of the parse, or `nil` for none |

The native layer calls all eight methods on the crate's value and answers
them at once (`diagnostic.rs`): on the `KdlError` or `KdlDiagnostic` it
builds from the Ruby fields, as `debug` does, and on a `de::Error` when it
is made, beside its `Debug` text. So every answer is the crate's, the
trait's defaults included, and a release that changes an impl changes the
gem's answer with it. Ruby, which holds the fields, could have computed
the answers itself, `label || "here"` among them, but that repeats rules
the crate could change, and Ruby holds no fields of a `de::Error`. The
Rust tests in `diagnostic.rs` pin each impl's answers and port kdl's
`kdl_error` and `kdl_diagnostic` tests (`src/error.rs:142-212`), as
`test_diagnostic.rb` does in Ruby. A call on a `KdlError` or a
`KdlDiagnostic` copies its text to Rust, as `debug` does, so it takes time
in proportion to the text.

The answers' types follow the table's rows. A boxed `Display` (`code`,
`help`, `url`) is the frozen String it writes, `Severity` the Symbol a
diagnostic's `severity` is, and `labels` and `related` an `Enumerator`
over values made when the method is called, as `iter_args` answers, or
`nil` where Rust answers `None`. The other three answers are miette's
types:

- **`LabeledSpan`** is a Hash, `{label:, span:, primary:}`: the label, or
  `nil`, frozen as `LabeledSpan::label` lends it; the span as a Range of
  byte offsets, as a diagnostic's `span` is; and whether the span is
  primary, which kdl never makes one. The keys are the struct's field
  names, which the derived `Debug` prints and miette's `serde` impl writes.
  Each call answers new Hashes, the caller's own.
- **`&dyn SourceCode`** is the text. kdl hands over its input, an
  `Arc<String>`. The native layer reads it through the trait, as Rust code
  reaches it, by asking for a span at offset 0 with no length and more
  lines after it than any text has, which reads every byte
  (`src/source_impls.rs:8-93`), and a Rust test pins that for texts with
  each kind of line ending. Binding `read_span` instead would have needed
  miette's `SpanContents` and `MietteError` in Ruby, and the text gives
  Ruby code what `read_span` reads, through `byteslice` and `lines`.
- **`&dyn Diagnostic`**, which `related` yields, is the `KdlDiagnostic`
  behind it, since kdl's impls hand over their diagnostics
  (`src/error.rs:57-61`, `src/de.rs:305-312`). Rust code sees the trait
  alone there, and the native layer recovers the value from what the
  trait gives: its input, its span, its help, and its severity. Two
  answers stand for two values each, the `Display` `Unexpected error` for
  no message as well as for that message, and the label `here` for no
  label as well as for that label, so the native layer builds each
  candidate and takes the one whose `Debug` text, which prints every
  field, is the item's (`recovered`). A Rust test recovers every such
  pair exactly, and an item that is not a `KdlDiagnostic`, which kdl 6.7.1
  never yields, raises the gem's base `Error`, naming it. A `KdlError`'s
  related diagnostics equal its `diagnostics` and are not the same
  objects, since one way serves both errors and Ruby holds no fields of a
  `de::Error` to find them among.

`KdlDiagnostic`'s fields `help` and `severity` share their names with
trait methods, so by the table's row for a field and a method of one name,
the field keeps the name on the instance and the trait's method is the
class method `KdlDiagnostic.help(diagnostic)`, as Rust spells the call
`KdlDiagnostic::help(&diagnostic)`. The two answer the same values for
every diagnostic, which the Rust tests pin, so Ruby code that reads a
report asks any of the three classes for `help` and `severity` alike.

Other ways lost:

- A `Data` class of the gem's for `LabeledSpan`, `Ferro::Kdl::LabeledSpan`,
  would put a name kdl lacks at a kdl path, where the gem already gives
  `SourceSpan` and `Severity` none ("Errors"), and another gem whose crate
  implements the trait would need a second class for the same type.
- An Array, `[label, span, primary]`, gives the fields positions the crate
  does not; a struct is not a tuple. Leaving `primary` out would drop what
  a Rust caller reads.
- Leaving the trait unbound, as only Rust code that depends on miette
  reaches, which the gem did before, left methods a Ruby value can answer,
  which the 1.0.0 test counts (setdef/Ferro#273).
- A module named for the trait, included in the three classes, would name
  miette's trait at a kdl path, and Ruby code calls the methods by name
  with no module.

### std's Error

kdl implements std's `Error` for `KdlError`, `KdlDiagnostic`, `de::Error`,
and `se::Error` (`src/error.rs:50`, `:97`, `src/de.rs:285`, `src/se.rs:54`),
each with an empty body, so the trait's defaults answer: `source` is
`None`, `description` is std's text, and `cause` is `source()`. The gem
binds them by the translation table's row for std's `Error` on a type the
crate defines.

- **`source`** is a method on all four classes, and answers `nil`, from
  the crate's value (`ext/ferro_kdl/src/std_error.rs`). It is a different
  method from Ruby's `Exception#cause`.
- **`description`** is on all four, deprecated, and answers std's text at
  the Rust `mise.toml` pins, `description() is deprecated; use Display`,
  which names nothing of the failure. The native layer asks the crate's
  value, so a kdl release that writes its own changes the answer.
- **`cause`** is Ruby's `Exception#cause` on the three exception classes,
  which the gem does not override, and a method on `KdlDiagnostic`, which
  is a `Data` class and has none, answering what `source` answers,
  deprecated.

The native layer calls the three Rust methods on the value it builds, as
`debug` and the `Diagnostic` answers do: from the Ruby fields for a
`KdlError` or a `KdlDiagnostic`, and from serde's `custom` of the message
for a `de::Error` or a `se::Error`, whose private fields no answer reads.
An impl that answers `Some` from `source` or
`cause` raises the gem's base `Error`, naming the error, since the gem
has no Ruby value for it, as `recovered` does for a diagnostic of another
type. The Rust tests pin the four impls' answers, and a stand-in error that
holds another keeps `source` and `cause` apart from the defaults.

The deprecated methods warn as every deprecated method of the gem does
when `Warning[:deprecated]` is on: `warn` with `uplevel: 1` and
`category: :deprecated`, "Ferro::Kdl::KdlError#description is deprecated:
use the Display impl or to_string()", which is std's note after the name
(`KdlDiagnostic#cause` has "replaced by Error::source, which can support
downcasting"). Each method's RDoc opens with "Deprecated:" and says what
to use, as the gem's other deprecated items do, and the signatures carry
no `%a{deprecated}`, since Steep would flag the gem's own calls.

Other ways lost:

- Overriding `Exception#cause` on the exceptions, to answer `source`,
  would change what every `raise` inside a `rescue` sets, and what Ruby's
  error reporters read.
- Answering `description` with a constant in Ruby would repeat the
  default, and keep answering it for a release that changes it.

## Deserializing

kdl's `de::from_str` (`src/de.rs:395-406`) is generic over a serde
`Deserialize` type, which a Ruby caller cannot name. The decision on
setdef/Ferro#273 binds it at Ruby's data: `De.from_str(text)` answers what
the crate's deserializers hand a visitor that takes anything, serde's
self-describing path, `deserialize_any` (`:572`, `:767-792`, `:498-514`).
So the crate decides every shape, and the gem only chooses the Ruby value
for each thing it is handed:

- A document is a map of its node names, in first-seen order
  (`DocumentMapAccess`, `:656-727`), and nodes that share a name are a
  sequence of them, at the top and among one node's children
  (`:1218-1224`).
- A node with no entries and no children is `true`; one with one
  argument and nothing else is that argument; one with only arguments is
  a sequence of them; any other is a map of its properties, then its
  children (`:767-792`, `NodeMapAccess::new`, `:1134-1240`). That map
  leaves the arguments out, since only a struct's field list asks for them
  (`:1151-1183`), and an empty block, `node {}`, is an empty map, since
  the node has children.
- A string, an integer, a float, a boolean, and `#null` are a String, an
  Integer, a Float, `true` or `false`, and `nil` (`:498-514`). No type
  annotation reaches the visitor.

A map is a Hash. kdl keeps every property of a repeated name
(`src/lib.rs:121-124`), and a property and a child can share a name, so
the visitor can be handed one key twice. It stores each pair in turn, so
the later value replaces the earlier, as Rust's `HashMap` and `BTreeMap`
deserialize a repeated key, and as kdl's `get` answers a repeated
property's last value. A key is always text, since kdl hands each name
over as a `&str` (`:704`, `:1253-1256`), so the gem's key type takes text
alone.

kdl hands an integer over as an `i64`, a `u64`, or an `i128`, the first
that holds it (`:501-509`). serde's default `visit_i128` refuses one
(`invalid type: integer ... as i128`, as a build without the gem's
`visit_i128` raised), so a visitor that keeps serde's default cannot
take an integer past `u64`; the gem's takes all three, and each is the
Ruby Integer of its value, exact for every integer kdl parses. kdl's
parser does not read `i128::MIN` itself (`-170141183460469231731687303715884105728`
fails to parse), so the least integer `De.from_str` answers is one more.

The crate's special field names (`#0`, `#args`, `#rest`, `#name`,
`#type`, `#@name`, and the `#type` suffixes) are looked up among the field
names a struct declares (`:1141-1203`), and `deserialize_any` declares
none, so through it a property spelled `"#0"` is an ordinary key. A type
the caller describes reaches them: a Data class's members are a struct's
field names, and a member may be named `:"\#0"` or `:"\#@port"`
("serde's data model").

### The tree and the two threads

kdl's deserializer recurses once for each level, as its parser does, and
a Ruby object may be made only on a Ruby thread. So `De.from_str` splits
the work. On the large stack, with the GVL released (`stack.rs`,
`gvl.rs`), `de::from_str` parses the text and deserializes it into
`Data`, a Rust enum with a variant for each Ruby value it becomes
(`ext/ferro_kdl/src/de.rs`). Back on the calling thread, the gem builds
the Ruby values from `Data` with an explicit stack, in a loop: a container
is made once its items are built, since a struct's Data class takes its
values when it makes an instance, and the items built so far wait in Ruby
Arrays that one Ruby Array holds, which the garbage collector marks and
compaction updates, rather than as raw values in a Rust `Vec`, which
compaction would leave pointing at a moved object. A struct's `new` is
the caller's class's, so it runs the caller's code there, with the lock
held, and an exception it raises leaves the rest of the tree to drop
without recursion. `funcall` hands `new` a pointer into a Rust `Vec` of the
values, not copies on Ruby's stack, so the Array they came from stays
registered with the collector (`BoxValue`) until `new` returns. Without it
the Array is dead once the `Vec` is made, and a collection while `new`
allocates freed the values and gave their slots to later structs. On
Windows that made a chain of structs a cycle, at 37,748 levels in a typed
read of `struct Link(Option<Box<Link>>)` and, with `GC.stress`, at five
(`test_de_typed.rb`); a walk of it never ended, which is why the two
typed-read tests of `test_stack.rb` timed out there. `GC.stress` did not
show it on Linux, where the compiler evidently kept the Array on the
stack.

`Data` drops without recursion wherever it drops (`Parsed` and
`Pending`): the build moves each container's items out as it goes, and
what a build that stops early leaves, and a tree whose call an interrupt
ends before the build, is taken apart item by item, as `Tree` takes a
document apart ("Dropping a document"). A tree dropped by recursion on a
Ruby thread would overflow at the depths the large stack reads. Sending
the tree back to the large stack to drop would cost a thread for every
call, and would still leave the interrupt's case, where the tree drops
inside `gvl::released`.

On macOS, `De.from_str` read 41,900 levels, the depth a parse reaches
there ("What a level costs"), so deserializing takes less stack a level
than parsing, and the parse is what sets the limit. `test_stack.rb` reads
30,000 levels on the main thread and on another, and a document with
100,000 nodes at one level.

### De::Error

kdl's `de::Error` (`src/de.rs:213-334`) has private fields, a derived
`Debug` and `Clone`, a `Display` that is its message, and `span()` and
`diagnostic()`. It is an exception, `De::Error < StandardError`, as
`KdlError` is: the crate returns it in `Err`. Its fields have no readers,
since Rust code reads none, so it answers through `span`, a Range as a
diagnostic's span is, and `diagnostic`, a `KdlDiagnostic`, or `nil` for
either. The crate derives no `PartialEq`, so `==` is `Exception#==`.

The native layer reads what Ruby needs from the crate's value, its
message, `span()`, `diagnostic()`, and `Debug` text, when it is made, and
Ruby keeps them, so `debug` answers the crate's text, all the diagnostics
included, though no reader gives the others. Through `deserialize_any`
the gem's visitor refuses nothing, so the only error `De.from_str` raises
is the one the crate makes from the parse's `KdlError`. `De::Error.from` is
that conversion, `From<KdlError>` (`:321-334`), on a `KdlError` Ruby
holds, rebuilt as `KdlError#debug` rebuilds one. An error made with
`De::Error.new(message)` holds its message alone, as serde's
`de::Error::custom` makes one (`:315-319`), and its `debug` is that
error's text, formatted when asked for.

kdl's error implements serde's `de::Error` (`src/de.rs:315-319`), whose
provided methods build the error through `custom`. Five of them take only
text and numbers (serde_core 1.0.229 `src/de/mod.rs:245-298`), and the gem
binds each as a class method of `De::Error` under the trait method's name:
`missing_field` and `duplicate_field` (a `&'static str`, a String),
`unknown_field` and `unknown_variant` (a `&str` and a `&'static [&'static
str]`, a String and an Array of Strings), and `invalid_length` (a `usize`,
an Integer, and a `&dyn Expected`). Each builds serde's text itself:
serde's own methods take a `&'static str`, which a Ruby String is not,
and the gem uses no `unsafe` to make it one, so `de.rs` holds a copy of
their formatting (`:245-298`), `OneOf`'s three forms and the empty case
(`:2333-2355`), and `Expected` for `&str` (`:499-503`), under an SPDX
snippet with serde_core's license and copyright line. Each copy hands
its text to kdl's error through `de::Error::custom`
(`src/de.rs:315-319`), as serde's provided methods do. `OneOf` prints
nothing for no names, where serde panics (`:2340`), since
`unknown_field` and `unknown_variant` handle that case first. A
class method that makes a value answers an instance of its receiver, as
`from` does, and the arguments follow the table's rows for text and
integers: anything but a String or an Array of Strings raises `TypeError`,
and an Integer outside `usize` raises `RangeError`. `Expected` is
implemented for each `Visitor` and for `&str` (`:490-503`); a Ruby caller
has no `Visitor`, so `invalid_length` takes a String, and the RDoc says so.
`invalid_type` and `invalid_value` (`:213-215`, `:231-233`) take serde's
`Unexpected` (`:338-399`), which kdl does not re-export, and a `&dyn
Expected`, a String as for `invalid_length`. `Unexpected` borrows its text
and bytes only for the call, so these two need no copy of serde's
formatting: the native layer converts Ruby's value to an owned stand-in,
lends serde's enum from it, and calls serde's own methods. A Ruby caller
writes a variant by the translation table's row for a trait of another
crate, as serde's default form for an enum writes one: `:Seq` for a
variant that holds nothing, and `{Bool: true}` for one that holds a value.
`Arguments.unexpected` checks the form and the class of the value, so
`{Float: 1}` raises `TypeError`, as Rust's field takes an `f64` alone, and
magnus's conversion raises `RangeError` for an Integer past `Unsigned`'s
`u64` or `Signed`'s `i64`. serde prints `Unsigned` and `Signed` alike, as
the word `integer` and the number, so an Integer both hold gives one
message whichever the caller names. Two other forms lost. A class for each of `Unexpected`'s
eighteen variants under `De` would name serde's type at a kdl path, which
the gem gives miette's types none of ("Errors"). An Array, `[:Bool,
true]`, gives the variant's one value a position the enum does not, and
reads less like the variant it is. A Rust test is not needed to hold a
copy to serde, since nothing is copied; `test_de.rb` pins the text of
every variant. miette's `Diagnostic` is bound on it as on `KdlError`
("Diagnostic").

A Rust test in `de.rs` holds the copy to serde: for each method, and for
every branch of `OneOf` (no names, one, two, and more than two) and for
`invalid_length`, the gem's message and the error's `Debug` text must equal
those of serde's own method, called with `&'static` literals on kdl's
`de::Error`, so a serde release that rewords a text fails it. The Ruby
tests pin the same texts from the other side.

### Dependency

The extension depends on serde directly, for `Deserialize` and `Visitor`,
which `de.rs`'s `Data` implements, and `Serialize`, which `se.rs`'s
implements; kdl does not re-export serde. The version is
`=1.0.229`, the one Cargo locks for kdl's serde dependency, with serde's
default features, as kdl's dependency line has them. Turning on kdl's
`serde` feature adds four packages to `Cargo.lock`: serde and serde_core,
which the extension compiles, and serde_derive and syn 3.0.10, which it
does not: serde_core 1.0.229's `Cargo.toml` lists serde_derive under
`cfg(any())`, a condition that is never true, and Cargo locks such a
dependency without building it.

## Serializing

kdl's `se::to_string` and `se::to_document` (`src/se.rs:81-96`) are
generic over a serde `Serialize` value, which a Ruby caller cannot name.
The decision on setdef/Ferro#273 binds them at Ruby's data, as `De` is
bound: `Se.to_string(value)` and `Se.to_document(value)` hand the crate a
value that tells serde it is the kind its Ruby class stands for, and the
crate decides every shape. A Hash is a map, an Array a sequence, and `nil`
serde's `None`, as the translation table's `Option` row has `nil`; `true`
and `false` are a `bool`, a Float an `f64`, and a String a `str`. `None`
and serde's unit differ in one place only, the text of the error for a
key (`:980-990`).

An Integer is the first of `i64`, `u64`, `i128`, and `u128` that holds
it, as kdl hands an integer to a visitor (`src/de.rs:501-509`), so the
gem never narrows a value. The crate's serializers override neither
`serialize_i128` nor `serialize_u128`, and serde's defaults refuse them
(serde_core 1.0.229 `src/ser/mod.rs:531-534`, `:638-641`), so an Integer
past 64 bits raises `Se::Error` with serde's text, `i128 is not
supported` or `u128 is not supported`, which is what a Rust caller gets
for an `i128`. One past 128 bits has no Rust type, and magnus's
conversion raises `RangeError`, as the parity checklist has it for every
Integer.

The crate decides what each kind becomes, and the RDoc of `Se` lists
it. The traps for a maintainer:

- A map at the top goes through `MapNodeSerializer` (`:359-387`), which
  keeps every key, and one inside a node through `NodeChildMapSerializer`
  (`:757-794`), which leaves out a child whose first argument is `#false`
  or `#null` (`:779-786`). The crate's module comment says booleans are
  flags, but its code writes `true` as `#true`: only a struct's field
  serializer (`:389-414`) skips at the top, which Ruby's data never
  reaches and a described struct does.
- The crate's `KeySerializer` (`:916-1084`) names a scalar by Rust's
  `Display` and refuses `None`, a sequence, and a map. The gem hands it
  every key as it is, so the crate decides which it can name.
- The special field names (`#0`, `#args`, `#rest`, `#@name`) are looked up
  only in a struct's and a struct variant's `serialize_field`
  (`:427-466`, `:800-842`), never among a map's keys, so Ruby's data never
  reaches them, and a described type does ("serde's data model").
- Without a type, a Symbol, or any other class, raises `TypeError`, in the
  words of Ruby's `rb_check_type`: Ruby's data has no struct or variant,
  and a Symbol stands for a unit variant only where a type says which
  enum's. A binary String is text, as every String the gem takes is
  ("Strings and encodings"): the translation table's bytes row does not
  apply, since serde's impls write `Vec<u8>` and `[u8]` as a sequence
  (serde_core 1.0.229 `src/ser/impls.rs:175-186`), not as serde's bytes;
  a type's `:bytes` writes serde's bytes.
- The nodes the crate makes keep `KdlNode::new`'s format, with nothing
  before the name (`src/node.rs:56-69`), and the children `ensure_children`
  adds have none, so kdl prints a child without indentation, a brace with
  no space before it, and a closing brace indented by its node's level
  (`src/node.rs:826-878`). `test_se.rb` pins that text.

### The walk and the two threads

A Ruby value may hold itself, and may be read only on a Ruby thread,
while kdl's serializer recurses once for each container it is handed and
its `Display` once for each level of the document it makes. So the work
is split three ways. Ruby walks the value first, on the calling thread,
with a stack of its own and the containers on the current path in an
identity Hash (`Tokens`, `lib/ferro/kdl/internal/tokens.rb`). A container
already on the path is a cycle, on which the crate would recurse without
end, and the walk raises `ArgumentError` naming the classes around it, by
the error rule's cycle bullet; a container held in two places, and not in
itself, is walked twice. The walk reads a Hash's pairs and an Array's
items through `Hash#to_a` and `Array#to_a` bound to the object, so a
subclass's method of that name runs no code mid-walk, and it makes the two
`UnboundMethod`s shareable, since a non-main Ractor reads no other
constant.

The walk writes a flat Array of tokens, a container as `:hash` or `:array`
and its size before its items, and a scalar as itself. The native layer
reads the tokens into `Data` in a loop, keeping each container open until
its count is filled, and converts each scalar to a Rust value as it reads
it (`ext/ferro_kdl/src/se.rs`). Walking the Ruby objects in Rust instead
would hold them as raw values in Rust's heap, where compaction could leave
one pointing at a moved object; the token Array is reachable from the Ruby
frame that passed it, and the native layer reads it by index.

Then, with the GVL released, `se::to_document` runs over `Data` on the
large stack when `Data` nests more than `SHALLOW` containers, the depth
the read counts (`stack::over`). `to_string` is the crate's `to_document`
and then `Display` (`src/se.rs:81-84`), with the check of "Printing too
deeply" between the two: a document `Se` makes has children without
format at every level, so one more than 16,384 levels deep would panic at
a closing brace, and `Se.to_string` raises `RangeError` instead, while
`Se.to_document` answers the document, whose `to_s` refuses the same way.
`to_document` holds its document in a `Tree` of its own and answers an
unfrozen `KdlDocument`, as a parse does. `Data` drops without recursion
wherever it drops (`Read`, `Opened`), as `De`'s does.

Run on a Ruby thread's 1 MiB stack, the serializer handled 500 levels of
nested Hashes and overflowed at 1,000 (macOS arm64). On the 256 MiB stack,
`Se.to_document` wrote 225,000 levels, and 250,000 ended the process with
`SIGILL` (macOS arm64, from the main thread), before the gem's guard
("The stack guard"). Every level of kdl's serializer
calls `Data`'s `Serialize`, which asks `stack::room` first, so a value
nested more deeply than the stack holds now stops where it runs short,
and `Se.to_string` and `Se.to_document` raise `ArgumentError`, `kdl
writes the value deeper than the stack holds`. A walk that ended has a
finite value, so this is not the error rule's input without end; it is
the same class, since the refusal is of the caller's input, and a crash
of the process is what it replaces. `test_stack.rb` refuses a value of
300,000 levels, builds a document of 30,000 levels on the main thread and
on another, prints and reads back 2,000, and writes 100,000 nodes and
100,000 arguments.

### Se::Error

kdl's `se::Error` (`src/se.rs:42-62`) holds a private message, with a
derived `Debug`, a `Display` that is the message, and serde's `custom`. It
has no `Clone`, no `PartialEq`, and neither `span` nor `diagnostic`. The
decision on setdef/Ferro#273 named `span` and `diagnostic` for `Se::Error`
as for `De::Error`; the crate's type has neither, so by crate fidelity
`Se::Error` has its message and `debug` alone. It is an exception,
`Se::Error < StandardError`, since the crate returns it in `Err`. The
native layer answers its message, and Ruby raises it. The message is the
error's only field, so `debug` rebuilds the error with serde's `custom` and
formats it, which is the crate's text exactly, and `Se::Error.new(message)`
is that `custom`.

## serde's data model

kdl's `de::from_str::<T>` and `se::to_string::<T>` are generic over the
type, and almost all of what the crate does beyond Ruby's data, the
special field names, enum variants, tuples, a struct's skipped fields, is
reached only through what `T` asks serde for: `deserialize_struct` with its
field names rather than `deserialize_any`, `serialize_unit_variant` rather
than `serialize_str`. setdef/Ferro#273 at first left that unreachable,
since no Ruby value supplied a struct's field names, and a schema argument
was one the crate does not have. Both claims were wrong: a Data class's
members are field names, `:"\#0"` and `:"\#@port"` among them, and `T` is
an argument of the function, as the translation table's const-generic row
already treats a compile-time parameter. So `De.from_str(type, text)` and
`Se.to_string(type, value)` take `T` as a leading argument, a description
of it in serde's data model, by the translation table's row for serde's
data model ("serde's data model" in
[`translation.md`](../../../../docs/contributors/design/translation.md)),
and with the text or the value alone they read and write Ruby's data as
before.

### The description

A type is written in serde's words for its kinds: a Symbol for a kind
with no parts (`:bool`, `:u16`, `:string`, `:unit`), and an Array of the
kind and its parts for the rest (`[:seq, type]`, `[:struct, Klass, {field:
type}]`, `[:enum, "Name", {Variant: variant}]`). A struct is a Data class,
the translation table's counterpart of a struct with public fields, so a
value De reads is an instance of it, and its members are the fields in
their order; its name is the class's last part. An enum's variants are
named by Symbols, the value of a unit variant, and a variant that holds
something is a Hash of one pair from its Symbol, as serde's default
representation writes it and as `Unexpected` is written ("De::Error"). A
newtype struct, a tuple struct, and an enum have no Ruby class, so their
name is a String. `:any` is Ruby's data, which lets a description stop
where a Rust caller would use a self-describing value.

Ruby checks a description and writes it as a flat list of nodes, each
naming its children by index (`Model`, `lib/ferro/kdl/internal/model.rb`),
so a type that holds itself, as a Rust type does through a `Box` or a
`Vec`, is an Array that holds itself, and the list stays finite. The
native layer reads the list into `Model` (`model.rs`) on the Ruby thread,
before it releases the lock.

serde takes names as `&'static str` and a struct's fields as `&'static
[&'static str]`, and kdl reads the list to find the special names. Each
name is a static Symbol's name, which Ruby keeps for the life of the
process (magnus's `StaticSymbol::name`), so the gem leaks no name; each
distinct list of names is kept once, for as long, which the repository's
ban on `Box::leak` allows by an exception in `clippy_exceptions.rb`, since
no value Ruby's garbage collector owns can lend a `'static` slice. The
memory is bounded by the types a program describes, and the RDoc says to
describe types in code, not from untrusted input.

A static Symbol's name comes from Ruby's symbol table through
`rb_id2name`, which magnus reads as a C string (magnus 0.9.4
`src/value.rs:3310-3321`), so it ends at the first NUL byte, and a member
`:"a\0b"` reached serde as the field `a`. serde and kdl would carry the
whole name, since a `&str` may hold a NUL, but no safe call gives the
bytes of a static Symbol's name past one: the String Ruby keeps for it
lives as long, but lending its bytes as `&'static str` needs an `unsafe`
read of its pointer and length, with a test that fails without it. So
`Model.compile` refuses a name that holds a NUL with ArgumentError, naming
the name, before the native layer reads it.

### Reading

kdl's `from_str` takes a type, not a seed, so `Described` (`seed.rs`) is
that type: its `Deserialize` reads the model the call put in a thread
local for its length, and hands the document to `Typed`, a seed that
calls the `deserialize_*` method for its kind, with the names the model
holds. What it does with what kdl hands it is what a Rust caller's type
does, since the gem must supply a `Deserialize` for a type that has none.
A primitive reads through serde's impl for its Rust type, so `:u8` reads
300 as an error with serde's text, and kdl's `annotate` adds the value's span, a path
Ruby's data never reached. A struct, an enum, a tuple struct, a newtype
struct, and a unit struct do what `#[derive(Deserialize)]` generates
(serde_derive 1.0.229), and an option, a sequence, a tuple, and a map
what serde's impls do (serde_core 1.0.229 `src/de/impls.rs`): their
`expecting` and `invalid_length` texts, a struct's `duplicate_field`, its
skipped unknown fields, which it reads as `IgnoredAny`, and its missing
fields, `None` for an option and `missing_field` otherwise. `seed.rs`
holds those texts under an SPDX snippet with serde's license. A derive's
attributes (`rename`, `default`, `deny_unknown_fields`, `flatten`,
`tag`) have no description: a member's name is the field's renamed name,
and the rest change what the type does, not what kdl does.

kdl hands a missing field of a struct that is not a special name as
`false`, or `None` to an option (`OmittedChildDeserializer`,
`src/de.rs:1301-1330`), so the derive's missing-field path is reached at
the top of a document and for special names, as ``missing field `#0` ``.

Some pairs of a type and a document make kdl read one place without end.
kdl hands an option's value and a newtype struct's from the deserializer
that holds them, and where a node's enum has no string, single child, or
single property to name its variant, kdl names it by the node and reads
the variant's value from the same node (`src/de.rs:994-1000`). So a type
that holds itself through those alone recurses on one node, and the read
ends only where the document ends it: `struct Looped(Option<Box<Looped>>)`
reads `""` as `Looped(None)` and `a 1` without end, and `enum Wrapped
{ A(Option<Box<Wrapped>>), B }` reads `A { B }` as `A(Some(B))` and `A 1 2`
without end. Whether a read ends is a property of the pair, not of the
type, and kdl shows a type no node, so no check of the description alone
can tell the two apart.

So the read is guarded as it runs. Every level of a typed read passes
through `Typed::deserialize`, and every level of a read of Ruby's data
through `Data`'s `Deserialize`, so each asks `stack::room` before it
recurses ("The stack guard"). Where the stack the gem
started for the read has less than its margin left, the level returns
serde's `custom` error, which unwinds through kdl as any error of a type
does, and `stack::refuse` keeps the text Ruby raises. `from_str_typed`
then raises `ArgumentError` with that text instead of the crate's error,
by the error rule's bullet for an input on which the crate recurses
without end. kdl catches no error a type returns (`src/de.rs` has no
`is_err`, `ok()`, or `or_else` on one), so a read the guard stopped always
fails.

The text says which cycle the read went round, as `cycle: newtype_struct
Looped holds option holds newtype_struct Looped, which kdl follows deeper
than the stack holds`. `seed.rs` keeps the path of the types it is in, and
where the stack runs short at a type, the cycle is the path from the last
level of that type in; it is named from the first level of the read that
went into it, so the text is the same whatever the size of the stack and
wherever in the cycle it ran short.

A finite document never reaches the floor. kdl parses the whole document
before it reads any of it (`src/de.rs:395-406`), on the same stack, and
the parse takes more stack a level than the read: on Linux, a typed read
of a struct that holds an option of itself and an untyped read each read
43,122 levels, and the parse ended the process at 43,276, before either
read began. So the guard stops only a read that goes round the type with
nothing left of the document to use up, and the parse's depth is still a
read's limit. A refused read of `Looped` took 0.2 seconds on Linux and
held 291 MB of memory at its peak, the large stack's 256 MiB that the
read touched among it, which goes back to the system when the thread
ends.

A described read of a document costs the stack of kdl's recursion and
the seeds', measured on Linux at 30,000 levels of a struct that holds an
option of itself: 275 MB at its peak in 0.7 seconds, against 127 MB at
12,000. `test_stack.rb` reads 37,748 levels that way, nine tenths of what
the 256 MiB stack holds at a parse's 6.4 KB a level, in a child limited to
2 GiB of address space.

### Writing

Ruby walks the value against the description (`Tokens.typed`), with the
untyped walk's stack and cycle check, and writes only what the type does
not already say: a scalar, an option's presence, a sequence's or a map's
size, a variant's index. An option that holds a value and a newtype
struct hand the value on whole to the type they hold, so `Looped` with
any value but `nil` would walk one value without end, growing the tokens
until the process ran out of memory. The walk of a type and a value is
the same each time, so `Tokens.pass` keeps the types that handed the
value on since the walk last used up a part of a value, and refuses a
type it reaches a second time that way, with `ArgumentError` naming the
cycle, before the crate is called. That is exact: such a walk never ends,
and any other walk uses up a part of a finite value at each step. Each value is checked against its kind first, so a
value of another class raises `TypeError` before the crate is called, an
Array of another length than a tuple's `ArgumentError` (the translation
table's tuple row), and an Integer outside its width magnus's `RangeError`.
The native layer reads the tokens against the model into `Data`, which
implements `Serialize` with the kind and the names serde passes, including
a variant's index, the variant's place in the description.

Some of kdl's writing reads oddly, and the gem keeps it, pinned by
`test_se_typed.rb`: at the top, a struct variant writes each field into a
node it then drops (`src/se.rs:427-475`), so its node is empty; inside a
node, its `#args` and `#rest` are dropped too, and its `#@name` and `#0`
are the holding node's; `#rest` writes all its items, whatever `#0`-style
fields took (`:820-823`); and a tuple, a tuple struct, and `:bytes` write
as a sequence and differ only in the crate's errors.

### What lost

- A Data instance as a struct, and a Symbol as a unit variant, without a
  description. Ruby's data could have carried them, since a value's class
  says it is a struct, but not which variant kind a Hash of one pair is, a
  newtype variant that holds an Array or a tuple variant, nor a struct's
  field types, a tuple, bytes, or an integer's width, so the paths kdl
  reaches only through those would stay unreached, and Ruby's data would
  have two meanings for one value.
- A Data class alone as the type, its members' types left to `:any`.
  Ruby has no field types, so options, enums, and nested structs would
  stay unreached; a description is needed for them anyway.
- Ruby's `Struct` as well as `Data`. Two classes for one Rust kind; the
  translation table's struct row gives `Data`.
- A class per variant, or a module per enum, as the gem gives the
  crate's enums. Ruby has no sum type to tell a variant's class from a
  struct's, and the description already holds each variant's kind.
- The type as a keyword argument, `De.from_str(text, as: Type)`. The
  const-generic row puts a compile-time parameter first, as Rust's
  turbofish does, and a keyword adds a name the crate does not have.
- A schema the gem invents. serde's data model is the
  interface every serde format and type already speak, so its kinds are the
  vocabulary, and a reader of serde's documentation knows them.
- Refusing a type that holds itself through an option, a newtype struct,
  or a newtype variant alone when it is compiled, as the gem did at
  first. A Rust caller names such types and kdl reads documents into them
  to an end (`Looped` from `""`, `Wrapped` from `A { B }`, and `enum Expr
  { Neg(Box<Expr>), Lit(i64) }` from `Neg { Lit 1 }`), so the refusal
  turned away reads the crate makes.
- Telling a read without end from its path, by noting that kdl came back
  to a type without moving through the document. kdl moves to a child
  inside its `VariantAccess` when it names a variant by a child or a
  string, where the type sees nothing, so a repeat in the type's path does
  not show that kdl stayed on one node.
- A limit on the levels of a typed read. A count is a rule kdl lacks, and
  the stack a level takes differs by the type and the system, so a count
  that never ended the process would refuse documents a parse reads.
- The `stacker` crate's `remaining_stack`, which measures any thread's
  stack, the calling thread's included. It adds a dependency and psm's
  assembly, built for each target with `cc`, to every precompiled gem, for
  the one case the gem's measure misses, a call that runs on the
  calling thread because no thread can start.
- Ruby's `ruby_stack_check`, for that case. It keeps 16 KB, less than a
  level of kdl's read may take, and writes the thread's stack end into
  Ruby's execution context, which a garbage collection on another thread
  reads while the read runs without the GVL.
- Leaking each name with `Box::leak`. Ruby's static Symbols give the same
  `'static` names without a leak the gem owns; only lists need one.

## Strings and encodings

kdl parses a `&str`, so `parse` takes a String the way magnus converts
one: a String in another encoding is converted to UTF-8, a binary String
passes when its bytes are ASCII, and one that is not valid UTF-8 raises
`EncodingError` (`invalid byte sequence in UTF-8`). Anything but a String
raises `TypeError`. The `input` of a `KdlError` is the converted text, so
a span counts the bytes of that text and not of the String the caller
passed. The Strings the gem answers are new and unfrozen, except those a
`KdlError` and its diagnostics hold, the text a `KdlValue::String`
holds, and the fields of a format a reader answers, which are frozen.

## Equality and copies

`KdlDocument` derives `Clone`, `Eq`, and `Debug`, and implements
`PartialEq` and `Hash` by hand, leaving the span out of both
(`src/document.rs:22-44`). So `==` and `eql?` compare the nodes and the
format, and `hash` hashes them through std's default hasher, whose keys
are fixed so equal documents hash alike. The hash keeps 62 bits, which a
Ruby Integer holds without a Bignum. `debug` is Rust's text for the
document, formatted by Rust, with the span in it.

`dup` and `clone` give another Ruby object with a native value of its
own (`Owned#initialize_copy`), which holds the original's place and
shares its tree until either changes ("Changes"), so a copy costs a
pointer and behaves as the crate's `Clone` does. A frozen original
clones frozen, native value included, and dups unfrozen. `KdlNode` and
`KdlEntry` copy, compare, hash, and print the same way, by the crate's
`PartialEq`, `Hash`, `Debug`, and `Display` (`src/node.rs:20-52`,
`:820-824`), each run on the value at its place.

## Values

kdl's `KdlValue` is an enum with a tuple variant for each kind of value
and a unit variant, `Null`, so it follows the tuple-variant row of the
translation table: the module `KdlValue`, which a class per variant
includes, and the constant `Null`. Ruby's String, Integer, Float,
`true`, `false`, and `nil` were the other choice, and the crate's
methods, its `Display`, its equality, and its ordering would have had
nowhere to live without a refinement of a core class, and `nil` would have
stood for both `Null` and the `None` that `get` answers for a missing
entry. `KdlValue.new` does not exist, and a variant's `new` is how Rust's
`KdlValue::Integer(1)` is spelled. Inside the module `String`, `Integer`,
and `Float` name the variants, so the gem writes `::String`, `::Integer`,
and `::Float` there, and `gems/kdl/.rubocop.yml` and
`test/tasks/test_top_level_constants.rb` refuse a bare one in the gem's
Ruby and signatures. RuboCop reads one configuration for a file, the
nearest, and reads a path in an inherited one from the folder it is run
from, so the gem's file repeats the root's two settings that name a path.

The native layer reads a value as `[tag, field]`, the tag being the
variant's place in the enum (`value.rs:4-22`), and rebuilds the crate's
value to call the crate's methods on it: `Display`, `Debug`, `==`,
`Hash`, `partial_cmp`, `lt`, `le`, `gt`, and `ge`. Nothing is
reimplemented in Ruby. `is_*` and `as_*` are the exception, since they
only read the variant and its field, which Ruby holds. `as_string` answers
the frozen field itself and not a copy, as Rust's `Option<&str>` borrows.

A variant checks its field's class before it holds it, and does not leave
that to magnus. magnus converts a Float to Rust's `f64` from an Integer
too, and an Integer from anything that answers `to_int` (`try_convert.rs`
and `integer.rs:691-701` in the gem's vendored magnus), so `Float.new(1)`
would hold `1.0` and `Integer.new(1.5)` would hold `1`. Rust's field takes
only that type, so the gem raises `TypeError`. A String field goes
through magnus's conversion, as every text in the gem does, so a String in
another encoding is converted. An Integer outside `i128` raises magnus's
`RangeError`, from the same conversion, which the native layer runs
again each time it rebuilds the value, so the field is never one it
cannot take.

### Equality and order

`PartialEq` is written by hand and normalizes: an infinity equals
`f64::MAX` of its sign, and NaN equals `0.0` (`value.rs:26-46`). `Hash` is
written to agree, and hashes a Float by its integer part
(`value.rs:50-65`), so Floats with one integer part and different
fractions have one hash, which `eql?` allows. `PartialOrd` is derived, so
it compares the variants in declaration order and then the fields, with no
normalizing: NaN has no order, and an infinity sorts above `f64::MAX` while
equal to it. So `==` is true where `<=>` is `nil` (two NaNs) or not zero
(`#inf` and `Float::MAX`). The translation table's `PartialOrd` row
explains why the gem has no `Comparable`.

Rust's test for the table is `value.rs`'s `the_pairs_table_is_what_kdl_computes`,
and `test/test_value.rb` runs the same rows through the gem. The rows are
in `test/fixtures/value_pairs.txt`, 529 pairs of 23 values that include
both ends of `i128`, NaN, both infinities, `f64::MAX`, and `-0.0`, with
what the crate answers for `==`, `partial_cmp`, `lt`, `le`, `gt`, and `ge`,
so the gem's answers are the crate's, and a release that changes one fails
the Rust test first.

The four operators raise `ArgumentError` for an operand that is not a
`KdlValue`, in the words Ruby's `Comparable` uses
(`comparison of Ferro::Kdl::KdlValue::Integer with 1 failed`), since Rust
would not compile the comparison and Ruby's operators raise.

### Copies

`KdlValue` derives `Clone` and not `Copy`, so `dup` and `clone` make
another frozen variant equal to the original, as the tuple-variant row's
siblings do, and `Null.dup` is another object equal to `Null`, not the
constant. `Null` is an instance of a private class, `KdlValue::Unit`, since
Ruby has no unit constant that includes a module otherwise.

## Identifiers

`KdlIdentifier` is a Ruby class that holds a native value nothing changes,
`Native::Identifier`. A setter, which the crate spells `&mut self`, asks
the native layer for a changed copy and replaces the one the Ruby object
holds, so a frozen object refuses a setter with `FrozenError` as Ruby's
assignment does, and `dup` shares the native value, which no one can change
under the copy. The native value is `frozen_shareable` like a document's, and
the object freezes each one it holds, so a frozen identifier is shareable and
another Ractor shares it. A `&mut` accessor that lends an identifier inside a
node or an entry, such as `KdlNode#name_mut`, yields one of the caller's
own and stores it when its block ends ("Borrows"). Each setter answers `nil`, as Rust's `()` has nothing to give.

The crate gives `Display` and `From<KdlIdentifier> for String` for two
different Strings, the repr or the quoted value and the bare value
(`identifier.rs:129-137`, `:161-165`). Both would be `to_s` in Ruby, and
every other type's `to_s` is its `Display`, so the `From` row's method is
taken: `to_s` is `Display`, and `value` answers the `From` impl's text, which
is also the crate's `value()`. Making `to_s` the `From` impl would give
`Display` no Ruby name, and `to_str` would make an identifier convert
implicitly wherever Ruby wants a String, which the crate does not promise.

`KdlIdentifier.parse` and `from_str` run on a thread with the large stack and
without the lock, as a document's parse does ("Stack overflow"). The
identifier parser reads no child blocks, but `a/*` and 20,000 levels of
comment ended a child Ruby with `SIGSEGV` on Windows before the parse ran on
that thread, so a path of it recurses over a comment. Reading the source
suggests which, and the reading is inferred, not traced: `/` and `*` are
identifier characters, so the text is one identifier that no value terminator
follows, and the recovery that skips ahead to a terminator (`badval`,
`v2_parser.rs:835-839`) tests for one at each character, which reads a
block comment from each `/*` (`node_space`, `:841-851`, `:890-892`). The call
answers a `KdlError`, and `test_stack.rb` pins that, on the main thread and
another.

### Conversions

The translation table's `impl Into<T>` row has one conversion per type of the
crate's, and in this gem it is the type's `from`: `KdlValue.from` and
`KdlIdentifier.from` take the Ruby values their `From` impls stand for,
and themselves, by Rust's `From<T> for T`. Rust's `impl Into<T>` is `From`
by a blanket impl, so a separate Ruby helper would repeat `from`, and the
gem adds none for them. miette's `SourceSpan` has no class here, since kdl
does not re-export it, so the parameter of every `set_span`, on an
identifier, a document, a node, and an entry, goes through
`Arguments.span`, and the native layer's `span.rs` hands the crate the
Rust value miette converts. It reads an Integer as an offset with no length, an Array
as `[offset, length]`, and a Range as a Range, and passes the native layer
the numbers and which of miette's three conversions to make (`protocol.rs:
585-640`): a pair, `Range<usize>`, or `RangeInclusive<usize>`. So the crate's
own arithmetic gives the length of a Range, `5..2` is empty, and
`2..4` is three bytes. The numbers are checked as Integers in Ruby first,
as the variant fields are, and magnus's conversion refuses a negative one or
one beyond `usize`. The one panic is `0..=usize::MAX`, whose length does not
fit (`protocol.rs:621-623`): the gem refuses it first with `RangeError` and
the panic's text, and a Rust test drives the real panic to pin the text.

## Node keys

`NodeKey` derives `PartialEq` and `Eq` and no `Hash` (`node.rs:754-755`), so
`==` compares the variant and the field and `eql?` and `hash` are Ruby's
identity, as the equality rows have it. `Key` holds a frozen copy of the
identifier it is given, which Rust's move leaves no one else to change, as
the translation table's writer rule has it for a struct that wraps native
state. `NodeKey.from` is the three `From` impls (`node.rs:763-779`), and takes
no `KdlIdentifier`, as no impl does: `Key.new(identifier)` is how Rust
spells the key of an identifier. `Key.new("a")` is a `TypeError` for the same
reason, since the variant's field is a `KdlIdentifier` and Rust's tuple
variant converts nothing. `Index` takes a `usize`, so a negative Integer or
one beyond `2**64 - 1` is magnus's `RangeError`, and a Float is a
`TypeError`, as for the fields of `KdlValue`.

## Panics

Every call into kdl runs under `catch_unwind`, and a panic raises the
gem's base `Ferro::Kdl::Error` as `kdl panicked: <message>`. The panics of
`KdlNode`'s `Index` impls are refused first ("Index"), and the gem never
calls those impls with an input they panic on. So are those of `insert`,
`remove`, and `IndexMut<usize>`, and std's sort's panic for a comparison
that is not a total order becomes `ArgumentError` ("Editing entries"). So is
the print of a node without format 16,385 levels down, which raises
`RangeError` ("Printing too deeply"). No input is known to make the other calls the gem binds panic: the parser's one
`unwrap` is on a value that the `&str` input cannot make `None`
(`src/v2_parser.rs:49`, with its comment), and the `\u{...}` escape's
`expect` cannot fail, since one to six hex digits fit a `u32`. A Rust test
pins the message, and the native layer's `catch_unwind` is the only guard,
so no check runs before a call.

## Stack overflow

kdl sets no limit on nesting, and recurses once for each level in the
parser (`src/v2_parser.rs`, `document`, `nodes`, `node`, and
`node_children`) and in `Display`, `Clone`, `Drop`, `PartialEq`, `Hash`,
and `Debug`. Its parser also recurses once for each `*`, each `/`, and each
run of other characters inside a block comment (`commented_block`,
`:1680-1695`), so a flat document with a long comment recurses as deeply as
one nested that many levels. A stack overflow ends the process, and
`catch_unwind` cannot catch it. The gem adds no limit, since a limit is a
rule kdl lacks. It gives kdl's recursion a stack large enough that no
document nested as deeply as a Rust program could handle on its main
thread overflows it (`stack.rs`).

### What a level costs

Each figure below is the deepest document a call handled, found by halving
the gap between a depth that worked and one that did not, to within 1%,
in a Rust program built as the gem is (release, kdl 6.7.1, Rust 1.99.1),
on one machine of each system (Linux x86-64, macOS arm64, Windows x64). The
document is `a {` repeated n times and `}` repeated n times; the comment is
`/*`, then `*a` repeated, then `*/ node`, counted in characters.

| Stack | Linux | macOS | Windows |
|---|---|---|---|
| A Rust program's main thread | 1,336 levels (8 MiB, `ulimit -s`) | 1,304 (8 MiB) | 318 (2 MiB, the reserve in the program's PE header) |
| A Ruby thread, 1 MiB | 165 | 164 | 156 |
| 256 MiB | 43,008 | 41,984 | 41,472 |
| A comment, 1 MiB | 2,144 characters | 2,048 | 1,904 |
| A comment, 256 MiB | 557,056 characters | 524,288 | 507,904 |

A parse takes about 6.4 KB of stack for each level on every system, and
about 500 bytes for each character of a comment. The other calls take far
less: on a 1 MiB stack on Linux, `Display` reaches 4,320 levels,
`PartialEq` 8,128, `Hash` 9,280, `Debug` 1,016, and `Drop` 10,816 (on
Windows 3,168, 6,336, 2,752, 728, and 6,336). A Ruby thread's machine stack
is 1 MiB on every system (`RubyVM::DEFAULT_PARAMS[:thread_machine_stack_size]`),
so the gem cannot run kdl's recursion on the thread that calls it.

#### KDL 1

A build with `v1` parses KDL version 1.0.0 with kdl 4.7.1's parser and
converts the result to kdl 6.7.1's tree. Measured in a Rust program on
kdl 6.7.1 with `v1`, built and measured as the figures above, on Linux,
macOS, and Windows (setdef/Ferro#273):

| Call | Linux | macOS | Windows |
|---|---|---|---|
| kdl 4.7.1's parse, levels to a MiB | 424 | 416 | 396 |
| the conversion to kdl 6.7.1's tree, levels to a MiB | 504 | 520 | 468 |
| a KDL 1 block comment, pairs of `*a` to a MiB | 1,696 | 1,568 | 1,432 |

kdl 4.7.1's parse takes 2.6 times as many levels to a MiB as the parse of
KDL 2 (165 on Linux), so on a 256 MiB stack it reaches about 105,000 to
110,000 levels. Memory is what bounds `parse_v1`, not the stack: the
conversion `From<kdlv1::KdlDocument>` and `From<kdlv1::KdlNode>` clone
each node's children as they convert (`src/document.rs:461-462`,
`src/node.rs:423`), so each level clones its whole subtree. The memory
grows with the square of the depth, about 0.49 KB times the depth squared
(34 MB at 250 levels, 492 MB at 1,000, and 4.38 GB at 3,000 on Linux,
and the same on macOS), and so does the time (6 s at 3,000). At 4,000
levels, a document of about 16 KB needed 7.8 GB. kdl 4.7.1's own parse is
linear. The RDoc and the README therefore size KDL 1 input by memory,
about 0.5 KB times the square of its nesting depth.

A KDL 1 block comment recurses once for each token
(kdl 4.7.1 `parser.rs:545-558`): about 1.6 times as far as KDL 2's in
characters, and an unclosed one overflows at the same length as a closed
one. No input to `parse_v1`, the conversions, or a comment panics, and an
unclosed comment returns an error. `test_v1.rb` parses 700 levels, deeper
than a Ruby thread's 1 MiB holds for kdl 4.7.1's parse, from another
thread, and a document of 20,000 nodes with the GVL released.

### A thread with a large stack

A parse runs on a thread of its own with a 256 MiB stack, and the calling
thread waits for it, without the GVL as before. `to_s`, `debug`, `==`, and
`hash` do the same when the document nests more than 64 levels, a number
`Tree` counts without recursion when the document is made. A node, or a
document a reader answered, goes by the depth of the whole tree it is in,
which bounds the depth of the part. A document
nested less deeply runs those calls on the calling thread, where `Debug`,
the hungriest of them, takes under 100 KB. Starting and joining a thread
took 40 to 50 microseconds on Linux, 35 to 48 on macOS, and 70 to 85 on
Windows, measured around a small parse in a Rust program, whatever the
stack's size. That is a hundred times what printing, comparing, or hashing
a small document takes (0.2 to 6 microseconds, measured from Ruby), which
is why those calls skip the thread for a shallow document, and a few times
what a small parse takes (27 microseconds from Ruby on Linux without the
thread), which a parse pays. The other way to give kdl a large stack,
switching the calling thread to a stack the gem allocates (as the
`stacker` crate does), needs a new dependency and would run kdl on a stack
that Ruby's signal handler and garbage collector do not know, so the gem
uses a thread.

256 MiB is 32 times what a Rust program's main thread gets on Linux and
macOS, and 128 times what it gets on Windows, and the stack costs only
address space until kdl touches it. Rust asks Windows to reserve the stack
without committing it (`STACK_SIZE_PARAM_IS_A_RESERVATION`, Rust's
`library/std/src/sys/thread/windows.rs`), and Linux and macOS give a page
of a thread's stack memory when the thread first touches it. Measured with
a thread that held its stack after a parse 20,648 levels deep, half the
stack, the process's resident memory (committed memory on Windows) was
about 165 MB above what it was with the thread's stack untouched, on each
system. So a document deep enough to need the stack holds memory in
proportion to its depth while it is parsed, about 1,600 times the size of
its text. That the memory goes back to the system when the thread ends is
inferred from the stack being the thread's, not measured. A larger stack
would let a hostile document hold more memory for the length of a call;
a smaller one would end the process at a depth that a real file with a
long comment can reach.

When no thread can start (the system refuses the stack, or has run out of
threads), the call runs on the calling thread, as kdl would, since the
gem's own machinery is not a source of errors
(`docs/contributors/design/translation.md`).

### Dropping a document

Ruby frees a document on whichever thread its garbage collector runs, and
starting a thread there would make every free pay for one. So `Tree`, which
holds the document, takes it apart in its own `Drop`: it moves each
node's children into a list before the node drops, so no document that
drops has children left to recurse into. Dropping is not observable from
Ruby, so taking a document apart this way changes nothing kdl does that a
caller can see. The same holds for a copy a change has not stored yet,
which the native layer keeps in a `Tree` of its own until the store takes
it out ("The levels of a changed tree"), so a copy that is never stored
does not drop whole on a Ruby thread.

### The stack guard

Where kdl recurses through the gem's serde code, a typed read's seeds
and `Data`'s `Deserialize` and `Serialize`, each level asks `stack::room`
whether it may go one level deeper. A thread `on_stack` starts records,
as its first act, the address its work starts at less the stack's size,
plus a margin of an eighth of the stack, at most 1 MiB, as the lowest
address such a recursion may reach. The margin is for what the measure
leaves out: the frames above the work's first, what the system keeps in
the stack's mapping beside the frames, its guard pages, and the error the
refusal unwinds with. Every system the gem builds for grows a stack
downward, and the address of a value in the frame is where the stack has
reached, read in safe code (`<*const T>::addr`). On the 256 MiB stack the
margin costs a recursion 0.4% of its depth.

The guard knows only the stacks the gem starts. On the calling thread,
where a call runs when no thread can start or when a write nests no more
than `SHALLOW` containers, `room` always answers yes, and the recursion
runs as kdl would run it ("What still ends the process"). kdl's own
recursion that does not pass through the gem's code, its parse above all,
is not guarded, which leaves the parse's depth as the limit it was.

Rust tests in `stack.rs`, `de.rs`, and `se.rs` drive each guarded
recursion on stacks of 1 to 8 MiB until it stops: a recursion of
the gem's, `Looped` and `Wrapped` read by kdl, a deserializer whose
every sequence holds another, and a value 100,000 levels deep written by
kdl. `test_stack.rb` refuses `Looped` and `Wrapped` from the main thread
and from another, in a child whose address space is limited, so that a
guard that failed would end the child and not the machine.

### What still ends the process

A parse deeper than the 256 MiB stack holds, about 41,000 levels or a
block comment of about 500,000 characters, still ends the process.
Parsed at 60,000 levels from the main thread and from another Ruby thread,
the process ended with `SIGSEGV` on Linux and Windows and with `SIGILL` on
macOS, and never hung. So does a read without end, or a write deeper than
a Ruby thread's stack holds, that runs on the calling thread because no
thread can start, since the guard cannot measure that thread's stack. A document nested that deeply takes about 160 KB
of text. The RDoc and the README give these depths and advise parsing a
document from an untrusted source only after limiting its size.

### Why a Ruby thread used to hang

Before the gem had its own stack, an overflow on a Ruby thread other than
the main one hung the process on Linux and macOS (setdef/Ferro#276) when
the `SystemStackError` left the thread, and a probe that rescued the error
in the thread saw it and went on. Ruby's handler for a fault near the stack
pointer raises `SystemStackError` by jumping to the thread's latest tag
(`signal.c:806-867` at Ruby v4.1.0-preview1). With the GVL released, that
tag is the `rb_protect` that `gvl.rs` wraps around
`rb_thread_call_without_gvl`, so the jump skips the end of its blocking
region (`thread.c:194-206`), which takes the GVL back.
The thread then ran Ruby code with its status still `sleep`, and when it
ended, the main thread waiting in `join` was never woken (a probe on Linux
saw the worker gone and the main thread waiting on a futex). Calls that
hold the GVL, such as `debug`, raised the error on the joining thread as
Ruby does. That reading of the hang is inferred from the probe and the
source, not from a debugger. On Windows the same overflow ended the
process. Neither can happen now short of the depths above, where the
fault is on a thread Ruby does not know, which no tag catches.

## The GVL

`parse`, `parse_v2`, `from_str`, and `to_s` of a document and of a node,
the `parse` and `from_str` of an entry and of an identifier, a document's
`len` and `is_empty`, which print it to count its bytes, `De.from_str`, and
the serialization and print of `Se.to_string` and `Se.to_document`, run with
the GVL released (`gvl.rs`), as do `parse_v1`, `v1_to_v2`, and `v2_to_v1` in
a build with `v1`. Parsing and printing take time in proportion to the
document, long enough for a large one to stall every other Ruby thread. The input is copied to a Rust String first, and the
work runs on Rust values alone: a parse builds the Ruby document and the
diagnostics after it returns. `debug`, `==`, and `hash` keep the GVL,
since for a document nested 64 levels or less they take about as long as a
call into Ruby does to give it back, and a deeper one waits for a thread
("Stack overflow").

The call has no unblocking function, since kdl cannot cancel work, so
`Thread#kill`, `Thread#raise`, and Ctrl-C take effect when the call
returns. `gvl.rs` is ferro-usage_lib's, without its `Failure` type. Its
`unsafe` block, which Ruby's `rb_thread_call_without_gvl` needs, has a
`SAFETY` comment citing Ruby's source, and `test_gvl.rb` fails if the block
is removed ("Test hooks").

### Test hooks

The GVL tests decide when a call ends, with no clock, through two private
singleton methods of `Native`: `gvl_releases` counts each piece of work
that started without the GVL, and `gvl_hold` holds work that starts, on
the thread that runs it without the GVL, until a test lets it go. A test
makes its call on a worker thread, waits until the count grows, and lets
the work go on (`KdlSuite#releases_during`). The main thread can run
meanwhile only because the work released the GVL; work that held it
would wait for a release that no thread could make, until the watchdog
(`tasks/test_watchdog.rb`) ended the run. So a slow or loaded machine
cannot fail a test, and the tests parse and print a thousand nodes, not
sixty thousand.

The tests do not count the wakes of a thread that sleeps a millisecond
at a time, which a call that released the GVL does not promise: `Se`
walks a value with the GVL held and serializes it without, and a thread
back from a released region takes the lock straight back when the thread
it woke has not started yet (`thread_pthread.c:846-867` and `:1055-1066`
at Ruby v4.0.9), so the wakes a call allows depend on its share without
the lock and on the machine. A test that asked for twenty failed on a
macOS runner, which woke the thread 12 times during a 0.45 s
`Se.to_document`. ferro-arboard's and ferro-notify_rust's tests count
releases for the same reason.

A gem adds nothing its crate lacks, so the hooks exist only in a build
with the empty `test-hooks` feature, which `extconf.rb` turns on for
`--enable-test-hooks` and only the repository's compile task passes (the
`bind-crate` skill, "Test hooks"). The feature is not one of
`Ferro::Kdl::FEATURES`. Such a build defines `Native::TEST_HOOKS`;
`tasks/ferro_gems.rb` gives kdl `test_hooks: true`, so the packaging check
rebuilds the extension from the package and its smoke script fails on the
marker.

## Ractors

The extension marks itself Ractor-safe with `rb_ext_ractor_safe(true)`,
and the `SAFETY` comment on that block in `ext/ferro_kdl/src/lib.rs`
gives the reasons from Ruby's `extension.rdoc`. `Native::Document`,
`Native::Node`, and `Native::Entry` hold a place in a tree that nothing
changes while another place holds it ("Changes"), and a frozen one
refuses every change. kdl's document, node, entry, and error are `Send`
and `Sync`, which `document.rs`, `node.rs`, and `entry.rs` assert at
compile time, so a release that took either away fails the build. Their
classes are `frozen_shareable`, so a frozen native value, which every
reader's copy holds, is shared, never copied.

A document, node, or entry the caller owns holds an unfrozen native
value, so another Ractor sent one gets a copy, by the translation
table's row for a value that is `Send` and not frozen. Ruby 4.0 makes
the copy with `clone`, which runs `initialize_copy` on the Ruby object and
then on the native value, and Ruby 4.1 copies the native value through
its `_dump_data` and `_load_data`, which answer and load a
`Native::Snapshot` of the place, frozen and shareable (`place.rs`). Either
way the copy shares the tree until either side changes it, which copies
it first, so no tree is changed under another Ractor.
`Native::Snapshot` refuses `Marshal.dump` in the words Ruby used before
the hooks existed (`no _dump_data is defined for class
Ferro::Kdl::Native::Document`), since kdl has no format for a tree but
its text. `test_ractor.rb` runs a parse in another Ractor, sends an
unfrozen document and changes each side apart, and shares a shareable
one; `test_changes.rb` drives the hooks directly, since a Ractor's copy
calls only one pair of them on any one Ruby.

`Init_` resolves magnus's lazy class lookup for each wrapped type,
`Document`, `Entry`, `FormatConfig`, `FormatConfigBuilder`, `Identifier`,
`Node`, and `Snapshot`, on the main Ractor, so that Ractors which
each make their first object at once never race for it
([ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ractors", has the hang). The test
helper's `ClassLookups.watch` fails a test in which magnus looks a class up,
so a wrapped type added later without the line fails the suite that wraps it.

On Windows the Ractor tests run in a child Ruby, because of the Ruby 4.0
bug [ferro-arboard's design](../../../arboard/docs/contributors/design.md), "Ruby 4.0's Ractor barrier on Windows",
traces, and the gem's README describes it for users.

## Printing

kdl prints a parsed document as it was read, with exceptions the crate's
tests do not see, since its compliance test formats each document
with `autoformat_no_comments` before it compares (`tests/compliance.rs:117-122`). Of the 232 documents with an expected file, 227 print back byte
for byte through the gem. Five do not, and `test_parse.rb` pins what kdl
prints for each, so a release that fixes one fails the test and the RDoc's
list changes with it: a comment or space between a node's type annotation
and its name is dropped (`(type)/*hey*/node`, `(type/*hey*/)node`,
`(type) node`, and `( type)node` all print as `(type)node`), and the space
and the line break between a node's closing brace and the next node are
dropped (`} \nnode2` prints as `}node2`).

### Printing too deeply

`Display` writes an indent for a node without format data, and one before
the closing brace of a node whose children have none, as `{:indent$}`
(`src/node.rs:835` and `:864`), and gives each level's children the indent
plus four (`:862`; `src/document.rs:545`). Rust's format width is 16 bits,
so `core::fmt` panics with `Formatting argument out of range` once an
indent passes 65,535: for such a node 16,384 levels below the one printed,
the 16,385th level. A node with format data writes the text it kept, so a
parsed document prints at any depth, and so does one that `autoformat`
changed, since `autoformat` changes the format a node has and gives none
to one without (`src/node.rs:277-289`). `KdlNode::new` gives a node a
format (`src/node.rs:62-65`) and `KdlDocument::new` gives its document
none, so a tree built through the API has documents without format, and
the panic comes at the closing brace of a node with children at the
16,385th level. A node that `clear_format` or `clear_format_recursive`
reached has none either.

The gem refuses those prints first (`print.rs`), as the error rule asks
(`translation.md`, "The error rule"): `KdlDocument#to_s`, `#len`, and
`#is_empty`, which print, and `KdlNode#to_s` raise `RangeError` with kdl's
text, the class the rule names for a value outside a range.
`KdlEntry`, `KdlIdentifier`, and `KdlValue` write no indent, and `debug`
is a derived `Debug`, which writes none either. A tree that nests 16,384
levels or fewer skips the check, which the cached depth answers ("A thread
with a large stack"). A deeper tree is walked without recursion, from the
document or node printed, since `Display` counts its indent from there and
not from the top of the tree. The walk looks for a node at level 16,384 or
below that has no format, or whose children have none. That is every case
where kdl panics and no other, since a print reaches every node. Rust
tests drive the real panic at 16,384 and 16,385 levels for each of the two
writes, to pin the text and the boundary, and compare the check with kdl's
answer. They build towers whose nodes keep their format except the
deepest, since a tower with none writes 4 * 16,383 columns for each level
above, about 540 MB. `test_print_width.rb` tries the Ruby calls on a Ruby
thread at 16,385 levels with no format, which refuse before they print. The
success side of the boundary is the Rust tests' alone, for that cost.

## Conformance data

The crate's tests are the answer key, read from the crate Cargo
unpacked at the locked version, as ferro-idna reads idna's: its 320
compliance documents (`tests/test_cases`) and the `failure_tests` module
(`src/v2_parser.rs:2095-2557`), whose inputs and expected diagnostics
`test_failures.rb` ports, with each diagnostic's span, message, label,
help, and severity, through `parse`, `parse_v2`, and `from_str`.

The suite has 88 documents without an expected file, which the suite's
README says "indicates that parsing for that case should fail", but
kdl's test does not check it: the check is commented out
(`tests/compliance.rs:107-108`). Three of the 88 parse under kdl 6.7.1:
`hex.kdl` (`node 0xabcdef1234567890`),
`multiline_raw_string_single_line_err_fail.kdl` (a multi-line raw string
written on one line), and `unicode_delete_fail.kdl` (U+007F in a bare
identifier argument). `test_parse.rb` pins the three, and the other 85 raise
`KdlError`.

## Cargo features

kdl's `[features]` are `default = ["span", "serde"]`, `span`, `v1`, and
`v1-fallback` (`Cargo.toml:46-53`); `serde` and `kdlv1` are the features
Cargo makes for the optional dependencies of those names (`Cargo.toml:75-78`).
The gem's dependency line takes `default-features = false` and
`features = ["span", "serde"]`.

- `kdlv1` is the feature Cargo makes for kdl's optional dependency on kdl
  4.7.1, which no feature lists with `dep:` (`Cargo.toml:52`, `:75-78`).
  Only `v1` turns it on, and no code in kdl is gated on it, so it is
  dropped, by `cargo-features.md`'s sorting, as rfd's features of that kind
  are. The gem's `v1` is what compiles kdl 4.7.1.
- `span` is built in. It adds `span` and `set_span` on four types and the
  span fields of what the parser makes, which Ruby reaches, and it
  excludes nothing. It stays on the dependency line, so
  `--no-default-features` cannot remove it.
- `serde` is built in, by `cargo-features.md`'s sorting: it gates only
  `pub mod de` and `pub mod se` (`src/lib.rs:213-215`), which Ruby
  reaches through `De` and `Se`, and it excludes
  nothing and changes nothing else. It stays on the dependency line too.
  Dropping it as a feature that reaches only Rust, as url, global-hotkey,
  and time drop theirs, lost on setdef/Ferro#273: those features add
  serde's traits to the crate's types, while kdl's adds functions a Ruby
  caller can match on Ruby's data.
- `v1` and `v1-fallback` change behavior, so `cargo-features.md` offers
  them at install: `v1` adds `parse_v1`, `v1_to_v2`, `v2_to_v1`, and
  `ensure_v1`, and changes what `KdlEntry::autoformat` writes for a kept
  format (`src/entry.rs:184-185`), and `v1-fallback` changes what every
  `parse` accepts, though `KdlNode::from_str` does not fall back
  (`src/node.rs:812-818`). Both are offered: `parse` is `parse_v2` without
  `v1-fallback` (`src/document.rs:347-369`), and a Rust test pins that.

`[features]` is `default = []`, `v1 = ["kdl/v1"]`, and `v1-fallback =
["v1", "kdl/v1-fallback"]`, with `span` and
`serde` kept on the dependency line. `extconf.rb` reads `--features` and
`--no-default-features` as the other gems' do, and `Ferro::Kdl::FEATURES`
lists what the build has, from `Native.features`, which reads `cfg!`.
`parse_v1` and its native functions exist only in a build with `v1`
(`lib/ferro/kdl/v1.rb`, `sig/ferro/kdl/v1.rbs`, the `feature_sigs` row),
as the platform row of `translation.md` has it. The option sets are
`v1 => --features=v1` and `v1-fallback => --features=v1-fallback` on every
platform, since kdl is pure computation,
and CI's `options` job runs each on Linux. The tests branch on `FEATURES`,
so the default build fails when `v1` leaks into it
(`test_features.rb`), and a build with it ports kdl's own
`v1_to_v2_format` test, which pins the changed `autoformat`, and its
`v1_v2_conversions` test (`test_v1.rb`), which reads the two conversions on
the crate's Zellij document. The test's last two assertions call
`detect_v1` and `detect_v2`, which are `pub(crate)` (`src/document.rs:475`,
`:507`), so they are outside the crate's public API and the gem does not
bind them ("Deprecated, hidden, and private items" in
[`translation.md`](../../../../docs/contributors/design/translation.md)).

### Falling back to KDL 1

kdl's `v1-fallback` is `["v1"]` (`Cargo.toml:53`), so a build with it has
everything `v1` adds. The gem's is `["v1", "kdl/v1-fallback"]` for the same
reason: the gem's own `v1` is what compiles `parse_v1` and its siblings, so
a feature that forwarded only to kdl's would leave kdl with `parse_v1` and
the gem without it. `FEATURES` lists both, `["v1", "v1-fallback"]`, and
`feature_sigs` gives the build the same files `v1` has, since it adds no
method of its own.

Nothing in the native layer changes. `parse`, `from_str`, and `De.from_str`
call the crate's `parse`, `FromStr`, and `de::from_str`, so the crate's `cfg`
decides what they do, and the gem keeps the behavior of each (the tests in `test_features.rb`, on both
sides of the feature, and `test_v1_fallback.rb`, in a build with it):

| Call | Without `v1-fallback` | With it |
|---|---|---|
| `KdlDocument.parse`, `.from_str` | KDL 2 only (`src/document.rs:347-351`) | KDL 2, then KDL 1 (`:352-368`); `from_str` calls `parse` (`:521-527`) |
| `KdlNode.parse` | KDL 2 only (`src/node.rs:338-341`) | KDL 2, then KDL 1 (`:343-347`) |
| `KdlNode.from_str` | KDL 2 only | KDL 2 only (`:812-818`) |
| `KdlEntry.parse`, `.from_str` | KDL 2 only (`src/entry.rs:204-214`) | KDL 2, then KDL 1; `from_str` calls `parse` (`:469-475`) |
| `KdlIdentifier.parse`, `.from_str` | KDL 2 only (`src/identifier.rs:97-107`) | KDL 2, then KDL 1; `from_str` calls `parse` (`:167-173`) |
| `De.from_str` | KDL 2 only, and `De::Error` for KDL 1 text | KDL 2, then KDL 1, since `de::from_str` parses with `FromStr` (`src/de.rs:395-399`), which calls `parse` for a document (`src/document.rs:521-527`) |

KDL 1 text that KDL 2 reads is read as KDL 2: the fallback runs only when
the first parse fails. When neither version reads the text, a document
raises the error of the version `detect_v1` says it was meant for (KDL 1's
where the text has ` true`, ` false`, ` null`, `r#"`, a quote that ends a
line, or a first line that says `kdl-version 1`; `src/document.rs:507-519`),
and KDL 2's otherwise (`:355-364`); a node, an entry, and an identifier
always raise KDL 2's, as the crate's text for each says. `detect_v1` is
`pub(crate)`, so the gem does not bind it, and the RDoc describes its
effect without it. Rust tests pin the choice on both sides, and a Ruby test
runs each text through `parse` and `from_str`, which the two raise alike.

The fallback runs on the same thread, without the GVL, as `parse` does, so
it reads a document as deep as `parse_v1` does, and a KDL 1 document it
reads costs `parse_v1`'s memory ("KDL 1"), through `De.from_str` as much as
through `parse`. A document that KDL 2 reads, or that neither version reads,
costs a KDL 2 parse and, where KDL 2 fails, a
KDL 1 parse that fails. `test_v1_fallback.rb` reads 700 levels through
`parse` on a Ruby thread and checks that the GVL is released.

The method documentation of each reader cannot differ between builds, since
RBS declares a method once, so each says what the crate's `parse` does with
and without the feature, and the gem's README and the `Ferro::Kdl` page say
how to choose it.

### Converting from kdl 4.7.1's types

A build with `v1` has six `From` impls from kdl 4.7.1's types, which kdl
does not re-export (`src/lib.rs:189-215` names nothing of `kdlv1`):
`From<kdlv1::KdlDocument>` (`src/document.rs:458`),
`From<kdlv1::KdlNode>` (`src/node.rs:391`), `From<kdlv1::KdlEntry>`
(`src/entry.rs:386`), `From<kdlv1::KdlIdentifier>` (`src/identifier.rs:118`),
`From<kdlv1::KdlValue>` (`src/value.rs:246`), and `From<kdlv1::KdlError>`
(`src/error.rs:121`). The gem binds none of them, by the row of
[`translation.md`](../../../../docs/contributors/design/translation.md) for an impl converting into or from a
type of another crate that the crate does not re-export. No Ferro gem binds
kdl 4.7.1, which is not kdl's latest release, and magnus raises `TypeError`
for a value that another extension wraps (ADR 003), so no Ruby value holds
one of those types and each impl is impossible to bind. A Rust caller depends on kdl 4.7 itself and
converts a value it parsed there. `parse_v1` on the four types is that parse
and the conversion in one call (`src/document.rs:377-380`,
`src/node.rs:352-355`, `src/entry.rs:218-221`, `src/identifier.rs:111-114`),
and the RDoc of `KdlDocument.parse_v1` names the six impls and says so. The
conversions of a value and of an error happen inside those calls.

### Converting between the versions

`v1_to_v2` and `v2_to_v1` take a String and answer a String
(`src/document.rs:385-399`). Each is the crate's own composition, a parse,
`ensure_v2` or `ensure_v1` on the document, and `to_string`, and the gem
calls the crate's function whole rather than composing the Ruby methods,
so a release that changed the composition changes the gem's answer with it.
Both run as a parse does: without the GVL, on the thread with the large
stack (`stack::deep`), the text copied to a Rust String first, and the
document dropped on that thread, where kdl's `Drop` has the stack to
recurse. Their error is a `KdlError`, from the parse, answered as
`[input, diagnostics]` for Ruby to raise, as a parse answers it. Neither
takes a document, so neither has a `Tree` to count levels in.

`ensure_v1` is the `&mut self` row, as `ensure_v2` is: it changes the
receiver, answers `nil`, reaches deep, so `Reach::Deep` runs it on the large
stack for a tree nested more than 64 levels, and the tree counts its levels
again afterward. kdl 4.7.1's identifier type, which it builds a node's name
and annotation from (`src/node.rs:374-379`), and the `i64` it writes an
Integer through (`src/entry.rs:371`) are the crate's, and neither reaches
Ruby.

That `*i as i64` cuts an Integer to its low 64 bits when an entry has no
format and `ensure_v1` writes it from its value: `2**63` is written
`-9223372036854775808` and `2**64` is `0`. It is the crate's behavior, so the
gem keeps it, and the RDoc of `KdlEntry#ensure_v1` says so, with
`test_ensure_v1_cuts_an_integer_without_a_format_to_an_i64` and a Rust test
pinning it. An entry that kept its format keeps the text it was read with.

The facts that constrain these on setdef/Ferro#273, measured in a Rust
program on kdl 6.7.1 with `v1`: `v1_to_v2` reaches as deep as `parse_v1`
and its memory grows with the square of the depth, as `parse_v1`'s does;
`v2_to_v1` reaches as deep as KDL 2's parse; `ensure_v1` takes about 2 KB
of stack for each level (2,032, 2,000, and 1,760 levels to a MiB on Linux,
macOS, and Windows), about 520,000 levels on 256 MiB; and none panicked.
`test_v1.rb` runs a document for each on a Ruby thread: 700 levels for
`v1_to_v2`, deeper than the 1 MiB thread holds for kdl 4.7.1's parse, and
12,000 levels for `v2_to_v1` and for `ensure_v1` on a document and a node,
and that the conversions release the GVL.

Declaring `v1` adds six packages to `Cargo.lock`, all of kdl 4.7.1's
parser, which `parse_v1` needs and the gem has no way to do without: kdl
4.7.1 itself, miette 5.10.0 and miette-derive 5.10.0 (its error type),
thiserror 1.0.69 and thiserror-impl 1.0.69, and once_cell 1.21.4. They
are linked only into a build with `v1`; Cargo locks every declared
feature, and a default build compiles none of them. A precompiled gem
carries the defaults, so it does not link them.

## Precompiled gems

CI builds the gem precompiled for each platform that "Precompiled
gems" in [`repository.md`](../../../../docs/contributors/design/repository.md) lists, in every run, and a
release tag's run puts those gems in the release. The precompiled gem packs the source gem's files, so it carries
`NOTICE` as the source gem does, and its `LICENSE-DEPENDENCIES.md`
quotes the kdl crate's `NOTICE` again beside every other crate's. The
extension is built in rb-sys's release profile, the profile "What a level
costs" measured. kdl declares `Apache-2.0` and the crates it links
declare their own, so no license text beyond the source gem's and
`LICENSE-DEPENDENCIES.md` is added. The gem's smoke script parses a
document, prints it back byte for byte, and raises kdl's error with a
diagnostic for text that is not KDL.
