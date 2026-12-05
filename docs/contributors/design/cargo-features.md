<!--
SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>

SPDX-License-Identifier: CC-BY-SA-4.0
-->

# Cargo Features

A Rust crate's Cargo features are optional parts chosen at compile time.
A Rust app developer picks them in their own `Cargo.toml`. A Ferro gem
compiles on the app developer's machine at install, so the same choice
can be theirs. This document says how each gem sorts its crate's
features, and how an app developer chooses one at install. Read it
before you bind a crate's features, offer one, or change how a gem
builds them.

Every gem's `Cargo.toml` follows the sorting. The gems in the
offered-features table take a choice at install, through tasks the
repository shares among them; every other gem builds its crate's
defaults plus its built-in features.

## Built in, dropped, or offered

Every feature is one of three kinds.

| Kind | Rule | Features |
|---|---|---|
| **built in** | adds something Ruby code reaches, or the gem's native layer uses, and excludes nothing | every feature not listed below |
| **dropped** | reaches only Rust: another crate's traits, a Rust runtime or logger, a target Ruby lacks, a crate's own test harness | time's `rand`, `rand08`, `rand09`, `rand010`, `quickcheck`, `wasm-bindgen`; notify-rust's `tokio`, `z-with-tokio`, `env_logger`, `debug_namespace`; arboard's `wl-clipboard-rs`; url's `debugger_visualizer`; url's, global-hotkey's, and time's `serde`, global-hotkey's `tracing`, time's `serde-human-readable` and `serde-well-known`, usage-lib's `miette` and `clap`, and rfd's `glib-sys`, `gobject-sys`, `gtk-sys`, `pollster`, `wayland-backend`, `wayland-client`, and `wayland-protocols`, and kdl's `kdlv1` |
| **offered** | changes or replaces behavior a Ruby caller can observe, excludes another feature, or needs a library or environment not every machine has; the default for every feature that is not built in or dropped | the offered-features table |

A dropped feature is translated away, like a lifetime: no flag reaches
it. An offered feature keeps the crate's default. The gem's default
build is the crate's default features plus every built-in one, so
`gem install` gives what a Rust program depending on the crate gets.

### Features that reach only Rust

- time's `rand08`, `rand09`, `rand010`, and `quickcheck` implement other
  crates' traits, and time's `wasm-bindgen` compiles only for
  WebAssembly.
- notify-rust's `tokio` and `z-with-tokio` only choose the runtime zbus
  runs its connections and its `block_on` on (notify-rust 4.19.0
  `Cargo.toml:68`, `:74-78`; zbus 6.5.0 `src/runtime/mod.rs:57-93`,
  `src/utils.rs:139-184`). That leaves notify-rust's API, errors, and
  messages as they are, while the gem drives every future it polls
  itself ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md), "tokio and
  z-with-tokio").
- notify-rust's `env_logger` is an optional dependency that `src/` never
  uses (`Cargo.toml:119-121`).
- arboard's `wl-clipboard-rs` only turns on its optional dependency of
  that name (arboard 3.7.0 `Cargo.toml:45`). No arboard code is gated on
  it: the Wayland clipboard is gated on `wayland-data-control`
  (`src/platform/linux/mod.rs:8`, `:22`, `:127-133`), which implies it, so
  a build that offers `wayland-data-control` builds it too
  ([ferro-arboard's design](../../../gems/arboard/docs/contributors/design.md), "Dependencies and Cargo features").
- notify-rust's `debug_namespace` only switches
  `NOTIFICATION_DEFAULT_BUS`, a `#[doc(hidden)]` static, to
  `de.hoodie.Notifications` (`src/xdg/mod.rs:41-48`), which puts it with
  the features that reach only hidden items (the offered-features
  section's last paragraph).
- url's `debugger_visualizer` cannot build from the published crate
  ([`gems/url/docs/contributors/design.md`](../../../gems/url/docs/contributors/design.md), "Cargo features").
- rfd's `glib-sys`, `gobject-sys`, `gtk-sys`, `pollster`,
  `wayland-backend`, `wayland-client`, and `wayland-protocols` are the
  features Cargo makes for optional dependencies that no feature lists
  with `dep:` (rfd 0.18.0 `Cargo.toml:91-134`). Each only compiles its
  crate, which rfd's code reads only under `gtk3`, `xdg-portal`, or
  `wayland`, and those turn it on ([ferro-rfd's
  design](../../../gems/rfd/docs/contributors/design.md), "Backends and Cargo features").
- kdl's `kdlv1` is the feature Cargo makes for its optional dependency on
  kdl 4.7.1, which no feature lists with `dep:` (kdl 6.7.1 `Cargo.toml:52`,
  `:75-78`).
  Only `v1` turns it on, and no code in kdl's `src/` is gated on
  `feature = "kdlv1"`: the `v1` code names the crate directly
  ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Cargo features").

### Features that change or replace behavior

One build cannot hold both sides of these.

- kdl's `v1` adds `parse_v1`, `v1_to_v2`, `v2_to_v1`, and `ensure_v1`,
  and changes what `KdlEntry::autoformat` writes for a kept format
  (`src/entry.rs:184-185`). Its `v1-fallback` makes every `parse`, and the
  `FromStr` of all types but `KdlNode`, read KDL 1 where KDL 2 fails
  (`src/document.rs:347-369`, `src/node.rs:812-818`), so a text that
  raised `KdlError` is data ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Cargo
  features").
- usage-lib's `validation` evaluates expressions its default build
  refuses, and its `unstable_choices_env` reads choices from the
  environment.
- usage-lib's `cli-help` makes a parse answer `--help` with the help
  page, where usage built without it answers with the word `help`
  (usage-lib 7.5.0 `src/parse.rs:4681-4730`). Its default `docs`, and the
  `markdown` and `manpage` under it, each need `cli-help`
  (`Cargo.toml:45-64`), so a build can leave `cli-help` out only by
  leaving out the renderers with it, which takes them out of what Ruby
  can reach ([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Cargo
  features").
- rfd's `gtk3`, `gtk4`, and `xdg-portal` exclude each other: its build
  script panics unless exactly one is on (rfd 0.18.0 `build.rs:21-30`).
- time's `large-dates` widens years to ±999,999 and changes `Display`
  and RFC 2822 ([`gems/time/docs/contributors/design.md`](../../../gems/time/docs/contributors/design.md), "Large dates").
  ferro-time forwards it to time and to its vendored time-macros
  (`time_macros/large-dates`), as time's own feature turns on
  time-macros' (time 0.3.55 `Cargo.toml`), so the gem's macros read the
  wider years too.
- notify-rust's `preview-macos-un` replaces the macOS backend and its
  API (notify-rust 4.19.0 `src/lib.rs:183-204`), and works only inside a
  signed app bundle that Launch Services started; its tests build one
  around the test's Ruby ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md),
  "macOS with preview-macos-un").
- notify-rust's `z`, its default, is zbus. Beside `d` it makes every
  Linux call go through zbus unless `DBUSRS` is set, where a build
  without it goes through dbus-rs always and has no async methods
  (notify-rust 4.19.0 `src/xdg/mod.rs:410-475`,
  `src/notification.rs:547-565`), so a build can leave it out only by
  building `d` or `d_vendored` in its place, which notify-rust's README
  describes (`README.md:67-69`); with neither, notify-rust does not
  compile on Linux (`src/xdg/mod.rs:394-399`)
  ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md), "Cargo features and
  dependencies").
- arboard's `wayland-data-control` makes a clipboard on a Wayland
  session try the Wayland protocol before X11 (arboard 3.7.0
  `src/platform/linux/mod.rs:132-149`), which changes what a Ruby caller
  reads and writes there ([ferro-arboard's design](../../../gems/arboard/docs/contributors/design.md), "Wayland").

### Features that need what not every machine has

- rfd's `gtk3` and `gtk4` need GTK's headers.
- rfd's `common-controls-v6` makes the extension fail to load in a
  `ruby.exe` whose manifest does not select ComCtl32 v6, as the stock
  one's does not. That is a requirement the crate puts on its host
  application, so the gem supplies the equivalent, a manifest in its
  extension ([ferro-rfd's design](../../../gems/rfd/docs/contributors/design.md), "common-controls-v6").
- notify-rust's `d` links `libdbus-1`, and `d_vendored` builds it from
  source ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md), "Cargo features and
  dependencies").

A default feature that needs a system library may be left out at
install where the crate allows it, through `--no-default-features` and
the features wanted; rfd's `wayland` is such a case.

## Offered features

| Gem | Option | What it does | With the defaults |
|---|---|---|---|
| ferro-rfd | `--no-default-features --features=gtk3` | GTK3 dialogs on Linux, as Tauri's dialog plugin builds; needs GTK 3's headers | excludes `xdg-portal`, so it replaces the defaults; `wayland` serves only the portal (`src/backend/xdg_desktop_portal/window_identifier/mod.rs:8`) |
| ferro-rfd | `--no-default-features --features=gtk4` | GTK4 dialogs on Linux; needs GTK 4.10's headers or later | the same |
| ferro-rfd | `--no-default-features --features=xdg-portal` | the portal without `wayland`, so the extension builds and runs without libwayland; a Wayland parent is no parent ([ferro-rfd's design](../../../gems/rfd/docs/contributors/design.md), "Backends and Cargo features") | leaves out the default `wayland` |
| ferro-rfd | `--features=common-controls-v6` | on Windows, task dialogs with custom button labels; the extension carries the manifest that selects ComCtl32 6, and needs a resource compiler to build ([ferro-rfd's design](../../../gems/rfd/docs/contributors/design.md), "common-controls-v6") | coexists, and changes behavior |
| ferro-time | `--features=large-dates` | years to ±999,999; `+` before five-digit years; RFC 2822 refuses them | coexists, and changes behavior |
| ferro-notify_rust | `--features=preview-macos-un` | macOS UserNotifications, for a signed app bundle | coexists, and replaces the macOS API |
| ferro-usage_lib | `--features=validation` | evaluates an argument's `validate=` expression, where the default build refuses every value of such an argument (usage-lib 7.5.0 `src/parse.rs:3613-3655`); needs a C compiler for its parser's stack guard ([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Cargo features") | coexists, and changes behavior |
| ferro-usage_lib | `--no-default-features` | leaves out usage's help, Markdown, and man page renderers, with `Docs` and `UsageErr::TeraError`; a parse answers `--help` with the word `help` ([`gems/usage_lib/docs/contributors/design.md`](../../../gems/usage_lib/docs/contributors/design.md), "Cargo features") | replaces the defaults |
| ferro-usage_lib | `--no-default-features --features=cli-help` | keeps the help pages, `Docs::Cli`, and `TeraError`, and leaves out the Markdown and man page renderers, which need `pulldown-cmark` and `roff` | replaces the defaults |
| ferro-usage_lib | `--features=unstable_choices_env` | reads choices from an environment variable, and defines `SpecChoices#env=`, `#set_env`, and `SpecArgBuilder#choices_env` | coexists, and changes behavior |
| ferro-kdl | `--features=v1` | reads KDL version 1.0.0: `parse_v1` on the four types that parse, `v1_to_v2`, `v2_to_v1`, and `ensure_v1`; links kdl 4.7.1 and its dependencies, and a KDL 1 parse's memory grows with the square of the nesting depth ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Cargo features") | coexists, and changes behavior |
| ferro-kdl | `--features=v1-fallback` | implies `v1`, and every `parse`, and `from_str` but `KdlNode`'s, reads KDL 1 where KDL 2 fails ([ferro-kdl's design](../../../gems/kdl/docs/contributors/design.md), "Falling back to KDL 1") | coexists, and changes behavior |
| ferro-arboard | `--features=wayland-data-control` | on Linux and the BSDs, a clipboard on a Wayland session tries the Wayland data-control protocol before X11, as arboard leaves off by default; the Secondary selection then raises `ClipboardNotSupported`, a text read after `set_html(html, nil)` returns the HTML, and `wait_once` returns at once ([ferro-arboard's design](../../../gems/arboard/docs/contributors/design.md), "Wayland") | coexists, and changes behavior |
| ferro-notify_rust | `--features=d` | dbus-rs beside zbus on Linux, used while `DBUSRS` is set; needs libdbus-1's headers ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md), "The Linux handle with dbus-rs") | coexists |
| ferro-notify_rust | `--features=d_vendored` | the same, with libdbus compiled from libdbus-sys's source | coexists |
| ferro-notify_rust | `--no-default-features --features=d` | dbus-rs alone on Linux, for every call whatever `DBUSRS` holds, with no async methods, no `Future` there, and no `Error::Zbus`; needs libdbus-1's headers ([ferro-notify_rust's design](../../../gems/notify_rust/docs/contributors/design.md), "The Linux handle with dbus-rs") | leaves out the default `z` |
| ferro-notify_rust | `--no-default-features --features=d_vendored` | the same, with libdbus compiled from libdbus-sys's source | leaves out the default `z` |

A feature is offered unless offering it is impossible. The crate is the
only answer key ([CONTRIBUTING.md](../../../CONTRIBUTING.md), "The Tao
of Ferro"), so a feature that changes what a Ruby caller sees is part of
what the crate offers, and leaving it out until a project asks would
leave the crate's behavior unbound. A reason to drop a feature or to
leave it unoffered is one of these only:

- It reaches only Rust, as the dropped kind says.
- Building it is impossible, as url's `debugger_visualizer` is.
- It has no meaning outside what the crate's own harness does.

These are not reasons:

- No spec or project uses the feature.
- The feature needs something a Rust application supplies and Ruby's
  executable cannot, where the gem can supply the equivalent
  ([translation.md](translation.md), the host-application row).
- The feature's tests need a resource a test cannot yet launch, such as
  a signed application bundle.
- The crate calls the feature unsettled or unstable, since the gem binds
  what the crate's latest release offers, and a later release is a later
  gem release.
- An offered set costs a CI job.

A feature not yet offered is unfinished work, with an issue of its own.
Offering one is a `Cargo.toml` line, an option set in
`tasks/ferro_gems.rb`, a test job, and a CHANGELOG entry.

A feature that only exposes `#[doc(hidden)]` items, such as url's
`expose_internals`, or only changes one, such as notify-rust's
`debug_namespace`, is not offered, because those items are outside the
crate's public API ([translation.md](translation.md), the hidden-item
row).

## Choosing at install

Options are Cargo's `--features` and `--no-default-features`, with the
crate's feature names verbatim:

```sh
gem install ferro-time -- --features=large-dates
bundle config set --local build.ferro-rfd "--no-default-features --features=gtk3"
```

The second writes `BUNDLE_BUILD__FERRO___RFD` to the app's
`.bundle/config`; commit it, or set that variable where the app builds.
Cargo features exist only at compile time, so there is no choice at run
time.

Cargo's flags keep the crate's vocabulary. The alternatives each lose
something:

- Ruby's idiom, `--enable-gtk3` through `enable_config`, would be a
  second vocabulary for Cargo's, with no way to say "without the
  defaults", and it shares `$configure_args` with Ruby's own build
  flags.
- A gem per combination, such as `ferro-rfd-gtk3`, multiplies releases,
  and an app with two of them loads two copies of a crate, which
  notify-rust must not have ([repository.md](repository.md), "Which
  crates, in which gem").
- A Ferro environment variable, or rb_sys's `RB_SYS_CARGO_FEATURES`, is
  not stored per app by Bundler and is forgotten by `gem pristine`, and
  rb_sys's applies to every rb_sys gem and only once a feature is
  already passed.

Each gem's `Cargo.toml` lists the crate's defaults and offered features
in its `[features]` table, each forwarding to the crate's
(`gtk3 = ["rfd/gtk3"]`), with `default` listing the crate's defaults and
the dependency taking `default-features = false`. Built-in features stay
on the dependency line, so `--no-default-features` cannot remove them.

`extconf.rb` reads `arg_config("--features")` and
`arg_config("--no-default-features")` and hands them to rb_sys as
`r.features` and `r.extra_cargo_args`, beside `--locked`. Those six
lines, which `gems/rfd/ext/ferro_rfd/extconf.rb` holds, are copied into
each gem that offers a feature, since an installed gem ships only its
own folder. A gem with no offered feature declares no `[features]` of
its crate's, and its `extconf.rb` reads no flags, so mkmf ignores any
`--features` it is given; once its `extconf.rb` reads the flags too,
such a `--features` meets Cargo's refusal.

The `test-hooks` feature some gems declare is not an option an app
chooses: only the repository's build turns it on (the `bind-crate`
skill, "Test hooks").

### Bad choices fail at install, in the crate's words

Every refusal comes before the gem loads, as `Gem::Ext::BuildError`:

- A name the gem does not offer, dropped ones included, gets Cargo's
  `the package 'ferro_rfd' does not contain this feature: rand08`.
- An exclusive pair gets the crate's own check, so it cannot drift from
  the crate: rfd's
  ``You need to enable exactly one backend feature: `gtk3`, `gtk4` or `xdg-portal` for ...``.
  Where an exclusion lives only in a crate's docs, `extconf.rb` refuses
  before Cargo runs, naming both features. No crate a gem binds has such
  an exclusion.
- `--features` without `=` and a list, which mkmf reads as `true`, gets
  `extconf.rb`'s message: `--features takes a comma-separated list, as
  Cargo's does: --features=gtk3`.

### The extension says how it was built

A gem with offered features defines `FEATURES`, a frozen Array of the
feature names in its `[features]` table that its extension was compiled
with, read with `cfg!(feature = ...)`, as `Ferro::Rfd::PLATFORM` reports
the platform. An item a feature gates is defined only when that feature
is built, as the platform row of [translation.md](translation.md) has
it, so `respond_to?` answers. The process holds one copy of each gem, so
the choice is the app's. A library that needs a feature checks
`FEATURES` when required and raises, as a library that needs time's
default range of years does for `large-dates`.

### Precompiled gems carry the defaults

A platform gem runs no `extconf.rb`, so it ignores build options and
carries the default build. Ferro never ships one per option set. An app
developer who wants an option asks for the source gem as well:

```ruby
gem "ferro-rfd", force_ruby_platform: true
```

`FEATURES` shows which build loaded. Fledge, which compiles an app's
gems for its bundle, passes the bundle's `build.<gem>` settings through;
how is Fledge's to design.

### Bundler's caveats

Bundler treats an installed gem as done (`source/rubygems.rb:165-169`),
so changing `build.<gem>` rebuilds nothing until
`bundle pristine ferro-rfd`, which reads the setting again. Bundler's
`global_gem_cache` keys built extensions by platform, Ruby, source, and
gem version, not build options (`source.rb:81-88`), so with it on, one
app can receive another's build. Each offering gem's README says both,
and `FEATURES` exposes either. `CONFIGURE_ARGS` reaches every extension
in an install, Ferro's and others', so the READMEs name `build.<gem>`
instead.

## Tests and CI build every offered option

`tasks/ferro_gems.rb` gives each gem's option sets, by name, as the
arguments that choose them (`FerroGem#option_sets`), which Cargo and
`extconf.rb` both take. `FERRO_OPTIONS=<gem>:<set>`, several separated
by commas, chooses a set for the repository's build; a gem or set that
does not exist stops rake before anything compiles.

- **The compile task** passes the chosen set to `extconf.rb` as
  rake-compiler's config options (rake-compiler 1.3.2
  `extensiontask.rb:100-107`), and configures in
  `tmp/options/<gem>/<set>`, so a later default build never reuses that
  set's Makefile. **The Rust tests** take the same arguments.
- **The gate** runs Clippy once more per option set (`cargo clippy
  --locked --all-targets` plus the set), on every platform, so code a
  feature gates still compiles warning-free. Linux needs each set's
  libraries for that, so ci.yml's "Install display servers" step lists
  them, and `bin/linux-env` brings them where they are missing.
- **CI** adds one job per option set, the `options` job's matrix, on one
  platform where the set's features change code, on the newest
  Ruby (rfd's `common-controls-v6`, on Windows, runs Ruby 4.0):
  `FERRO_OPTIONS` chooses the set, then the gem's tests run, the desktop
  tests included. Tests branch on `FEATURES`, so each build fails when
  its side of a gated behavior is wrong, and the default build fails
  when an option leaks into it. `test/tasks/test_option_sets.rb` fails
  when a set has no job.
- **The pre-push hook** runs the same tasks for each set of a gem the
  push changes, on each platform where the set's features change code
  (`FerroGem#option_platforms`), in a separate checkout for the set,
  beside the rest of the gate ([`gate.md`](gate.md), "Option sets beside the
  gate").
- **The package check's full mode** installs each set from the built
  `.gem` with `gem install --local <gem> -- <set>`, into a separate
  `GEM_HOME`, and runs the gem's smoke script with `FERRO_OPTIONS`
  naming the set, proving the arguments reach Cargo and `--locked` holds
  from packaged files alone.

A method only a build with a feature defines has a signature only that
build reads: RBS validation, Steep, and `rbs:parity` read one build's
signatures, and `rbs:parity` reports a signature the build lacks as
declared but not defined. `FerroGem#feature_sigs` lists, for an option
set, the signature files only a build with it has (`with`) and, where a
signature differs between the builds, such as the return type of
`SpecChoices#env`, the files only a build without it has (`without`),
since RBS cannot declare one method in two files. A build leaves out the
other side's files: RBS validation is given the files that remain, Steep
ignores the others (`ignore_signature`), and `rbs:parity` excludes them.
The code a left-out file describes, its counterpart under `lib/`, such
as `lib/ferro/usage_lib/docs.rb` beside `sig/ferro/usage_lib/docs.rbs`, is
never loaded in that build, so Steep leaves it unchecked and
`rbs:parity` does not load it (`FerroGem#absent_code`). The chosen set
decides its own files: a file its `without` side lists is left out even
where another set's `without` side lists it too, as usage-lib's two sets
that leave renderers out both list the Markdown renderer's.
The gate checks the default side, and the `options` job runs
`rbs:validate`, Steep, and `rbs:parity` under each set's
`FERRO_OPTIONS`, so each side is checked against the build it
describes. A feature that changes behavior without adding a method has
no signature file.

Cargo locks every declared feature, so the committed `Cargo.lock` holds
each option's crates, they pass the license review with the rest, and an
install builds any option offline.

## What the tools do with a build option

- **RubyGems** passes everything after `--` in `gem install ferro-x --
  ...` to `extconf.rb` as arguments (RubyGems 4.0.20,
  `rubygems/ext/ext_conf_builder.rb:24-27`), records them in
  `build_info/<gem>.info` (`rubygems/installer.rb:902-918`), and
  `gem pristine` reuses them
  (`rubygems/commands/pristine_command.rb:205`).
- **Bundler** reads `build.<gem>` from its settings, splits it like a
  shell, and passes it as those same arguments (Bundler 4.0.4,
  `installer/gem_installer.rb:44-60`). Inside an app, `bundle config
  set` writes the app's `.bundle/config` unless told `--global`
  (`cli/config.rb:178-191`, `settings.rb:130-134`), under the key
  `BUNDLE_BUILD__FERRO___RFD`, which the environment can also set
  (`settings.rb:522-530`). Gemfile options have no build key
  (`dsl.rb:19-20`), and `Gemfile.lock` records none.
- **mkmf** merges Ruby's `configure_args`, the `CONFIGURE_ARGS`
  environment variable, and `ARGV` into one table, `$configure_args`,
  folding `_` to `-` in each flag's name (Ruby 4.0.9 `mkmf.rb:110-127`).
  `arg_config`, `with_config`, and `enable_config` read that table
  (`:1741-1814`). A flag given with a space, `--features gtk3`, stores
  `true` and drops the next word (`:117-126`). A Ruby's table holds the
  flags of that Ruby's build, such as `--enable-yjit` and
  `--enable-load-relative`.
- **rb_sys** 0.9.130 builds `--features` from `r.features` only when the
  list is non-empty (`cargo_builder.rb:77`) and writes the list into the
  Makefile as `RB_SYS_CARGO_FEATURES ?= ...` (`mkmf.rb:73`, `:219`,
  `:336-344`), so an environment variable of that name replaces it, for
  every rb_sys gem in that install, and only when `extconf.rb` passed a
  feature. rb_sys forwards none of `extconf.rb`'s arguments to Cargo:
  its `ARGV` copy tests an empty array and never runs
  (`mkmf.rb:171-172`), and `Gem::Command.build_args`
  (`cargo_builder.rb:80`) is empty in `extconf.rb`'s process. Each gem's
  `extconf.rb` passes only `--locked`, and `--enable-test-hooks` where
  the gem has test hooks.
- **Cargo** resolves `Cargo.lock` over every feature a workspace
  declares, so declaring a forwarding feature adds its crates to the
  lockfile even while it is off. Asked for a feature the package lacks,
  Cargo stops with `the package 'ferro_time' does not contain this
  feature: nope`.
- **Precompiled gems** carry no `extconf.rb`, so RubyGems builds nothing
  and ignores build arguments without a word
  (`rubygems/ext/builder.rb:257-258`). Bundler can refuse a gem's
  platform build with `force_ruby_platform: true` in the Gemfile.
