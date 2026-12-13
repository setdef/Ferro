# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"
require_relative "../../vendor/patched_crates"

# Tests how each gem gets a crate Ferro patches: the crate's submodule at
# its commit, with the patch beside it applied, written into the gem's
# vendor folder (docs/contributors/design/repository.md, "A crate
# patched in vendor/").
# The fixture is a superproject with one patched crate, demo, as a
# submodule of a repository in a temporary folder.
class TestPatchedCrates < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # Changes demo's second line, as Ferro's patch changes magnus.
  PATCH = <<~DIFF
    A line git apply skips, as it skips the header of Ferro's patches.

    diff --git a/notes.txt b/notes.txt
    --- a/notes.txt
    +++ b/notes.txt
    @@ -1,2 +1,2 @@
     one
    -two
    +deux
  DIFF

  # The fixture's superproject, made once for every test, which each test
  # copies: git links a submodule to its git folder by relative paths, so
  # a copy works on its own.
  def self.template
    @template ||= Dir.mktmpdir("ferro-patched").tap do |tmp|
      Minitest.after_run { FileUtils.rm_rf(tmp) }
      upstream = File.join(tmp, "upstream")
      git(tmp, "init", "--quiet", upstream)
      write(upstream, "notes.txt", "one\ntwo\n")
      write(upstream, "Cargo.toml", "[package]\nname = \"demo\"\n")
      write(upstream, "src/lib.rs", "pub fn demo() {}\n")
      commit(upstream, "first")
      root = File.join(tmp, "super")
      git(tmp, "init", "--quiet", root)
      git(root, "-c", "protocol.file.allow=always", "submodule", "add", "--quiet", upstream, "vendor/demo")
      write(root, "vendor/demo.patch", PATCH)
      # As the repository's .gitattributes keeps its patches, so a Windows
      # checkout with core.autocrlf true, such as a linked worktree's, gets
      # the patch as committed.
      write(root, ".gitattributes", "/vendor/*.patch -text\n")
      commit(root, "superproject")
    end
  end

  def self.write(dir, path, content)
    file = File.join(dir, path)
    FileUtils.mkdir_p(File.dirname(file))
    File.binwrite(file, content)
  end

  def self.commit(dir, message)
    git(dir, "add", "--all")
    git(dir, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.com", "commit", "--quiet", "-m", message)
  end

  def self.git(dir, *arguments)
    output, status = Open3.capture2e("git", *arguments, chdir: dir)
    raise "git #{arguments.join(' ')} failed in #{dir}:\n#{output}" unless status.success?

    output
  end

  def setup
    @tmp = Dir.mktmpdir("ferro-patched")
    @root = File.join(@tmp, "super")
    FileUtils.cp_r(File.join(self.class.template, "super"), @root)
    @submodule = File.join(@root, "vendor", "demo")
    @gem = File.join(@root, "gems", "url")
    FileUtils.mkdir_p(@gem)
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def test_writes_the_crate_at_its_commit_with_the_patch_applied_into_a_folder_named_for_the_gem
    written = PatchedCrates.new(root: @root).write(@gem)

    folder = File.join(@gem, "vendor", "demo_url")
    assert_equal [folder], written
    assert_equal "one\ndeux\n", File.binread(File.join(folder, "notes.txt"))
    assert_equal "pub fn demo() {}\n", File.binread(File.join(folder, "src", "lib.rs"))
    refute_path_exists File.join(folder, ".git")
    refute_path_exists "#{folder}.partial"
  end

  def test_names_each_crate_that_has_a_patch
    assert_equal %w[demo], PatchedCrates.new(root: @root).names
  end

  # On Windows git checks text out with CRLF where core.autocrlf is true,
  # and a patch written with LF would then not apply to the files.
  def test_writes_the_commits_bytes_whatever_core_autocrlf_and_the_submodules_working_tree_say
    git(@submodule, "config", "core.autocrlf", "true")
    write(@submodule, "notes.txt", "one\r\nan edit nobody committed\r\n")

    PatchedCrates.new(root: @root).write(@gem)

    assert_equal "one\ndeux\n", File.binread(File.join(@gem, "vendor", "demo_url", "notes.txt"))
  end

  def test_takes_the_commit_the_submodule_has_checked_out
    write(@submodule, "added.rs", "pub fn added() {}\n")
    commit(@submodule, "second")

    PatchedCrates.new(root: @root).write(@gem)

    assert_path_exists File.join(@gem, "vendor", "demo_url", "added.rs")
  end

  def test_writing_again_with_nothing_changed_leaves_the_folder_as_it_is
    PatchedCrates.new(root: @root).write(@gem)
    file = File.join(@gem, "vendor", "demo_url", "notes.txt")
    File.utime(Time.at(0), Time.at(0), file)

    assert_empty PatchedCrates.new(root: @root).write(@gem)
    assert_equal Time.at(0), File.mtime(file)
  end

  def test_a_new_commit_writes_the_folder_again_without_the_files_the_commit_dropped
    PatchedCrates.new(root: @root).write(@gem)
    FileUtils.rm(File.join(@submodule, "src", "lib.rs"))
    commit(@submodule, "second")

    refute_empty PatchedCrates.new(root: @root).write(@gem)
    refute_path_exists File.join(@gem, "vendor", "demo_url", "src", "lib.rs")
  end

  def test_a_changed_patch_writes_the_folder_again
    PatchedCrates.new(root: @root).write(@gem)
    write(@root, "vendor/demo.patch", PATCH.sub("+deux", "+zwei"))

    PatchedCrates.new(root: @root).write(@gem)

    assert_equal "one\nzwei\n", File.binread(File.join(@gem, "vendor", "demo_url", "notes.txt"))
  end

  def test_a_patch_that_does_not_apply_fails_with_the_patch_and_the_commit
    write(@root, "vendor/demo.patch", PATCH.sub("-two", "-three"))
    commit = git(@submodule, "rev-parse", "HEAD").strip

    error = assert_raises(PatchedCrates::Failure) { PatchedCrates.new(root: @root).write(@gem) }

    assert_match(%r{\Avendor/demo\.patch does not apply to vendor/demo at #{commit}:}, error.message)
    refute_path_exists File.join(@gem, "vendor", "demo_url.stamp")
  end

  # A linked worktree, such as the pre-push hook's for Ruby 4.0, gets no
  # checkout of the submodule from git worktree add.
  def test_a_linked_worktree_takes_the_recorded_commit_from_the_main_checkouts_copy
    worktree = File.join(@tmp, "worktree")
    git(@root, "worktree", "add", "--quiet", "--detach", worktree)
    gem = File.join(worktree, "gems", "url")
    FileUtils.mkdir_p(gem)
    write(@submodule, "added.rs", "pub fn added() {}\n")
    commit(@submodule, "a commit the superproject does not record")

    crates = PatchedCrates.new(root: worktree)

    assert_predicate crates, :available?
    crates.write(gem)
    assert_equal "one\ndeux\n", File.binread(File.join(gem, "vendor", "demo_url", "notes.txt"))
    refute_path_exists File.join(gem, "vendor", "demo_url", "added.rs")
  end

  def test_a_clone_without_the_submodule_fails_saying_how_to_check_it_out
    clone = File.join(@tmp, "clone")
    git(@tmp, "clone", "--quiet", @root, clone)
    crates = PatchedCrates.new(root: clone)

    refute_predicate crates, :available?
    error = assert_raises(PatchedCrates::Failure) { crates.write(File.join(clone, "gems", "url")) }
    assert_equal "vendor/demo is not checked out: run git submodule update --init", error.message
  end

  # The script CI runs before it builds the source gems, on this
  # repository's submodules and patches, so the gate fails when a patch
  # stops applying to its submodule's commit.
  def test_every_patch_of_this_repository_applies_to_its_submodule
    gem = File.join(@tmp, "url")
    FileUtils.mkdir_p(gem)
    names = PatchedCrates.new(root: ROOT).names

    output, status = Open3.capture2e(RbConfig.ruby, File.join(ROOT, "vendor", "patched_crates.rb"), gem)

    assert status.success?, output
    refute_empty names
    names.each { |name| assert_path_exists File.join(gem, "vendor", "#{name}_url", "Cargo.toml") }
  end

  # Each gem carries a copy of magnus in its vendor folder, which must be
  # the submodule's crate with the patch applied, or the gems would build
  # a change the patch does not record.
  def test_each_gems_copy_of_magnus_is_the_submodules_crate_with_the_patch_applied
    gem = File.join(@tmp, "url")
    FileUtils.mkdir_p(gem)
    PatchedCrates.new(root: ROOT).write(gem)
    patched = File.join(gem, "vendor", "magnus_url", "src")
    expected = Dir.glob("**/*", base: patched).select { |path| File.file?(File.join(patched, path)) }.sort
    copies = Tracked.files(ROOT, "gems/*/vendor/magnus_*/src/**").group_by { |path| path.split("/src/", 2).first }

    refute_empty copies
    copies.each do |copy, files|
      assert_equal expected, files.map { |path| path.split("/src/", 2).last }.sort, copy
      expected.each do |path|
        # A Windows checkout with core.autocrlf true has the copies with
        # CRLF, where the writer writes the commit's LF.
        copied = File.binread(File.join(ROOT, copy, "src", path)).gsub("\r\n", "\n")
        assert_equal File.binread(File.join(patched, path)), copied, "#{copy}/src/#{path}"
      end
    end
  end

  # git would otherwise give a Windows checkout with core.autocrlf true the
  # patch with CRLF, which git apply reads as part of each line.
  def test_git_checks_every_patch_out_unconverted
    PatchedCrates.new(root: ROOT).names.each do |name|
      attributes = git(ROOT, "check-attr", "text", "--", "vendor/#{name}.patch")

      assert_equal "vendor/#{name}.patch: text: unset\n", attributes
    end
  end

  private def write(...)
    self.class.write(...)
  end

  private def commit(...)
    self.class.commit(...)
  end

  private def git(...)
    self.class.git(...)
  end
end
