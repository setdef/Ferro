# frozen_string_literal: true

require "test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "rubygems/package"
require "stringio"
require "tmpdir"
require_relative "../../vendor/patched_crates"
require_relative "../../tasks/ferro_gems"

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

  # A gem's manifest that takes demo, patched, from the folder the writer
  # writes for ferro-notify_rust.
  MANIFEST = <<~TOML
    # vendor/patched_crates.rb writes vendor/demo_notify_rust.
    [patch.crates-io]
    demo = { path = "vendor/demo_notify_rust" }
  TOML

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
      write(upstream, "LICENSE", "Demo's license\n")
      git(upstream, "add", "--all")
      # A symlink, as magnus-macros/LICENSE is, made through the index so
      # that it is one on every system.
      blob = Open3.capture2("git", "hash-object", "-w", "--stdin", stdin_data: "../LICENSE", chdir: upstream).first.strip
      git(upstream, "update-index", "--add", "--cacheinfo", "120000,#{blob},src/LICENSE")
      git(upstream, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.com", "commit", "--quiet", "-m", "first")
      root = File.join(tmp, "super")
      git(tmp, "init", "--quiet", root)
      git(root, "-c", "protocol.file.allow=always", "submodule", "add", "--quiet", upstream, "vendor/demo")
      write(root, "vendor/demo.patch", PATCH)
      # ferro-notify_rust's manifest lists the folder it takes demo from.
      write(root, "gems/notify_rust/Cargo.toml", MANIFEST)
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
    @gem = File.join(@root, "gems", "notify_rust")
    FileUtils.mkdir_p(@gem)
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def test_writes_the_crate_at_its_commit_with_the_patch_applied_into_a_folder_named_for_the_gem
    written = PatchedCrates.new(root: @root).write(@gem)

    folder = File.join(@gem, "vendor", "demo_notify_rust")
    assert_equal [folder], written
    assert_equal "one\ndeux\n", File.binread(File.join(folder, "notes.txt"))
    assert_equal "pub fn demo() {}\n", File.binread(File.join(folder, "src", "lib.rs"))
    refute_path_exists File.join(folder, ".git")
    refute_path_exists "#{folder}.partial"
  end

  # RubyGems warns of a symlink in a gem, and Windows checks one out as
  # text, so the crate's symlinks arrive as the files they name, as cargo
  # package makes them.
  def test_writes_a_symlink_as_the_file_it_names
    PatchedCrates.new(root: @root).write(@gem)

    license = File.join(@gem, "vendor", "demo_notify_rust", "src", "LICENSE")
    refute File.symlink?(license)
    assert_equal "Demo's license\n", File.binread(license)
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

    assert_equal "one\ndeux\n", File.binread(File.join(@gem, "vendor", "demo_notify_rust", "notes.txt"))
  end

  def test_takes_the_commit_the_submodule_has_checked_out
    write(@submodule, "added.rs", "pub fn added() {}\n")
    commit(@submodule, "second")

    PatchedCrates.new(root: @root).write(@gem)

    assert_path_exists File.join(@gem, "vendor", "demo_notify_rust", "added.rs")
  end

  def test_writing_again_with_nothing_changed_leaves_the_folder_as_it_is
    PatchedCrates.new(root: @root).write(@gem)
    file = File.join(@gem, "vendor", "demo_notify_rust", "notes.txt")
    File.utime(Time.at(0), Time.at(0), file)

    assert_empty PatchedCrates.new(root: @root).write(@gem)
    assert_equal Time.at(0), File.mtime(file)
  end

  def test_a_new_commit_writes_the_folder_again_without_the_files_the_commit_dropped
    PatchedCrates.new(root: @root).write(@gem)
    FileUtils.rm(File.join(@submodule, "src", "lib.rs"))
    commit(@submodule, "second")

    refute_empty PatchedCrates.new(root: @root).write(@gem)
    refute_path_exists File.join(@gem, "vendor", "demo_notify_rust", "src", "lib.rs")
  end

  def test_a_changed_patch_writes_the_folder_again
    PatchedCrates.new(root: @root).write(@gem)
    write(@root, "vendor/demo.patch", PATCH.sub("+deux", "+zwei"))

    PatchedCrates.new(root: @root).write(@gem)

    assert_equal "one\nzwei\n", File.binread(File.join(@gem, "vendor", "demo_notify_rust", "notes.txt"))
  end

  def test_a_patch_that_does_not_apply_fails_with_the_patch_and_the_commit
    write(@root, "vendor/demo.patch", PATCH.sub("-two", "-three"))
    commit = git(@submodule, "rev-parse", "HEAD").strip

    error = assert_raises(PatchedCrates::Failure) { PatchedCrates.new(root: @root).write(@gem) }

    assert_match(%r{\Avendor/demo\.patch does not apply to vendor/demo at #{commit}:}, error.message)
    refute_path_exists File.join(@gem, "vendor", "demo_notify_rust.stamp")
  end

  # A linked worktree, such as the pre-push hook's for Ruby 4.0, gets no
  # checkout of the submodule from git worktree add.
  def test_a_linked_worktree_takes_the_recorded_commit_from_the_main_checkouts_copy
    worktree = File.join(@tmp, "worktree")
    git(@root, "worktree", "add", "--quiet", "--detach", worktree)
    gem = File.join(worktree, "gems", "notify_rust")
    FileUtils.mkdir_p(gem)
    write(@submodule, "added.rs", "pub fn added() {}\n")
    commit(@submodule, "a commit the superproject does not record")

    crates = PatchedCrates.new(root: worktree)

    assert_predicate crates, :available?
    crates.write(gem)
    assert_equal "one\ndeux\n", File.binread(File.join(gem, "vendor", "demo_notify_rust", "notes.txt"))
    refute_path_exists File.join(gem, "vendor", "demo_notify_rust", "added.rs")
  end

  def test_a_clone_without_the_submodule_fails_saying_how_to_check_it_out
    clone = File.join(@tmp, "clone")
    git(@tmp, "clone", "--quiet", @root, clone)
    crates = PatchedCrates.new(root: clone)

    refute_predicate crates, :available?
    error = assert_raises(PatchedCrates::Failure) { crates.write(File.join(clone, "gems", "notify_rust")) }
    assert_equal "vendor/demo is not checked out: run git submodule update --init", error.message
  end

  # Bundler's copy of a git source in vendor/cache, which Bundler installs
  # from with no git: the submodule's files, a .git file that points
  # nowhere, and no git folder at all.
  private def bundler_cache_copy
    copy = File.join(@tmp, "cache-copy")
    FileUtils.cp_r(@root, copy)
    FileUtils.rm_rf(File.join(copy, ".git"))
    copy
  end

  def test_a_copy_without_git_folders_patches_the_submodules_files
    copy = bundler_cache_copy
    # As a checkout with core.autocrlf false leaves it; the next test takes CRLF.
    write(copy, "vendor/demo/notes.txt", "one\ntwo\n")
    write(copy, "vendor/demo/src/lib.rs", "pub fn demo() {}\n")
    gem = File.join(copy, "gems", "notify_rust")

    crates = PatchedCrates.new(root: copy)

    assert_predicate crates, :available?
    crates.write(gem)
    assert_equal "one\ndeux\n", File.binread(File.join(gem, "vendor", "demo_notify_rust", "notes.txt"))
    assert_equal "pub fn demo() {}\n", File.binread(File.join(gem, "vendor", "demo_notify_rust", "src", "lib.rs"))
    refute_path_exists File.join(gem, "vendor", "demo_notify_rust", ".git")
  end

  def test_a_copy_without_git_folders_takes_files_with_crlf_and_ends_added_lines_so
    copy = bundler_cache_copy
    write(copy, "vendor/demo/notes.txt", "one\r\ntwo\r\n")
    gem = File.join(copy, "gems", "notify_rust")

    PatchedCrates.new(root: copy).write(gem)

    assert_equal "one\r\ndeux\r\n", File.binread(File.join(gem, "vendor", "demo_notify_rust", "notes.txt"))
  end

  def test_a_copy_without_git_folders_fails_where_the_patch_does_not_apply
    copy = bundler_cache_copy
    write(copy, "vendor/demo/notes.txt", "one\nthree\n")

    error = assert_raises(PatchedCrates::Failure) { PatchedCrates.new(root: copy).write(File.join(copy, "gems", "notify_rust")) }

    assert_equal "vendor/demo.patch does not apply to notes.txt at line 1", error.message
    refute_path_exists File.join(copy, "gems", "notify_rust", "vendor", "demo_notify_rust")
  end

  def test_a_patch_adds_and_deletes_files_and_shifts_later_hunks
    dir = File.join(@tmp, "files")
    write(dir, "list.txt", (1..20).map { |n| "#{n}\n" }.join)
    write(dir, "gone.txt", "bye\n")
    patch = <<~DIFF
      diff --git a/list.txt b/list.txt
      --- a/list.txt
      +++ b/list.txt
      @@ -2,2 +2,3 @@
       2
      +2.5
       3
      @@ -10,2 +11,1 @@
       10
      -11
      diff --git a/new.txt b/new.txt
      new file mode 100644
      --- /dev/null
      +++ b/new.txt
      @@ -0,0 +1,1 @@
      +hello
      diff --git a/gone.txt b/gone.txt
      deleted file mode 100644
      --- a/gone.txt
      +++ /dev/null
      @@ -1 +0,0 @@
      -bye
    DIFF

    PatchedCrates::Patch.new(patch, name: "demo.patch").apply(dir)

    expected = [1, 2, 2.5, *3..10, *12..20].map { |n| "#{n}\n" }.join
    assert_equal expected, File.binread(File.join(dir, "list.txt"))
    assert_equal "hello\n", File.binread(File.join(dir, "new.txt"))
    refute_path_exists File.join(dir, "gone.txt")
  end

  def test_a_patch_that_changes_a_files_last_newline_fails
    patch = "diff --git a/a b/a\n--- a/a\n+++ b/a\n@@ -1 +1 @@\n-x\n+y\n\\ No newline at end of file\n"

    error = assert_raises(PatchedCrates::Failure) { PatchedCrates::Patch.new(patch, name: "demo.patch") }

    assert_match(/ends in a newline/, error.message)
  end

  # Both ways of writing a crate give the same files, on this repository's
  # patches.
  # The git folder and commit of this repository's submodule +name+, as
  # the writer finds them in a checkout or a linked worktree.
  private def submodule_commit(name)
    submodule = File.join(ROOT, "vendor", name)
    if File.exist?(File.join(submodule, ".git"))
      [git(submodule, "rev-parse", "--absolute-git-dir").strip, git(submodule, "rev-parse", "HEAD").strip]
    else
      common = git(ROOT, "rev-parse", "--path-format=absolute", "--git-common-dir").strip
      [File.join(common, "modules", "vendor", name), git(ROOT, "ls-files", "--stage", "--", "vendor/#{name}")[/\A160000 (\h+)/, 1]]
    end
  end

  # Writes the files of this repository's submodule +name+ at its commit
  # into +dir+, as Bundler's copy in vendor/cache has them, leaving out its
  # symlinks, and answers their paths.
  private def copy_submodule(name, dir)
    git_dir, commit = submodule_commit(name)
    # git archive converts line endings where the checkout's config has
    # core.autocrlf true, as a clone on Windows does; Bundler's copy has the
    # commit's bytes.
    tar, status = Open3.capture2("git", "-c", "core.autocrlf=false", "--git-dir", git_dir, "archive", "--format=tar", commit,
      binmode: true)
    assert status.success?
    links = []
    Gem::Package::TarReader.new(StringIO.new(tar)).each do |entry|
      links << entry.full_name if entry.symlink?
      next unless entry.file?

      write(dir, entry.full_name, entry.read.to_s)
    end
    links
  end

  # Both ways of writing a crate give the same files, on this repository's
  # patches, but for the crate's symlinks, which a git-less copy made on
  # Windows has as files that hold their targets' names.
  def test_without_git_this_repositorys_patches_give_what_git_gives
    copy = File.join(@tmp, "copy")
    FileUtils.mkdir_p(File.join(copy, "vendor"))
    links = PatchedCrates.new(root: ROOT).names.flat_map do |name|
      FileUtils.cp(File.join(ROOT, "vendor", "#{name}.patch"), File.join(copy, "vendor"))
      crate = PatchedCrates::SETTINGS.dig(name, :crate)
      copy_submodule(name, File.join(copy, "vendor", name)).filter_map do |link|
        next link unless crate

        link.delete_prefix("#{crate}/") if link.start_with?("#{crate}/")
      end
    end
    written = TAKERS.flat_map do |name|
      with_git = File.join(@tmp, "git", name)
      without = File.join(copy, "gems", name)
      [with_git, without].each { |gem| copy_manifests(name, gem) }

      PatchedCrates.new(root: ROOT).write(with_git)
      PatchedCrates.new(root: copy).write(without)

      PatchedCrates.new(root: ROOT).folders(with_git).each do |folder|
        a = File.join(with_git, folder)
        b = File.join(without, folder)
        files = Dir.glob("**/*", File::FNM_DOTMATCH, base: a).select { |path| File.file?(File.join(a, path)) }.sort - links
        assert_equal files, Dir.glob("**/*", File::FNM_DOTMATCH, base: b).select { |path| File.file?(File.join(b, path)) }.sort
        files.each { |path| assert_equal File.binread(File.join(a, path)), File.binread(File.join(b, path)), path }
      end
    end
    assert_equal PatchedCrates.new(root: ROOT).names.size, written.size
  end

  # The block each gem's extconf.rb runs before create_rust_makefile.
  EXTCONF_BLOCK = /^# Cargo takes each crate Ferro patches.*?^end\n(?=create_rust_makefile)/m

  # Runs the extconf.rb of ferro-notify_rust, copied to the same place under
  # +root+, as RubyGems runs it, in a build folder of its own, and answers
  # what it printed and whether it passed.
  private def run_extconf(root)
    ext = File.join(root, "gems", "notify_rust", "ext", "ferro_notify_rust")
    FileUtils.mkdir_p(ext)
    FileUtils.cp(File.join(ROOT, "gems", "notify_rust", "ext", "ferro_notify_rust", "extconf.rb"), ext)
    build = File.join(@tmp, "build")
    FileUtils.mkdir_p(build)
    output, status = Open3.capture2e({ "RB_SYS_CARGO_TARGET_DIR" => nil }, RbConfig.ruby, File.join(ext, "extconf.rb"),
      chdir: build)
    [output, status.success?]
  end

  # A Bundler checkout of a git source, as this fixture is, with the writer
  # where the repository keeps it.
  def test_extconf_writes_the_patched_crates_in_a_checkout
    FileUtils.cp(File.join(ROOT, "vendor", "patched_crates.rb"), File.join(@root, "vendor"))

    output, passed = run_extconf(@root)

    assert passed, output
    assert_equal "one\ndeux\n", File.binread(File.join(@gem, "vendor", "demo_notify_rust", "notes.txt"))
  end

  def test_extconf_in_a_checkout_without_the_submodule_says_the_gemfile_line_needs_submodules
    clone = File.join(@tmp, "clone")
    git(@tmp, "clone", "--quiet", @root, clone)
    FileUtils.cp(File.join(ROOT, "vendor", "patched_crates.rb"), File.join(clone, "vendor"))

    output, passed = run_extconf(clone)

    refute passed
    assert_includes output, "vendor/demo is not checked out"
    assert_includes output, "needs submodules: true"
  end

  # An installed gem, as RubyGems unpacks one, has no checkout around it,
  # and builds from the folders it ships.
  def test_extconf_in_an_installed_gem_writes_nothing
    output, passed = run_extconf(File.join(@tmp, "ferro-notify_rust-1.0.0"))

    assert passed, output
    assert_empty Dir.glob("**/demo_notify_rust*", base: @tmp)
  end

  # Each gem that takes a patched crate writes it in its extconf.rb.
  def test_every_gems_extconf_runs_the_same_block
    crates = PatchedCrates.new(root: ROOT)
    blocks = FERRO_GEMS.select { |gem| crates.folders(gem.dir).any? }.to_h do |gem|
      [gem.name, File.read(File.join(ROOT, gem.dir, gem.crate, "extconf.rb"))[EXTCONF_BLOCK]]
    end

    assert blocks.values.all?, "extconf.rb without the block: #{blocks.select { |_, block| block.nil? }.keys}"
    assert_equal 1, blocks.values.uniq.size
  end

  # Each gem's Cargo.toml takes each patched crate from the folder the
  # writer writes, and its gemspec lists that folder's Cargo.toml.
  def test_every_gem_takes_each_patched_crate_from_the_folder_the_writer_writes
    crates = PatchedCrates.new(root: ROOT)
    FERRO_GEMS.each do |gem|
      manifests = [File.join(gem.dir, "Cargo.toml"), File.join(gem.dir, gem.crate, "Cargo.toml")]
        .map { |path| File.read(File.join(ROOT, path)) }.join
      crates.folders(gem.dir).each do |folder|
        assert_match(%r{path = "(?:\.\./\.\./)?#{Regexp.escape(folder)}"}, manifests, gem.name)
        assert_includes File.read(File.join(ROOT, gem.gemspec_path)), folder, gem.name
      end
    end
  end

  # A gem takes a patched crate when its Cargo manifests list the folder
  # the writer writes for it: ferro-rb_sys takes no magnus, and
  # ferro-zerovec takes ferro-magnus's, from vendor/magnus_magnus.
  def test_a_gem_takes_the_patched_crates_its_manifests_list
    crates = PatchedCrates.new(root: ROOT)

    assert_empty crates.folders("gems/rb_sys")
    assert_empty crates.folders("gems/zerovec")
    assert_equal ["vendor/magnus_magnus"], crates.folders("gems/magnus")
    assert_equal ["vendor/magnus_notify_rust"], crates.folders("gems/notify_rust")
    assert_equal ["vendor/time_macros_time"], crates.folders("gems/time")
  end

  def test_a_gem_whose_manifests_list_no_folder_of_a_crate_takes_none
    gem = File.join(@root, "gems", "rb_sys")
    write(gem, "Cargo.toml", "# vendor/demo_rb_sys would be the folder.\n[workspace]\n")

    assert_empty PatchedCrates.new(root: @root).folders(gem)
    assert_empty PatchedCrates.new(root: @root).write(gem)
    refute_path_exists File.join(gem, "vendor")
  end

  # ferro-time's library crates take time-macros from the gem's vendor
  # folder, two folders up.
  def test_a_gem_takes_a_crate_its_extension_crates_manifest_lists
    gem = File.join(@root, "gems", "time")
    write(gem, "ext/ferro_time/Cargo.toml", %(demo = { package = "demo", path = "../../vendor/demo_time" }\n))

    assert_equal ["vendor/demo_time"], PatchedCrates.new(root: @root).folders(gem)
  end

  # Another gem's folder is not this gem's: a gem on ferro-magnus's
  # library lists ferro-magnus's folder of the patched magnus.
  def test_a_folder_named_for_another_gem_is_not_this_gems
    gem = File.join(@root, "gems", "zerovec")
    write(gem, "Cargo.toml", %(demo = { path = "vendor/demo_magnus" }\n))

    assert_empty PatchedCrates.new(root: @root).folders(gem)
  end

  # A gem's patched crates are written from each crate's submodule and
  # patch, which a release of the gem ships as code too.
  def test_a_gems_patched_crates_come_from_their_submodules_and_patches
    crates = PatchedCrates.new(root: ROOT)

    assert_empty crates.sources("gems/rb_sys")
    assert_equal %w[vendor/magnus vendor/magnus.patch], crates.sources("gems/notify_rust")
    assert_equal %w[vendor/time vendor/time.patch], crates.sources("gems/time")
  end

  # ferro-time locks time-macros from crates.io, as time's macros take it,
  # and runs the submodule's patched time-macros beside it, so the two must
  # be one release.
  def test_the_submodules_time_macros_is_the_release_time_locks
    git_dir, commit = submodule_commit("time")
    manifest = git(ROOT, "--git-dir", git_dir, "show", "#{commit}:time-macros/Cargo.toml")
    lock = File.read(File.join(ROOT, "gems", "time", "Cargo.lock"))
    locked = lock.split(/^\[\[package\]\]$/).find { |block| block.include?(%(name = "time-macros"\n)) }

    assert_equal locked[/^version = "([^"]+)"$/, 1], manifest[/^version = "([^"]+)"$/, 1]
  end

  # The script CI runs before it builds the source gems, on this
  # repository's submodules and patches, so the gate fails when a patch
  # stops applying to its submodule's commit.
  def test_every_patch_of_this_repository_applies_to_its_submodule
    gems = TAKERS.map { |name| File.join(@tmp, name).tap { |gem| copy_manifests(name, gem) } }
    folders = gems.flat_map { |gem| PatchedCrates.new(root: ROOT).folders(gem).map { |folder| File.join(gem, folder) } }

    output, status = Open3.capture2e(RbConfig.ruby, File.join(ROOT, "vendor", "patched_crates.rb"), *gems)

    assert status.success?, output
    assert_equal PatchedCrates.new(root: ROOT).names.size, folders.size
    folders.each { |folder| assert_path_exists File.join(folder, "Cargo.toml") }
  end

  # git would otherwise give a Windows checkout with core.autocrlf true the
  # patch with CRLF, which git apply reads as part of each line.
  def test_git_checks_every_patch_out_unconverted
    PatchedCrates.new(root: ROOT).names.each do |name|
      attributes = git(ROOT, "check-attr", "text", "--", "vendor/#{name}.patch")

      assert_equal "vendor/#{name}.patch: text: unset\n", attributes
    end
  end

  # Gems that between them take every patched crate: ferro-magnus the
  # patched magnus, and ferro-time the patched time-macros.
  TAKERS = %w[magnus time].freeze

  # Copies the manifests of ferro-+name+, which list the folders of the
  # patched crates it takes, to the folder +gem+.
  private def copy_manifests(name, gem)
    ["Cargo.toml", "ext/ferro_#{name}/Cargo.toml"].each do |path|
      write(gem, path, File.binread(File.join(ROOT, "gems", name, path)))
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
