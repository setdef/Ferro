# Cargo Features

A Rust crate's Cargo features are optional parts chosen at compile time,
by the app developer in their `Cargo.toml`. A Ferro source gem
compiles on the app developer's machine at install, so the same choice
can be theirs. This document explains how a gem sorts its crate's
features and why an app developer chooses one with Cargo's flags. Each
gem's design document records how it sorts its crate's features, and
its README gives the options it offers.

## Built in, dropped, or offered

Every feature is one of three kinds.

| Kind | Rule | For example |
|---|---|---|
| **built in** | adds something Ruby code reaches, or the gem's native layer uses, and excludes nothing | most features |
| **dropped** | reaches only Rust: another crate's traits, a Rust runtime or logger, a target Ruby lacks, the crate's test harness, or the feature Cargo makes for an optional dependency that only another feature turns on | time's `serde` and `quickcheck`, notify-rust's `tokio` |
| **offered** | changes or replaces behavior a Ruby caller can observe, excludes another feature, or needs a library or environment not every machine has | rfd's `gtk3`, time's `large-dates` |

A dropped feature is translated away, like a lifetime: no flag reaches
it. An offered feature keeps the crate's default, so the gem's default
build is the crate's default features plus every built-in one, and
`gem install` gives what a Rust program depending on the crate gets.

A feature is offered unless offering it is impossible. The crate is the
only answer key ([CONTRIBUTING.md](../../../CONTRIBUTING.md), "The Tao
of Ferro"), so a feature that changes what a Ruby caller sees is part of
what the crate offers, and leaving it out until a project asks would
leave the crate's behavior unbound. A reason to drop a feature or to
leave it unoffered is one of these only:

- It reaches only Rust, as the dropped kind says.
- Building it is impossible, as url's `debugger_visualizer` is from the
  published crate.
- It has no meaning outside what the crate's test harness does.
- The gem holds the crate as a shared library for other gems' extensions
  to use ([repository.md](repository.md), "Which crates, in which gem"),
  and Cargo hashes the crate's features into the names of the symbols
  they import from it, so a choice at one gem's install would change the
  names every other gem's extension imports. So no feature of rb-sys,
  bytes, magnus, percent-encoding, form_urlencoded, writeable, yoke,
  zerovec, zerotrie, tinystr, or potential_utf is offered
  ([`gems/rb_sys/docs/contributors/design.md`](../../../gems/rb_sys/docs/contributors/design.md),
  "rb-sys's features";
  [`gems/bytes/docs/contributors/design.md`](../../../gems/bytes/docs/contributors/design.md),
  "bytes's features";
  [`gems/magnus/docs/contributors/design.md`](../../../gems/magnus/docs/contributors/design.md),
  "magnus's features";
  [`gems/percent_encoding/docs/contributors/design.md`](../../../gems/percent_encoding/docs/contributors/design.md),
  "percent-encoding's features";
  [`gems/form_urlencoded/docs/contributors/design.md`](../../../gems/form_urlencoded/docs/contributors/design.md),
  "form_urlencoded's features";
  [`gems/writeable/docs/contributors/design.md`](../../../gems/writeable/docs/contributors/design.md),
  "writeable's features";
  [`gems/yoke/docs/contributors/design.md`](../../../gems/yoke/docs/contributors/design.md),
  "yoke's features";
  [`gems/zerovec/docs/contributors/design.md`](../../../gems/zerovec/docs/contributors/design.md),
  "zerovec's features";
  [`gems/zerotrie/docs/contributors/design.md`](../../../gems/zerotrie/docs/contributors/design.md),
  "zerotrie's features";
  [`gems/tinystr/docs/contributors/design.md`](../../../gems/tinystr/docs/contributors/design.md),
  "tinystr's features";
  [`gems/potential_utf/docs/contributors/design.md`](../../../gems/potential_utf/docs/contributors/design.md),
  "potential_utf's features").
- The gem holds a crate that compiles to no code, such as
  stable_deref_trait, zerofrom, or litemap, as such a library. A gem that
  uses the library compiles the crate from a copy of the library crate,
  with the owning gem's features, which a choice at the owning gem's
  install doesn't reach. Nor can it put a build of its own in a second
  shared library: Rust refuses to build a crate that uses two shared
  libraries which both contain a third (#470, "Facts"). So no feature of
  the three is offered
  ([`gems/stable_deref_trait/docs/contributors/design.md`](../../../gems/stable_deref_trait/docs/contributors/design.md),
  "stable_deref_trait's features";
  [`gems/zerofrom/docs/contributors/design.md`](../../../gems/zerofrom/docs/contributors/design.md),
  "zerofrom's features";
  [`gems/litemap/docs/contributors/design.md`](../../../gems/litemap/docs/contributors/design.md),
  "litemap's features").

These are not reasons:

- No spec or project uses the feature.
- The feature needs something a Rust application supplies and Ruby's
  executable cannot, where the gem can supply the equivalent
  ([translation.md](translation.md), the host-application row).
- The feature's tests need a resource a test cannot yet launch, such as
  a signed application bundle.
- The crate calls the feature unsettled or unstable, since the gem binds
  what the crate's latest release offers.
- An offered set costs CI time.

A feature not yet offered is unfinished work, with an issue for it.
A feature that only exposes or changes `#[doc(hidden)]` items, such as
url's `expose_internals`, is not offered, because those items are
outside the crate's public API ([translation.md](translation.md), the
hidden-item row).

## Choosing at install

Options are Cargo's `--features` and `--no-default-features`, with the
crate's feature names verbatim:

<!-- SPDX-SnippetBegin -->
<!--
  SPDX-SnippetCopyrightText: 2026 setdef <kerrick@setdef.com>
  SPDX-License-Identifier: MIT-0
-->
```sh
gem install ferro-time -- --features=large-dates
bundle config set --local build.ferro-rfd "--no-default-features --features=gtk3"
```
<!-- SPDX-SnippetEnd -->

Cargo's flags keep the crate's vocabulary, so the crate's documentation
of a feature reads the same for the gem. The alternatives each lose
something:

- Ruby's idiom, `--enable-gtk3` through `enable_config`, would be a
  second vocabulary for Cargo's, with no way to say "without the
  defaults", and mkmf keeps it in one table with the flags the Ruby was
  configured with, such as `--enable-yjit`.
- A gem per combination, such as `ferro-rfd-gtk3`, multiplies releases,
  and an app with two of them loads two copies of a crate, which
  notify-rust must not have ([repository.md](repository.md), "Which
  crates, in which gem").
- An environment variable, Ferro's or rb_sys's `RB_SYS_CARGO_FEATURES`,
  is not stored per app by Bundler, is forgotten by `gem pristine`, and,
  for rb_sys's, applies to every rb_sys gem in the install.

RubyGems hands everything after `--` to `extconf.rb` and records it for
`gem pristine`, and Bundler hands its `build.<gem>` setting over the
same way. rb_sys forwards none of `extconf.rb`'s arguments to Cargo, so
each offering gem's `extconf.rb` reads the two flags and hands them to
rb_sys itself, each from a copy of the same code
([`repository.md`](repository.md), "Builds").

In a gem's `Cargo.toml`, built-in features stay on the dependency line
and the offered ones forward from the gem's `[features]` table, so
`--no-default-features` can remove only what the crate's default would.
Cargo locks every declared feature, so the committed `Cargo.lock` holds
each option's crates, they pass the license review with the rest, and an
install builds any option offline.

A bad choice fails at install, before the gem loads, in the words of
whoever owns the rule: Cargo's, the crate's build script's, or, for a
`--features` with no list, which mkmf would read as `true`,
`extconf.rb`'s.

The `test-hooks` feature some gems declare is not an option an app
chooses: only the repository's build turns it on.

### What the design accepts

Cargo features exist only at compile time, so there is no choice at run
time. A precompiled gem runs no `extconf.rb`, so it carries the default
build and ignores build options without a word, and Ferro ships no
precompiled gem per option set: an app that needs an option asks for the
source gem with `force_ruby_platform: true`. Bundler treats an installed
gem as done, so a changed `build.<gem>` rebuilds nothing until `bundle
pristine`, and its global gem cache keys built extensions without their
build options, so one app can receive another's build. Each offering
gem's README says what to do about each, and its `FEATURES` constant
shows which build loaded. A library that needs a feature checks
`FEATURES` when it is required, since the process holds one copy of
each gem and the choice is the app's.
