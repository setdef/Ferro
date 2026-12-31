---
name: audit-parity
description: Audits a Ferro commit, branch, or diff against the Rust crate it binds, checking API completeness, fidelity, failure paths (panics above all), tests, packaging, and docs, and reports a verdict with a findings table (BUG, PARITY, TEST-GAP, DOC, NIT) citing file:line in the change and in the crate. Use when asked to review, audit, or verify a change to a Ferro gem, or before approving a binding.
---

# Audit a binding for crate parity

You are a reviewer, not the author. Read the change, then the crate it
binds, and report what is wrong. Do not fix anything unless asked.
ADR 006 (`docs/contributors/adr/006.md`) records the order a gem follows:
the crate, then Ruby the language, then Ruby's idioms.
`docs/contributors/design/translation.md` holds the translation table you
audit against.

## 1. Scope the change

```sh
PAGER=cat git log --oneline <base>..<head>
PAGER=cat git diff --stat <base>..<head>
PAGER=cat git diff <base>..<head> -- gems
```

Read the brief you were given, the commit messages and issues the change
cites, the gem's design document (`gems/<name>/docs/contributors/design.md`,
where it exists), and the ADRs it cites. List every behavior the change adds or alters; each one gets checked.

## 2. Verify against the crate

Open the crate at the version the gem locks (`cargo metadata
--format-version 1` in the gem's directory gives its `manifest_path`), and
compare. Walk the crate's public API yourself, from the crate's source, and
compare the gem with it: a public item the gem neither binds, translates,
nor documents as impossible to bind is a finding. Use
[references/parity-checklist.md](references/parity-checklist.md) for names,
messages, encodings, failure paths, concurrency, and docs. A citation that
does not say what the change claims is itself a finding.

Check the failure modes bindings have hit before:

- An input reachable from Ruby that panics the crate, or a call into the
  crate outside `catch_unwind`.
- An error variant without its own class, or a message not copied verbatim.
- A platform item defined everywhere, or a setting the native layer
  silently ignores on a platform that lacks it.
- A method declared in `sig/` that only an ancestor provides, or a test
  double standing in for the crate.
- A file the gem loads that `spec.files` misses, or a crate that only
  builds inside the repository.
- Crate-derived code or prose without an SPDX snippet and citation.
- A deviation not recorded in the RDoc or README a user reads and in the
  gem's design document.
- A doc comment above a definition in `lib/`, RDoc markup in a `sig/`
  comment, or a `private` line in `sig/`, which RDoc 8.1 ignores and so
  publishes the members after it as public.
- `unsafe` without a `SAFETY` comment citing its source, or without a test
  that fails when it is removed.
- Ruby API touched while the GVL is released, or a blocking call that holds
  it.
- Items of the brief silently skipped, or "done" while a gate fails
  (step 4).
- A deferral whose reason is not that the item is impossible to bind in Ruby
  (cost, a missing test resource, an unsettled upstream API, no user needing
  it yet): unfinished work, a PARITY finding for any gem claiming 1.0.0
  (CONTRIBUTING.md, "What the project is").

## 3. Run the manual mutation check

Automated mutation testing does not exist yet. Do it by hand:

1. For each new or changed behavior, name the test that fails if the line is
   deleted or a key constant or branch changes. No such test is a TEST-GAP.
2. Spot-check a sample, at least one per changed file: revert or alter the
   line, run only the named test (`bundle exec rake test:<gem>
   N=/test_name/`, with `FERRO_DESKTOP=1` for a test in `test/desktop/`,
   or `cargo test <name>` in the gem for Rust), confirm it
   fails, then restore the line and confirm `git diff` shows nothing you
   introduced.
3. Report each spot-check: the line, the mutation, the test, and whether it
   failed.

## 4. Read the gates' results

Every change has to pass every gate (CONTRIBUTING.md, "Quality gates"). The
pre-push hook runs a few of them, and CI runs the rest after the push
(`docs/contributors/design/gate.md`, "What the hook leaves to CI"). Look up
CI's run of the change, or of a later commit that has it, once, without
waiting for it. Report its result, with the audited gems' test counts, each
skip with its reason, and any error or warning. A gate with no finished
result is UNVERIFIED. On your computer, run only what a specific finding
needs.

## 5. Report

Give a verdict, a findings table, the mutation spot-checks, the gate
results, and what you could not verify. Order findings by severity. Each
finding cites `path:line` in the change and the crate `path:line` it
diverges from, and proposes a fix.

```markdown
**Verdict:** APPROVE | APPROVE WITH NITS | CHANGES REQUESTED | REJECT
<two or three sentences: is the binding faithful, and what matters most>

Sources read: <crate> <version>; magnus <version>; rb-sys <version>

| # | Severity | Where | Crate source | Finding | Fix |
|---|---|---|---|---|---|
| 1 | BUG | gems/arboard/ext/ferro_arboard/src/lib.rs:310 | src/platform/linux/mod.rs:30-46 | An empty image reaches the PNG encoder, which panics | Refuse it with ConversionFailure first |

Mutation spot-checks: | Line | Mutation | Test | Failed? |
Gates: CI run ID, pass/fail, runs, assertions, failures, errors, skips, warnings
UNVERIFIED: <claim>: <why not checked> (<what would check it>)
```

| Severity | Meaning |
|---|---|
| BUG | Wrong behavior a user can hit: a panic, a hang, data loss, a broken install |
| PARITY | Differs from the crate without a documented, justified deviation, or omits a public item |
| TEST-GAP | Behavior no test would catch if deleted or mutated, or a test that exercises only a stub |
| DOC | RDoc, RBS, CHANGELOG, README, ADR, or design document is missing, wrong, or contradicts the crate's docs |
| NIT | Style or clarity; never blocks |

Mark anything you inferred but did not read or run as UNVERIFIED, and say
what would verify it.
