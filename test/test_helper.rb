# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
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

require "fileutils"
require "open3"
require "tmpdir"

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

# Cargo holds a lock on the package cache in CARGO_HOME for every command it
# runs, `cargo metadata --offline` of a crate that depends on nothing from a
# registry included, and waits for each other Cargo process that holds it.
# The gate's compiles, fetches, and tests all run Cargo in one CARGO_HOME,
# so a test whose fixture asks Cargo a question waited out the others, past
# the watchdog's 60 s (setdef/Ferro#369). A test whose fixture needs no
# crate from a registry runs Cargo in a CARGO_HOME of its own, which no
# other process holds.
#
# In a new CARGO_HOME, Cargo creates files, its global cache's database
# among them, and waits for the disk's journal to commit them. On a Linux
# disk that six writers kept syncing, as the hook's compiles keep it, a
# fixture's `cargo metadata` waited 30 to 100 s that way and on no lock, and
# in /dev/shm, which is memory, it took 0.15 s at most (setdef/Ferro#401).
# So the home goes in memory where the system has some.
module OwnCargoHome
  MEMORY = "/dev/shm"

  # The folder an own CARGO_HOME goes in: +memory+ where the system has it,
  # and else the system's temporary folder.
  def self.parent(memory = MEMORY)
    File.writable?(memory) ? memory : Dir.tmpdir
  end

  # Points CARGO_HOME at a new folder in +parent+ until #restore_cargo_home.
  private def use_own_cargo_home(parent = OwnCargoHome.parent)
    @cargo_home_before = ENV.fetch("CARGO_HOME", nil)
    @own_cargo_home = Dir.mktmpdir("ferro-cargo-home", parent)
    ENV["CARGO_HOME"] = @own_cargo_home
  end

  private def restore_cargo_home
    ENV["CARGO_HOME"] = @cargo_home_before
    FileUtils.rm_rf(@own_cargo_home) if @own_cargo_home
  end
end
