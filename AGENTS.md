<!--
  SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
  SPDX-License-Identifier: CC-BY-SA-4.0
-->

# AGENTS.md

## Project

Ferro is a repository of Ruby gems (Ruby >= 4.0) that bind Rust crates one to one: `ferro-arboard` binds arboard, and more follow. Each gem lives in `gems/<name>/` with its own gemspec, Cargo workspace, tests, CHANGELOG, and version. A gem adds no Ruby-isms and no functionality its crate lacks. Rust (rb-sys + magnus) is a thin native layer; the public API is Ruby, with RDoc and RBS. Ferro spun out of Tokra, a Ruby port of Tauri whose plugins build on these gems. `doc/contributors/design/repository.md` records why the bindings live here, one gem per crate, and the rest of `doc/contributors/design/` how they are carried out.

Pre-1.0, zero external users. Prefer good design over backward compatibility; record every breaking change in the gem's CHANGELOG.

## Design precedence

1. **Crate fidelity.** Names, types, error variants and their `Display` text, platform gating, and behavior MUST match the crate's source at the bound version. Do not invent "more Ruby-like" APIs. For any difference, ask what a Ruby developer would see that a Rust developer using the crate would not.
2. **Ruby the language.** A gem differs from its crate only where Ruby cannot do what Rust does. Rust constructs with no Ruby meaning (lifetimes, moves, `Send` and `Sync` bounds, Cargo features) are translated, not ported, each as the translation table gives it. A Cargo feature is built in, dropped, or offered at install, as `doc/contributors/design/cargo-features.md` sorts it; an offered feature keeps the crate's default. A difference the table does not list is rare, comes after every other avenue has been tried, and is a recorded decision, never a preference.
3. **Ruby culture.** Idioms yield to 1 and 2.

The translation table in `doc/contributors/design/translation.md` is the rulebook: `Result` raises, each error variant is a class, `Option` is `nil`, bytes are binary Strings, public-field structs are `Data.define`, builders hold their receiver, platform items exist only on their platform. A case the table does not cover is a design decision: write it in the plan and in the RDoc a user reads.

The authority is the crate's source at the version the gem's `Cargo.lock` pins. Run `cargo metadata --format-version 1` in `gems/<name>` and read the directory of the crate's `manifest_path`; the same goes for magnus, rb-sys, and any dependency whose behavior matters. Every gem binds its crate's latest release and moves with each new one; no project that uses a gem changes that. A gem's version follows SemVer for its Ruby API alone, without regard to the crate's version number, and the gem becomes 1.0.0 once it passes the test in `CONTRIBUTING.md` ("What the project is"): complete for the crate's latest release, with a deferral allowed only for an item impossible to bind in Ruby, and approved by the maintainer (`doc/contributors/design/repository.md`, "Versions and releases"). Never guess at a source's contents. Cite the file and lines you bind, and add an SPDX snippet with the crate's license and copyright line around any code or prose derived from it.

## How to work

- Research before designing: read the crate at its exact version and `doc/contributors/design/translation.md` first. Enumerate the crate's whole public API into the plan, each item bound, translated, or, only if it is impossible to bind in Ruby, deferred and documented as impossible (`CONTRIBUTING.md`, "What the project is"). A deferral for any other reason is unfinished work.
- Root-cause every fix. If you cannot explain why a change fixed the symptom, it is not a fix.
- Write tests first, against the real crate and the real system resource, never a stub. A test must fail if the code it covers is deleted or mutated. Port the crate's own tests and examples. Save and restore user state (the clipboard's text) around a suite that changes it.
- No input reachable from Ruby may panic the crate: magnus turns a panic into Ruby's uncatchable `fatal`. Run every crate call under `catch_unwind`, and refuse known panicking inputs with the crate's own error.
- Each `unsafe` block beyond what magnus wrapping generates (such as `rb_ext_ractor_safe` or releasing the GVL) carries a `// SAFETY:` comment citing the Ruby, rb-sys, or crate source that justifies it, an `#[allow(unsafe_code)]` scoped to that block, and a test that fails if the block is removed. A new dependency needs a stated reason in the plan.
- Design in the spirit of Kent Beck (small steps, Implementation Patterns), Freeman & Pryce (tests drive interfaces), Sandi Metz (duplication over the wrong abstraction), Rebecca Wirfs-Brock (responsibility-driven roles), Martin Fowler (refactor in behavior-preserving steps), and Matz (programmer happiness). Write prose in the style of `doc/contributors/documentation_style.md`.
- Skills in `.agents/skills/` hold the detailed workflows: `bind-crate` before binding or changing a gem, `audit-parity` before approving a diff, `commit-session` to commit and push a finished step. Mutation testing is not automated yet, so reviewers check by hand that each changed behavior has a test that fails when its code is reverted.

## Ruby, RBS, and docs

- `Data.define` for value objects (`class Foo < Data.define(...)`), `class` for entities.
- Every Ruby method has an RBS signature in the gem's `sig/`, mirroring `lib/`. No `untyped`, and no comments in `.rbs` beyond the SPDX header. For `Data.define` classes, declare `self.new` instead of `initialize`; plain classes declare `initialize` as usual. Signatures for one platform's API go in their own file, listed in the gem's `platform_sigs` in `tasks/ferro_gems.rb`.
- RDoc (never YARD) in `.rb` files only, complete for every public class, module, method, attribute, and constant. Wrap SPDX headers in `#--` / `#++`. No endless methods in `lib/`.
- Plans live in `doc/contributors/plan/`, written before the code. A decision is recorded where its subject is documented, such as `doc/contributors/design/`; it gets an ADR in `doc/contributors/adr/` only when it passes the adr skill's test: it resolves an architecturally significant requirement, and would be costly to undo.

## Commands

- Run Ruby with `bundle exec ruby`. Run tests with `bundle exec rake test`, or one gem's with `bundle exec rake test:<name>`. Never `ruby -Ilib:test`.
- Tests that use the session's desktop (they write the clipboard, show notifications and dialogs, register hotkeys, or press keys) live in each gem's `test/desktop/`, and run only with `FERRO_DESKTOP=1`, which the gate (`bundle exec rake` and `rake gate:<name>`) sets, so the gate uses the desktop of whoever runs it. Without it the test tasks open nothing: `rake test`, `test:<name>`, `test:core`, and `test:core:<name>` skip the desktop tests unless you set `FERRO_DESKTOP=1` yourself (`test:desktop:<name>` runs only those), so run them at your desk and the gate elsewhere. A desktop test skips, naming the reason, on a Mac with no GUI session. Plan 014 has the details.
- `bundle exec rake` is the gate, across every gem: tests (tooling, Rust, Ruby), RuboCop, Steep, RBS validation and parity, RDoc coverage, REUSE, Clippy, rustfmt, the magnus and rb-sys pin check, and a packaging check that loads each built gem outside the repository. It must pass with zero errors and zero warnings; every cargo step, the extension compile included, fails on any rustc, Clippy, or Cargo warning. `bundle exec rake gate:<name>` runs one gem's checks while you work. Run `bundle exec rake rubocop:autocorrect` first to save time.
- Setup is two lines in any shell, `mise trust -q mise.toml` then `mise x -- ruby tasks/setup.rb`, which `bin/setup` (and `bin\setup.cmd` for cmd.exe and PowerShell) runs; only git and mise are installed by hand (plan 017). It installs the tools `mise.toml` pins, the bundle, and a pre-push hook, `.githooks/pre-push`, which sets the checkout up and runs the gate on the commit you push, on Windows through `bin/windows-env`, and at the same time `rake test` on Ruby 4.0.9 in a checkout of its own, `tmp/ruby-4.0` (`mise.ruby40.toml`, laid over `mise.toml` by `MISE_ENV=ruby40`; the desktop tests stay the gate's, since two runs would race for one clipboard); run it again whenever you like. `tasks/setup.rb` runs every command from an argument list and no shell script, so its tests run on every system. The hook refuses a push unless the commit checked out is the one pushed, with nothing uncommitted and nothing untracked, since the gate tests the working tree. Never bypass it (`--no-verify`). The clone's stub runs the hook from the checkout, and exits 0 when `.githooks/pre-push` is absent or not executable there, as in a checkout of a commit that predates the hook, so a push from one is not checked (`tasks/setup.rb`, `Setup::STUB`). A commit runs only `bundle check` (plan 012).
- `mise.toml` pins the Ruby Fledge builds with (4.1.0-preview1 on Linux and macOS, RubyInstaller's build of Ruby's master on Windows), so the gate and the hook run on it (plan 017); the hook runs Ruby 4.0 too, and `mise.ruby40.toml` names its last patch, which you change when 4.0 has a newer one. CI (`.github/workflows/ci.yml`) runs the same gate on Linux, macOS, and Windows for every supported Ruby and for that one, and on Linux runs each gem's Ruby tests under both X11 and Wayland. When a Ruby release ships, add it to the matrix; remove one only at its end of life (`doc/contributors/design/repository.md`).
- Approved exceptions live in `rbs_exceptions.rb` and `clippy_exceptions.rb`; adding one needs a justification that it is impossible otherwise.
- Each gem is its own Cargo workspace with a committed `Cargo.lock`, built with `--locked`. During development every gem compiles into the shared `target/` directory. After changing a gemspec, `Cargo.toml`, or `extconf.rb`, and before any release, also run `bundle exec rake package:install`, which compiles every gem from its packaged sources.
- Rake tasks and gemspecs use `git ls-files`: new or deleted files must be staged (`git add -N` will do) before they count.
- Always `PAGER=cat` for git.

## Committing

- Work on `trunk`, never on a branch, in small steps: sync with `origin/trunk`, make one complete change that keeps the gate green, and commit it with any plan or document it produced. Your unpushed commits are your branch, and it lives for minutes, not days. A worktree's branch is only a name for its unpushed commits: push the commit by its full 40-hex ID, `git push origin <sha>:trunk` (`git rev-parse HEAD` prints it), never as `HEAD:trunk`, because over https git resolves `HEAD` again after the hook passes and would push a commit made while the gate ran, unchecked. Make no commit in a worktree while its push runs.
- The gate runs before a push, on exactly the commit you push. Push `trunk` once it passes, and never to find out whether CI will: CI is for the systems your machine is not. A red `trunk` comes before any other work: fix it or revert the commit at once. Never force-push, never push a branch, and never push or tag in any other repository.
- Releases are scripted rake tasks, never hand-run git. `rake bump:<name>:patch` (or `:minor`, `:major`, `:exact[0.2.0]`; a label such as `minor[beta]` makes an opt-in prerelease) sets the gem's version everywhere, releases its CHANGELOG's Unreleased entries, runs the gate, and commits `chore(<name>): release X.Y.Z`. A SemVer prerelease (a hyphen, `1.6.0-beta.1`) is an opt-in preview of a coming release, not a step between release lines: Bundler offers one only to a user whose Gemfile or lockfile names a prerelease, so users on stable 1.5.2 never get it, and users on the beta move to 1.6.0 when it ships. The first public versions are therefore plain 0.x releases (`0.1.0`), with no label. Versions are written as SemVer (`1.0.0-beta.1`) in `version.rb`, in tags, and in CHANGELOG headings; RubyGems stores that as `1.0.0.pre.beta.1`, which is how `Gemfile.lock` and the built gem's file name spell it. Versions released before this rule (`0.1.0.pre.4`) keep their dotted tags and headings, and the tasks read both forms. A gem already on dotted `0.1.0.pre.N` releases as plain `0.1.0` with `rake bump:<name>:patch`, which sorts above every dotted `0.1.0.pre.N`, so no old tag is deleted; no hyphenated `0.1.0` prerelease sorts after a dotted one, so a label cannot follow it. A new gem's first release is `rake bump:<name>:current`, which releases the version the gem already has (a new gem starts at `0.1.0`) the same way, refusing once a tag here or on origin, or a CHANGELOG section, has that version or a later one. `rake release:<name>:tag` tags that commit `ferro-<name>/vX.Y.Z` and pushes only the tag; it refuses unless trunk is clean and matches origin's, the tag is absent, and the CHANGELOG has the version's section. In Ferro, agents may run the tag task without asking once the gate and CI pass for that commit. `rake release:<name>` also tags and pushes the gem to RubyGems.org, and `rake release:<name>:push[X.Y.Z]` pushes a version that is already tagged, built from a clean checkout of origin's tag and refused if RubyGems.org already has it: only the maintainer runs either, and Ferro publishes nothing there yet; Tokra takes Ferro gems from their tags as git sources.
- Never commit session transcripts.
- Scoped Conventional Commits, plain text, wrapped at 72: `feat(arboard): ...` for one gem, no scope for repository-wide work, so `git log -- gems/<name>` reads as that gem's history. The body explains why this approach over alternatives, in prose (no lists, no markdown, no file inventories). Types: gem code feat/fix/refactor/perf; `tasks/`, the Rakefile, and CI chore; `doc/` and READMEs docs; tests test. End with the AI footer, after a blank line:

  ```
  Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
  ```

  (or the agent and model that did the work).

## Changelog

Each gem keeps its own `CHANGELOG.md`: Keep a Changelog + SemVer, versioned by the gem's own API, not the crate's. Only changes users of that gem can observe: public APIs, behavior, breaking changes, deprecations, dependency changes (including the bound crate version). Not tests, docs, internal refactors, or tooling. Terse one-line entries under `## [Unreleased]`, which means "since the gem's last tag": a change undone before the next tag removes its entry instead of adding a "Fixed" line. Never edit released sections.

## Definition of done

1. Every item in the plan is done, or deferred because it is impossible to bind in Ruby, with that said in the plan and the RDoc. A deferral for any other reason (cost, a missing test resource, an unsettled upstream API, no user needing it yet) is unfinished work: it may stand in a 0.x release, but the gem does not pass the 1.0.0 test (`CONTRIBUTING.md`) while it stands.
2. The binding matches the cited crate source; deviations are justified by the precedence above and documented.
3. `bundle exec rake` passes from a clean build (`rm -rf tmp target`), zero errors, zero warnings.
4. RDoc, RBS, `doc/`, the gem's README, and its CHANGELOG are updated where behavior changed. The README and gemspec metadata name the bound crate version.
5. The work is committed and pushed, per Committing.
