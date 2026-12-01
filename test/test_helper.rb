# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

# The root tests cover Ferro's tooling (tasks/ and .agents/), not its gems;
# each gem's tests live in gems/<name>/test.
require "minitest/autorun"
require "stringio"

# The tests make throwaway git repositories and delete them in teardown.
# After a commit, git starts `git maintenance run --auto` in the background
# (maintenance.autoDetach, on by default since git 2.47), which creates and
# removes .git/objects/maintenance.lock while teardown deletes the
# directory, so the removal can fail on a file that vanished (seen on
# macOS CI). Every git the tests run, directly or through the tasks they
# test, skips that work.
ENV["GIT_CONFIG_COUNT"] = "2"
ENV["GIT_CONFIG_KEY_0"] = "maintenance.auto"
ENV["GIT_CONFIG_VALUE_0"] = "false"
ENV["GIT_CONFIG_KEY_1"] = "gc.auto"
ENV["GIT_CONFIG_VALUE_1"] = "0"

# Run from a git hook, these tests inherit what git sets for it, such as
# GIT_INDEX_FILE, the relative path .git/index, during a commit. A git the
# tests run in their own repositories would resolve it there; in a
# worktree, whose .git is a file, it fails ("index file open failed: Not a
# directory"). The pre-push hook, which runs the gate, unsets these itself
# (.githooks/pre-push); this covers a run from any other hook. The tests'
# repositories use their own indexes.
ENV.delete("GIT_INDEX_FILE")

require "open3"

# What the repository lists, as opposed to what its folders hold. A build
# machine's workspace keeps untracked, ignored build output between runs,
# among it a folder an earlier commit's gem left under gems/, so a test that
# globs the working tree for the repository's gems or their files gets an
# answer that depends on the workspace. Such a test reads these instead.
module Tracked
  # The files git lists under +root+ that match +pathspecs+, each as a path
  # relative to +root+, sorted. A pathspec's * stops at a slash and ** crosses
  # slashes, as in Dir.glob.
  def self.files(root, *pathspecs)
    magic = pathspecs.map { |pathspec| ":(glob)#{pathspec}" }
    listing, errors, status = Open3.capture3("git", "ls-files", "-z", "--", *magic, chdir: root)
    raise "git ls-files failed: #{errors}" unless status.success?

    listing.split("\0").sort
  end

  # The gems' folders under +root+, each relative to it: every folder under
  # gems/ that git lists a file in, so a gem folder that lacks a file a test
  # looks for is still one.
  def self.gem_dirs(root)
    files(root, "gems/*/**").map { |path| path.split("/").first(2).join("/") }.uniq
  end
end
