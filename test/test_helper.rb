# frozen_string_literal: true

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

# The tags of a clone, which tests that read the gems' releases compare the
# working tree with. The pre-push hook fetches the tags before the tests
# (tasks/setup.rb), and CI's checkout fetches them, so a run there with no
# tags is an error, where a clone of one's own may have none and skips.
module ReleaseTags
  # The tags of the repository at +root+. It raises when git cannot answer,
  # so that a run which could not list the tags says why, and is never taken
  # for a clone that has none.
  def self.of(root)
    output, error, status = Open3.capture3("git", "tag", "--list", chdir: root)
    raise "git tag --list in #{root} failed (#{status.exitstatus}): #{error.strip}" unless status.success?

    output.split
  end

  # Whether a run with no tags is an error, not a skip: the pre-push hook's
  # and CI's. A skip there would hide the check.
  def self.required?(env)
    env["CI"] == "true" || !env["FERRO_PRE_PUSH"].to_s.empty?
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
# The tooling's tests start with their temporary folder in memory where the
# system has some (tasks/memory_tmpdir.rb), so the home goes in it.
module OwnCargoHome
  # Points CARGO_HOME at a new folder in +parent+, the temporary folder
  # unless given another, until #restore_cargo_home.
  private def use_own_cargo_home(parent = nil)
    @cargo_home_before = ENV.fetch("CARGO_HOME", nil)
    @own_cargo_home = Dir.mktmpdir("ferro-cargo-home", parent)
    ENV["CARGO_HOME"] = @own_cargo_home
  end

  private def restore_cargo_home
    ENV["CARGO_HOME"] = @cargo_home_before
    FileUtils.rm_rf(@own_cargo_home) if @own_cargo_home
  end
end

# The bytes of a Windows DLL as WindowsImports reads them: the headers, and
# one section that holds an import table listing +imports+, which starts at
# +table+, a relative virtual address. A PE32+ file is a 64-bit program's,
# and a PE32 file a 32-bit one's. The optional header lists +directories+
# data directories, of which the import table is the second.
module PortableExecutable
  SECTION = 0x1000
  OFFSET = 0x200

  def self.dll(*imports, pe32_plus: true, directories: 16, table: SECTION)
    names = +""
    entries = imports.map do |name|
      entry = [0, 0, 0, SECTION + (20 * (imports.size + 1)) + names.bytesize, 0].pack("V5")
      names << name << "\0"
      entry
    end
    data = entries.join + ("\0" * 20) + names
    listed = Array.new(2 * directories, 0)
    listed[2, 2] = [imports.empty? ? 0 : table, data.bytesize] if directories > 1
    optional = [pe32_plus ? 0x20B : 0x10B].pack("v").ljust(pe32_plus ? 108 : 92, "\0") +
      [directories, *listed].pack("V*")
    coff = [0xAA64, 1, 0, 0, 0, optional.bytesize, 0x2022].pack("vvVVVvv")
    section = [".idata", data.bytesize, SECTION, data.bytesize, OFFSET, 0, 0, 0, 0, 0].pack("a8V6v2V")
    [["MZ", 0x40, "PE"].pack("a60Va4"), coff, optional, section].join.ljust(OFFSET, "\0") + data
  end
end
