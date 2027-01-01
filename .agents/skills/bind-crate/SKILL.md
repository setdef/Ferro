---
name: bind-crate
description: Binds a Rust crate's public API to a Ferro gem one to one, or changes an existing binding. Covers reading the crate at its exact version, listing its public API in working notes, the Rust-to-Ruby translation, test-first work against the real crate, panic and image-style guards, platform extensions, SPDX attribution, and finishing a binding. Use when adding a gem under gems/, binding a new crate release, or changing what a gem exposes.
---

# Bind a crate

CONTRIBUTING.md and AGENTS.md are the contract, and ADR 006
(`docs/contributors/adr/006.md`) records the order a gem follows.
`docs/contributors/design/translation.md` holds the translation table. This
skill is the workflow around them. Read both first, then
`docs/contributors/documentation_style.md` before writing prose.

## 1. Find the authority, never guess

| Source | Where |
|---|---|
| The crate you bind | Its latest release on crates.io, in every gem (`docs/contributors/design/repository.md`, "Versions and releases"). Add it to the gem's `Cargo.toml`, run `cargo metadata --format-version 1` in `gems/<name>`, and read the directory of the package's `manifest_path`. |
| magnus, rb-sys | The locked copies, found the same way. `pins:check` keeps every gem on the same ones. |
| The crate's dependencies | The locked copies again, when the crate's behavior depends on them (arboard's PNG encoder asserts its buffer length). |
| Ruby itself | The tag of the Ruby version you run (`gc.c` at `v4.0.1`, for example). |

Record every version you read. Cite `file:line` at that version for every
API you bind and every behavior you rely on. A claim you could not check is
marked UNVERIFIED, not stated as fact.

## 2. Enumerate before you design

List the crate's whole public API from its source, not its docs, in working
notes you keep outside the repository: every `pub` type, function, method,
field, enum variant, trait and trait method (platform traits included),
every `#[cfg]` that gates one, and every Cargo feature. Each row gets its
citation, its Ruby counterpart, and a status: bound, translated (say how),
or deferred (only if impossible to bind in Ruby; say why it is impossible).
A deferral for cost, a missing test resource, an unsettled upstream API, or
no user needing it is unfinished work, which CONTRIBUTING.md ("What the
project is") says keeps a gem from 1.0.0, and it goes in a GitHub issue.
Nothing is left off the list because it looked unimportant. The notes are
working material. What lasts is the code, its RDoc, and the gem's design
document, `gems/<name>/docs/contributors/design.md`, which says what the gem
deliberately does not bind and why (CONTRIBUTING.md, "Writing things down").

## 3. Translate, never port Rust machinery

Follow the translation table. In short: names stay; `Result` raises; each
error variant is a class with the crate's `Display` text; `Option` is
`nil`; strings, bytes, and paths are Strings; public-field structs are
`Data.define`; builders hold their receiver; lifetimes and `Send` bounds
disappear; a consumed value raises on further use; Cargo features are built
in, dropped, or offered as `docs/contributors/design/cargo-features.md`
sorts them; platform items exist only on their platform. A case the table
does not cover is a design decision: make it while you build, by ADR 006's
order, and record it as built, in the gem's design document and in the RDoc
a user reads.

Keep the native layer thin. Ruby owns the public API, with RDoc and RBS;
Rust exposes the smallest set of methods that reach the crate, private
except where a gem defines a public method in Rust and documents it on its
declaration in `sig/` (ADR 005, `docs/contributors/adr/005.md`), each
citing the crate function it calls.

## 4. Test first, against the real crate

- Write the test, run it, and watch it fail for the reason you expect.
- Port the crate's own tests and examples. They are the answer key.
- Test against the real crate and the real system resource. When a test
  changes state the user owns (the clipboard, a keyring), save and restore
  it around the suite.
- A test that uses the session's desktop (the clipboard, a notification, a
  dialog, a hotkey) goes in the gem's `test/desktop/`, which only the gate
  runs (`docs/contributors/design/gate.md`, "The desktop tests"), and the
  helper guards the gem's way onto the desktop with `Desktop.guard`.
- A test never skips because of the system it runs on (CONTRIBUTING.md,
  "Quality gates"). When systems answer differently, pass the answer in as
  a value, so the test runs everywhere. A test of code that exists on one
  system only goes in a file that starts with `return unless` that
  system, so no other system defines it
  (`gems/arboard/test/desktop/test_macos.rb`).
- For each behavior, name the test that fails if its line is reverted, and
  spot-check by reverting the line, running the test, and restoring it.
- Code Ruby cannot reach (panic capture, a pure conversion) gets a Rust
  unit test.

### Test hooks

A test sometimes needs a probe inside the native layer, such as how many
events wait in a channel. The crate has no such method and a gem adds
nothing its crate lacks, so the hook exists only in the repository's own
build. ferro-global_hotkey is the model
(`gems/global_hotkey/docs/contributors/design.md`, "Test hooks"):

- `Cargo.toml` of the extension declares an empty feature,
  `test-hooks = []`, and the Rust code gates each hook behind
  `#[cfg(feature = "test-hooks")]`. The hooks are private singleton
  methods of `Native` (`define_private_method` on its singleton class), so
  `rbs:parity` and the shipped signatures never see them. The same block
  sets a `Native::TEST_HOOKS` constant, which marks a build that has them.
- `extconf.rb` adds the feature with
  `r.features += ["test-hooks"] if enable_config("test-hooks", false)`.
  The Make variable alone cannot add a feature; rb_sys passes
  `--features` only when the list is not empty.
- The gem's `FerroGem` in `tasks/ferro_gems.rb` says `test_hooks: true`.
  The compile tasks then pass `--enable-test-hooks` to extconf.rb through
  rake-compiler's `config_options`, Clippy runs with and without the
  feature, and the Rust tests run with it.
- The hooks are off unless the installer passes `--enable-test-hooks`
  (`gem install -- --enable-test-hooks`, a Bundler build config, or
  `CONFIGURE_ARGS`), which only the repository's own build does. The
  packaging check therefore compiles such a gem's extension again from the
  unpacked package, with no options, reusing the shared target directory
  (`PackageCheck::Target#rebuild`), and the gem's smoke script aborts if
  `Native.const_defined?(:TEST_HOOKS)`. Add that check to a new gem's
  smoke script.
- A test that uses a hook says so and notes that the hook exists only in
  the repository's build.

## 5. Guard the boundary

Work through [references/parity-checklist.md](references/parity-checklist.md).
Above all: no input reachable from Ruby may panic the crate, because magnus
turns a panic into Ruby's uncatchable `fatal`. Wrap every call into the
crate in `catch_unwind`, and refuse, with the crate's own error, any input
you know the crate panics on.

## 6. Attribute

Code or prose derived from the crate gets an SPDX snippet with the crate's
license and copyright line. Ruby and RBS files wrap the markers in
`#--`/`#++`, and in `sig/` the markers stand a blank line from any
declaration, so that RDoc reads them as no declaration's documentation;
see `gems/arboard/lib/ferro/arboard/error.rb`.

## 7. Finish

- Signatures in `gems/<name>/sig/` for every public method; platform-only
  signatures in their own file, listed in the gem's `platform_sigs`
  (`tasks/ferro_gems.rb`) so `rbs:parity` skips them elsewhere.
- Doc comments in Context-Problem-Solution form, citing the crate, on the
  declarations in `sig/`, in Markdown, with none above a definition in
  `lib/` (CONTRIBUTING.md, "Writing code"); no endless `def x = y`.
- A line in the gem's CHANGELOG for anything a user can observe.
- The gem's README and `arboard_version`-style metadata name the crate
  version. Every README carries the Certified Shovelware badge directly
  under its title: in RDoc,
  `{rdoc-image:https://justin.searls.co/img/shovelware.svg}[https://justin.searls.co/shovelware/]`.
- `bundle exec rake gate:<name>` while you work. When you finish, walk your
  notes item by item and mark each done or deferred as impossible in Ruby
  (anything else is unfinished work, with an issue; see CONTRIBUTING.md).
- Commit and push as CONTRIBUTING.md says ("Committing to the trunk",
  "Commit messages").
- A new gem starts at `0.1.0` with its entries under Unreleased, and
  its README installs it from RubyGems.org by its name, as
  `gem install ferro-<name>` does. Once the gem has its gemspec, run
  `bundle exec rake cutter:packages`, which writes the gem into
  `.config/cutter.yml`, and then `cutter lint`. Give the gem its docs site
  with a `.config/rdoculous/config.kdl` in its folder that holds its `name`
  and `tags`, as ferro-dirs's does. With no release before it, Cutter
  releases it as `0.1.0` once a `trunk` run passes
  (`docs/contributors/design/repository.md`, "Releasing through Cutter").

The mistakes that shaped these rules are in
[references/lessons.md](references/lessons.md). Skim it before designing.
