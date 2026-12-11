---
name: commit-session
description: Commits a finished step of Ferro work on trunk and pushes it - checks that the step is done, makes a scoped Conventional Commit, lets the pre-push hook run the gate on exactly that commit, and stops short of tagging or releasing. Use when a step is done and the user wants it committed or pushed, or asks to wrap up, finish, or land the work.
---

<!-- SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com> -->
<!-- SPDX-License-Identifier: CC-BY-SA-4.0 -->

# Commit and push a step

CONTRIBUTING.md ("Committing to the trunk", "Commit messages", and the
changelog rules in "Writing things down") sets the rules: small commits on
`trunk`, scoped Conventional Commits whose body explains why, the agent's
footer, and the gate before every push. Never force-push, and never commit
a session transcript. Follow them; this skill is the order of operations.
If your instructions say an orchestrator commits, stop after step 1 and
hand over the message instead.

## 1. Check that the step is done

Walk the step's brief item by item. Each is done, or deferred as
impossible to bind in Ruby, with that said in the RDoc and the gem's design
document (any other deferral is unfinished work, with an issue;
CONTRIBUTING.md, "What the project is"). Confirm each touched gem's
CHANGELOG, RDoc, RBS, and README cover every change a user can observe.
Run the tests the change touches (`bundle exec rake gate:<name>` for one
gem), and `bundle exec rake rubocop:autocorrect`.

## 2. Commit

```sh
git add -A                       # rake tasks and gemspecs read git ls-files
PAGER=cat git status
PAGER=cat git diff --cached --stat
git commit -F <message file>
```

The message: a scoped Conventional Commits subject (`feat(arboard): ...`
for one gem, no scope for repository-wide work), a blank line, then a body
wrapped at 72 columns that explains in prose why this approach beat the
alternatives. No lists, no Markdown, no file inventory. End with the
`Co-authored-by` footer for the agent and model that did the work
(CONTRIBUTING.md, "Commit messages").

## 3. Push through the gate

To run the gate from a clean build, remove build output first:

```sh
rm -rf tmp target gems/*/tmp gems/*/target
find gems \( -name '*.bundle' -o -name '*.so' -o -name '*.dll' \) -delete
```

Then sync and push the commit you have checked out, which is `trunk` in
the main clone and a branch of its own in a worktree:

```sh
git fetch origin && git rebase origin/trunk
git rev-parse HEAD
git push origin <the 40-hex ID that printed>:trunk
```

Push the commit by its ID, never as `HEAD:trunk`: over https git
resolves `HEAD` again after the hook passes, so a commit made while the
gate ran would be pushed unchecked. Make no commit in a worktree while its
push runs.

The pre-push hook (`.githooks/pre-push`, which `bin/setup` installs) runs
the gate on that commit, cut to the gems the push changes since the
commit it replaces on `trunk` (`rake gate:affected`, `docs/contributors/design/gate.md`), or every
check when the push changes the tooling. It refuses the push while
anything is uncommitted or untracked, since the gate would test it. The
gate passes with zero errors and zero warnings, or nothing is pushed: fix
the cause, commit, and push again. Never pass `--no-verify`. If a gemspec,
a `Cargo.toml`, or an `extconf.rb` changed, run `bundle exec rake
package:install` before the push too.

## 4. Stop

Do not tag or release: neither CONTRIBUTING.md nor AGENTS.md says an agent
may. Cutter tags and releases a gem when a run on `trunk` passes a commit
whose CHANGELOG lists something new for it
(`docs/contributors/design/repository.md`, "Releasing through Cutter"). Report
the commit hash, the gate's counts and skips, and anything deferred. CI
runs the gate on the systems yours is not; if it turns `trunk` red, fixing
or reverting that commit comes before any other work.
