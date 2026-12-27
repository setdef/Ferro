<!-- ONLY HUMANS MAY EDIT THIS FILE! -->

# Working on Ferro

These are the working rules for everyone who changes this repository: people, and the AI agents they run. They are the project's shared rules, so they apply to every contributor, humans and AI agents alike.

## The Tao of Ferro

Rust's crates can do things Ruby has nothing to match, and a Rubyist who wants one has to bind it themselves. Project-specific bindings get written for one project's needs: methods renamed to their preferences, APIs trimmed to what that project needs, and left behind when the crate moves on. So nobody can trust a binding to behave like its crate, and the next project writes another.

Ferro binds each crate once, faithfully and reusably. Its names, errors, and behavior are the crate's, at its latest release, and every difference Ruby forces is documented. A Rubyist who reads the crate's documentation knows what the gem does. A gem adds nothing the crate lacks: what a project needs beyond a crate is that project's Ruby, on top. A gem is finished when the whole crate is bound.

- The crate is the only answer key. No project that uses a gem decides what the gem binds, which version, or when it is done.
- Every crate has a gem of its own, semantically versioned by that gem's Ruby API and behavior alone.
- Differ from the crate only where Ruby cannot do what Rust does, and say so where the reader will look.

## What the project is

Ferro is a repository of Ruby gems, each binding one Rust crate one-to-one. For example, `ferro-arboard` binds arboard, and `ferro-url` binds url. Each gem lives in `gems/<name>/` with a gemspec, Cargo workspace, tests, changelog, and version of its own. The Rust in each gem, built on rb-sys and magnus, is a thin native layer; the public API is Ruby, documented with RDoc and typed with RBS.

Cutter publishes every release of a gem, before 1.0.0 too, to RubyGems.org, precompiled gems included. It makes the release when a `trunk` run passes, and then pushes the release's gem files, for each gem that the maintainer has set up with `cutter connect rubygems` after its first release. From RubyGems.org, `gem install ferro-<crate_name>`, or `gem "ferro-<crate_name>"` in a Gemfile, installs the gem and each gem it requires, precompiled where there is one for your system.

A gem reaches 1.0.0, which the maintainer releases, when:
- Every public item of its crate's latest release is bound, translated, or deferred & documented for being impossible
- An audit against the crate's source finds nothing left that Ruby could match
- The maintainer approves.

Write the project's name as `Ferro`, capitalized, and each gem's name as `ferro-<crate_name>`, in lowercase.

## Committing to the trunk

The project practices trunk-based development.

- **Run the tests** with `bundle exec rake test`, or one gem's with `bundle exec rake test:<name>`; neither opens anything on your desktop. The pre-push hook that `bin/setup` installs runs the gate, `rake gate:affected[BASE]`, on the Ruby `mise.toml` pins, and the tests on Ruby 4.0 beside it, on exactly the commit you push. The gate also runs each gem's affected desktop tests, which write the clipboard, show notifications and dialogs, and register hotkeys on the desktop of whoever runs it.
- **Check code or tests that behave differently on Windows, on Windows.** This covers anything that reads `File::ALT_SEPARATOR` or `Gem.win_platform?`, and anything that depends on paths, line endings, `fork`, or signals.
- **Check a change to `.github/workflows/*.yml`** by loading the file with `YAML.safe_load_file` and running each changed `run:` string exactly as YAML parsed it.
- **When the push is refused because `trunk` moved,** read the diff, rebase, run the gate again if risky, and push again. Read the diff every time, even when the incoming commit messages look unrelated: two changes can rebase cleanly and still break each other.
- **After you push, wait for nothing.** Don't watch a CI/Proof run or poll for its result. Check work before the push, not after it.
- **Keep every push releasable.** When a goal takes several commits, hide the unfinished code behind a feature flag or build it by branch by abstraction, and land it in slices.
- **Every agent pushes the commits it wrote immediately.** Nobody collects other agents' commits to land them, nobody sets a landing order or asks others to stop pushing, and nobody keeps working with gate-passing unpushed commits.
- **Fix or quarantine a flaky test right away,** recording the reason, instead of rerunning it until it passes. Never delete or disable a test to make the build faster.
- **Review on origin.** Review never blocks a push that passes the gate, because follow-up commits and reverts handle feedback.

## Spikes

A spike, prototype, or probe is throwaway code. It never reaches `trunk`, and nobody pushes it anywhere else either, except a probe that needs CI's runners, which may go on a throwaway branch if needed. When it's done and you've [written things down](#writing-things-down) delete the spike. Write production code afresh after the decision, and never grow it from a spike.

## Commit messages

Write every commit message in the [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) format: `<type>(<scope>): <description>`, or `<type>: <description>` with no scope.

- The type is one of `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci`, `chore`, or `revert`, in lowercase.
- The scope is optional. It is the part of the code the change affects, in lowercase.
- The description is a short summary in the imperative mood ("add", not "added" or "adds"), with no period at the end.
- A body, after a blank line, explains why this implementation was chosen over others. It never restates the diff or explains anything obvious from reading the patch.
- A breaking change has a `BREAKING CHANGE: <description>` footer.
- An agent commit has a `Co-authored-by: <model-and-version>` footer.

For example: `fix(url): pass Ruby 4.1's 64-bit lengths on Windows`, or `docs: describe how a precompiled gem carries its dependencies' licenses`. The scope is the gem's folder name under `gems/`, so `git log -- gems/<name>` reads as that gem's history; a change to the whole repository has no scope.

## Writing code

- **Get each fact from its source.** Run the tool, read the current documentation or source, or read a run's result. This matters most for facts that depend on a version, such as a gem's API or how Ruby behaves in a given version, because memory about a dependency goes stale, especially for projects that change often. Never pass on an AI agent's or a tool's claim as fact without checking it, and say which facts you checked and which you didn't.
- **Reuse before you build.** The project carries as little code as it can. Before you write a parser, protocol, server, format reader, cryptographic primitive, or anything else of that kind, look for reliable code that already exists: the Ruby standard library first, then gems that are maintained, documented, and tested. Code written for this repository in place of a library needs the same written reason that a new dependency does.
- **Code is a liability.** The more code the project carries, the more can go wrong and the harder it is to maintain.
- **Improve code design** according to the Boy Scout Rule, with refactorings in separate commits before implementation. Make the change easy (warning: this may be hard), then make the easy change.
- **TDD tests every change in behavior.** Confirm that each new test fails without the change: a test that passes either way proves nothing.
- **Update the user documentation** in the same commit as a change to anything users see. Watch your prose style, and use best practices for developer docs.
- **Write the RDoc comment** for every public class, module, constant, and method in the matching `.rbs` declaration in `sig/`. A comment directly above a `def`, `class`, or `module` in `lib/` would be RDoc documentation, which doesn't go in `.rb` files. Don't leave commented-out code, history notes, or decorative divider comments in the source.
- **Comment why, not what.** Rename a variable or extract a method instead of explaining unclear code. Write a comment for a reason the code can't show, such as a constraint from outside the project or the choice of an algorithm.

## Writing things down

This is an exclusive list of places where project information may live, even temporarily.

| Axis | As it was | As it is | As it will be |
| - | - | - | - |
| Requirements: what the software does for its stakeholders, externally observable behavior | Git history; `CHANGELOG.md`, for changes over time; closed issues | Tests; user documentation† | Open issues |
| API contract: what a caller can rely on | Git history; `CHANGELOG.md`, for changes over time | Standardized API contract documentation | Open issues |
| Architecture: the few decisions the structure rests on | Superseded ADRs, only in git history | Accepted ADRs | Proposed ADRs |
| Code design: the externally unobservable mechanisms of how parts work and interact, and why | Git history | Design documents | Nowhere |
| Constraining facts: facts that constrain requirements or code design | Git history; closed issues | Code comments; contributor docs (e.g. ADRs, design documents), subject to the bullets below | The open issue whose work they constrain |
| Defects: an imperfection in the code where it doesn't meet its requirements | Passing tests | Skipped failing tests on trunk or in a `patch` block in an issue | Nowhere |

- Decide a code design at the last responsible moment with the facts in hand while building it, then record it as it is. Never write a code design ahead of the code, in an issue or anywhere else. (Don't let this stop you from writing detailed requirements as soon as you know them.)
- Change a design document when a code design decision changes, never because behavior did. The two vary independently.
- A design document explains a part to the people who change it: its concepts, how its pieces fit, why it is shaped this way, its traps, and what it deliberately doesn't do.
- Contributor docs must not restate the code, tests, API contract documentation, or code comments. If anybody who knows the language, libraries, and framework who reads the code, tests, and comments is confused or is curious (without the ability to answer their curiosity) or thinks another alternative is better (even when the maintainer knows it's worse), the contributor docs should assuage them. If they are instead bored because they've seen it before, the contributor docs should not include that information. This includes but is not limited to design documents.
- Contributor docs other than ADRs must only hold information that can't live in a single place nearer the code, such as a code comment. Non-exhaustive examples include cross-cutting code design; architecture too small for an ADR; operational workflows; or information about the community.
- Standardized API contract documentation describes the API contract from the caller's side, never how the code does the work inside. RDoc is the standard for public Ruby, a jdx/Usage spec is the standard for a CLI, and so on.
- Check a fact at its source before anything rests on it, on the platform it's about. A decision that rests on an unchecked fact waits, which may be a blocker.
- A recorded fact is not a decision, and must not imply one. Include details like what was spiked or checked, how, on which platform and version, and the result. When implementing the work, put durable facts where they belong.
- Issues may contain proposed or approved requirements or API contracts, and an issue that doesn't specify which can't be assumed to have already been approved or rejected. Formal templates, like those found in Cockburn's _Writing Effective Use Cases_ or Wiegers' _Software Requirements, Third Edition_, are worth considering.
- Issues may never represent suspected defects from reading the code. All issues must be proven by a test on trunk seen to fail and then skipped, or by a `patch` block with such a failing test included in the issue that reports them.
- `CHANGELOG.md` follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/). It lists only what changes for the people who use the project: new commands, flags, and public APIs; behavior they can observe; deprecations; removals; and breaking changes. Write each entry for them, never as a restatement of a diff or a commit message. Tests, documentation, refactorings, examples, tooling, CI, and style changes stay out. New entries go under Unreleased, which covers the time since the last tag, so a commit that undoes an earlier unreleased change removes its entry. Unreleased must be considered as a whole, not an append-only log. Once a release's section is dated, never edit its contents.

† **In a project being built under README-Driven Development,** the user documentation is written ahead of the code, as its requirements. Everywhere else, it describes only what the software does today.

## Security

Every Ferro gem runs native code inside someone else's Ruby process, on input from their Ruby. A panic in a crate becomes Ruby's uncatchable `fatal`, and an unsound `unsafe` block corrupts memory the whole process shares. Treat every value that reaches the native layer from Ruby as untrusted input.

- Start a subprocess with an array of arguments, never a single string a shell would parse.
- Build file paths from parts with `File.join` or `Pathname`, and check that a path built from outside input stays inside the directory you meant it for.
- Never hardcode a secret, such as an API key. Take a secret from a file or standard input, never from a flag or an environment variable: the system shows every process's arguments to other users in its process listing, and every child process inherits the environment. Never print a secret.
- Before every network request, have the program say on standard error what it is about to do, and give the request a time limit, so that no command waits on the network in silence or forever.
- Run every call into a crate under `catch_unwind`, and refuse an input the crate is known to panic on with the crate's error, never one the gem invents. Give each `unsafe` block beyond what magnus generates a `// SAFETY:` comment that cites the Ruby, rb-sys, or crate source justifying it, an `#[allow(unsafe_code)]` scoped to that block, and a test that fails if the block is removed.
- Never call `Marshal.load` or `YAML.unsafe_load` on data from outside the process.
- Commits, issues, comments, docs, and code contain only what anyone could find in public sources. Never put in them your machine's names, paths, or hardware, or anything said in a private conversation, and never quote a person from one. An ADR lists its deciders by role, with links to the public issues.

## Quality gates

`bundle exec rake` runs the quality gates across every gem: the tooling's tests and each gem's Rust and Ruby tests, RuboCop, Steep, RBS validation and parity, RDoc coverage, `reuse lint`, Clippy, rustfmt, a check that every gem locks the same magnus and rb-sys, and a packaging check that builds each gem and loads it outside the repository. Every cargo step, the extension compile included, fails on any rustc, Clippy, or Cargo warning. `bundle exec rake gate:<name>` runs one gem's checks while you work. Approved exceptions live in `rbs_exceptions.rb` and `clippy_exceptions.rb`, each with the reason it is impossible otherwise. Every change has to pass all of them, with zero errors and zero warnings. Their thresholds only ever go up. When a change fails a gate, fix the change; never lower a threshold, turn off a check, or exclude code to get it through.

Coverage is 100% for each file, on every system CI tests. A test skipped on one system can drop that system's branch coverage below 100% and turn its job red, even though every test passes. Never skip a test on one system to make it pass. Pass the system-dependent value in, such as a path separator or a platform flag, so the test runs everywhere.

When a gate (a RubyCritic score, a Reek smell, a RuboCop length limit) pushes the code design, it's actually pushing you to remember OOA&D & OOP best practices. They properly flag bad code, but their suggestions are naive. Don't game them or comply naively; take responsibility for the code design improving over time.

### What the maintainer decides

Ask the maintainer before you change any of these:

- product scope
- licensing
- significant changes to UX/DX.

## Copyright and licenses

The project follows the [REUSE Specification](https://reuse.software/spec-3.3/), with each file's license in an SPDX header, a `.license` file, or `REUSE.toml`. A gem's Ruby and Rust code takes the license of the crate it binds (`ferro-arboard` is `MIT OR Apache-2.0` because arboard is), so a binding is as reusable as the code it binds. Tooling no app links, such as the Rakefile and `tasks/`, is `MIT`; documentation is `CC-BY-4.0`; code snippets in documentation are `MIT-0`; lockfiles are `CC0-1.0`. Each license's text is in `LICENSES/`.

Code or prose derived from a crate goes between SPDX snippet comments that give the crate's license and copyright line. A precompiled gem carries `LICENSE-DEPENDENCIES.md`, which lists every crate its extension links with that crate's license, copyright notices, NOTICE files, and the license files it holds. A file under a copyleft or share-alike license must not be copied from elsewhere without the maintainer's permission. Run `reuse lint` before you push when you copy or port anything.
