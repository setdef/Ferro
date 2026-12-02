# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "date"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/bump"
require_relative "../../tasks/ferro_gems"

# Tests bump:<gem>:* in a throwaway repository holding a gem laid out as
# Ferro's are, with real git. A bump runs no gate: the pre-push hook checks
# the release commit when it is pushed.
class TestBump < Minitest::Test
  GEM = FerroGem.new(short_name: "demo", name: "ferro-demo", crate: "ext/ferro_demo", extension: "lib/ferro/demo/ferro_demo",
    packaged: [], native_namespace: "Ferro::Demo", platform_sigs: {}, platform_probe: "", smoke: "")

  README = <<~README
    = ferro-demo

    Install it from its tag:

      gem "ferro-demo", git: "https://github.com/setdef/Ferro", tag: "ferro-demo/v0.0.9", glob: "gems/demo/*.gemspec"

    Each release is on its {release page}[https://github.com/setdef/Ferro/releases/tag/ferro-demo/v0.0.9].
    Its sibling is at tag "ferro-other/v0.0.9", and the crate's v0.0.9 is no tag of this gem.

    Build it with gem build, then gem install --local ferro-demo-0.1.0.pre.1.gem or,
    from a platform gem, ferro-demo-0.1.0.pre.1-x86_64-linux-gnu.gem. The sibling's
    file is ferro-other-0.1.0.pre.1.gem, and ferro-demo-extra-0.1.0.pre.1.gem is none of this gem's.
  README

  def setup
    @root = Dir.mktmpdir("bump")
    write("gems/demo/lib/ferro/demo/version.rb", %(module Ferro\n  module Demo\n    VERSION = "0.1.0.pre.1"\n  end\nend\n))
    write("gems/demo/README.rdoc", README)
    write("gems/demo/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n\n### Added\n\n- A thing.\n\n" \
      "[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/demo\n")
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "0.1.0-pre.1"\n\n) +
      %([dependencies]\nmagnus = { version = "0.9.3" }\n))
    write("gems/demo/Cargo.lock", %([[package]]\nname = "ferro_demo"\nversion = "0.1.0-pre.1"\n\n[[package]]\nname = "magnus"\nversion = "0.9.3"\n))
    write("Gemfile.lock", "PATH\n  remote: gems/demo\n  specs:\n    ferro-demo (0.1.0.pre.1)\n\nCHECKSUMS\n  ferro-demo (0.1.0.pre.1)\n")
    git("init", "--quiet", "--initial-branch", "trunk")
    git("add", ".")
    commit("init")
  end

  def teardown
    [@root, @origin].compact.each { |dir| FileUtils.remove_entry(dir) }
  end

  private def write(path, content)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.write(File.join(@root, path), content)
  end

  private def read(path)
    File.read(File.join(@root, path))
  end

  private def git(*)
    system("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *, chdir: @root, exception: true,
      out: File::NULL, err: File::NULL)
  end

  private def commit(message)
    git("commit", "--quiet", "--message", message)
  end

  private def log
    IO.popen(["git", "log", "--format=%s", chdir: @root], &:read).lines.map(&:chomp)
  end

  private def bump(&)
    with_identity { bumper.run!(&) }
  end

  private def release_current
    with_identity { bumper.release_current! }
  end

  private def bumper
    Bump.new(root: @root, gem: GEM, date: Date.new(2026, 10, 25))
  end

  private def with_identity
    ENV["GIT_AUTHOR_NAME"] = ENV["GIT_COMMITTER_NAME"] = "Test"
    ENV["GIT_AUTHOR_EMAIL"] = ENV["GIT_COMMITTER_EMAIL"] = "test@example.com"
    yield
  ensure
    %w[GIT_AUTHOR_NAME GIT_COMMITTER_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_EMAIL].each { |name| ENV.delete(name) }
  end

  # A bare repository as origin, holding trunk, so the tag check can ask it.
  private def with_origin
    @origin = Dir.mktmpdir("bump-origin")
    system("git", "init", "--quiet", "--bare", @origin, exception: true, out: File::NULL, err: File::NULL)
    git("remote", "add", "origin", @origin)
    git("push", "--quiet", "origin", "trunk")
  end

  def test_a_prerelease_bump_writes_semver_and_rubygems_forms_where_each_belongs
    version = bump { |current| current.next(:major, "beta") }

    assert_equal "1.0.0-beta.1", version.to_s
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "1.0.0-beta.1")
    assert_includes read("gems/demo/ext/ferro_demo/Cargo.toml"), %(version = "1.0.0-beta.1")
    assert_includes read("gems/demo/ext/ferro_demo/Cargo.toml"), %(magnus = { version = "0.9.3" })
    assert_includes read("gems/demo/Cargo.lock"), %(name = "ferro_demo"\nversion = "1.0.0-beta.1")
    assert_includes read("gems/demo/Cargo.lock"), %(name = "magnus"\nversion = "0.9.3")
    assert_equal 2, read("Gemfile.lock").scan("ferro-demo (1.0.0.pre.beta.1)").size
    assert_includes read("gems/demo/CHANGELOG.md"), "## [Unreleased]\n\n## [1.0.0-beta.1] - 2026-10-25\n\n### Added\n\n- A thing.\n"
    assert_includes read("gems/demo/CHANGELOG.md"),
      "[1.0.0-beta.1]: https://github.com/setdef/Ferro/releases/tag/ferro-demo/v1.0.0-beta.1"
    assert_equal ["chore(demo): release 1.0.0-beta.1", "init"], log
    assert_equal <<~MESSAGE, IO.popen(["git", "log", "-1", "--format=%B", chdir: @root], &:read).chomp
      chore(demo): release 1.0.0-beta.1

      Release ferro-demo 1.0.0-beta.1. The entries that were under Unreleased
      in its CHANGELOG are now the 1.0.0-beta.1 section, dated 2026-10-25, and
      version.rb, the crate's Cargo.toml, its Cargo.lock, the root
      Gemfile.lock, and the README's install line name 1.0.0-beta.1. Tag it
      with rake release:demo:tag.

      Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
    MESSAGE
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  def test_a_bump_rewrites_each_of_the_gems_own_tags_in_its_readme
    bump { |current| current.next(:major, "beta") }

    assert_equal README.gsub("ferro-demo/v0.0.9", "ferro-demo/v1.0.0-beta.1")
      .gsub("ferro-demo-0.1.0.pre.1", "ferro-demo-1.0.0.pre.beta.1"), read("gems/demo/README.rdoc")
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
    assert_includes IO.popen(["git", "show", "--name-only", "--format=", "HEAD", chdir: @root], &:read), "gems/demo/README.rdoc"
  end

  def test_a_bump_stops_at_a_readme_that_names_no_tag_of_its_gem
    write("gems/demo/README.rdoc", "= ferro-demo\n\nNo tag here.\n")
    commit_all("untagged readme")

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:major, "beta") } }

    assert_includes error.message, "gems/demo/README.rdoc has no ferro-demo/v"
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.1.0.pre.1")
  end

  def test_a_hyphenated_version_bumps_to_the_next_prerelease
    write("gems/demo/lib/ferro/demo/version.rb", %(module Ferro\n  module Demo\n    VERSION = "0.2.0-pre.1"\n  end\nend\n))
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "0.2.0-pre.1"\n))
    write("gems/demo/Cargo.lock", %([[package]]\nname = "ferro_demo"\nversion = "0.2.0-pre.1"\n))
    write("Gemfile.lock", "PATH\n  specs:\n    ferro-demo (0.2.0.pre.pre.1)\n")
    commit_all("hyphenated")

    version = bump { |current| current.next(:patch, "pre") }

    assert_equal "0.2.0-pre.2", version.to_s
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.2.0-pre.2")
    assert_includes read("Gemfile.lock"), "ferro-demo (0.2.0.pre.pre.2)"
    assert_includes read("gems/demo/CHANGELOG.md"), "## [0.2.0-pre.2] - 2026-10-25"
  end

  def test_a_prerelease_cannot_follow_a_dotted_one_of_the_same_release_in_hyphens
    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch, "pre") } }

    assert_equal "0.1.0-pre.2 would come before 0.1.0.pre.1, and no label changes that: RubyGems sorts every hyphenated 0.1.0 prerelease below the dotted 0.1.0.pre.1. Release it as 0.1.0 with a bump and no label, stay dotted with exact[0.1.0.pre.2], or move to a later release in SemVer form, like exact[0.1.1-pre.1]", error.message
    assert_equal ["init"], log
  end

  def test_a_dotted_prerelease_is_released_as_the_plain_version
    version = bump { |current| current.next(:patch) }

    assert_equal "0.1.0", version.to_s
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.1.0")
    assert_includes read("gems/demo/ext/ferro_demo/Cargo.toml"), %(version = "0.1.0")
    assert_includes read("Gemfile.lock"), "ferro-demo (0.1.0)"
    assert_includes read("gems/demo/CHANGELOG.md"), "## [0.1.0] - 2026-10-25"
    assert_equal ["chore(demo): release 0.1.0", "init"], log
  end

  def test_exact_accepts_a_plain_zero_version
    assert_equal "0.3.0", bump { GemVersion.parse("0.3.0") }.to_s
  end

  def test_current_releases_a_plain_zero_version
    write("gems/demo/lib/ferro/demo/version.rb", %(module Ferro\n  module Demo\n    VERSION = "0.4.0"\n  end\nend\n))
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "0.4.0"\n))
    write("gems/demo/Cargo.lock", %([[package]]\nname = "ferro_demo"\nversion = "0.4.0"\n))
    write("Gemfile.lock", "PATH\n  specs:\n    ferro-demo (0.4.0)\n")
    commit_all("plain")
    with_origin

    assert_equal "0.4.0", release_current.to_s
  end

  def test_a_version_file_out_of_step_restores_everything
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "0.0.9"\n))
    commit_all("drift")

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:major, "beta") } }

    assert_includes error.message, "has no version 0.1.0-pre.1"
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  # Moves the demo gem to the stable +version+ in every file a bump edits.
  private def at_version(version)
    write("gems/demo/lib/ferro/demo/version.rb", %(module Ferro\n  module Demo\n    VERSION = "#{version}"\n  end\nend\n))
    write("gems/demo/ext/ferro_demo/Cargo.toml", %([package]\nname = "ferro_demo"\nversion = "#{version}"\n))
    write("gems/demo/Cargo.lock", %([[package]]\nname = "ferro_demo"\nversion = "#{version}"\n))
    write("Gemfile.lock", "PATH\n  specs:\n    ferro-demo (#{version})\n\nCHECKSUMS\n  ferro-demo (#{version})\n")
    commit_all("at #{version}")
  end

  private def commit_all(message)
    git("add", ".")
    commit(message)
  end

  def test_an_older_or_equal_version_is_refused
    error = assert_raises(Bump::Failure) { bump { GemVersion.parse("0.1.0.pre.1") } }

    assert_equal "0.1.0.pre.1 does not come after 0.1.0.pre.1", error.message
  end

  def test_a_stable_one_point_oh_is_released_from_trunk
    version = bump { |current| current.next(:major) }

    assert_equal "1.0.0", version.to_s
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "1.0.0")
    assert_includes read("gems/demo/ext/ferro_demo/Cargo.toml"), %(version = "1.0.0")
    assert_includes read("gems/demo/CHANGELOG.md"), "## [1.0.0] - 2026-10-25"
    assert_equal 2, read("Gemfile.lock").scan("ferro-demo (1.0.0)").size
    assert_equal ["chore(demo): release 1.0.0", "init"], log
  end

  def test_a_gem_past_one_point_oh_releases_patch_minor_and_major_from_trunk
    at_version("1.2.3")

    { patch: "1.2.4", minor: "1.3.0", major: "2.0.0" }.each do |level, expected|
      version = bump { |current| current.next(level) }

      assert_equal expected, version.to_s
      assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "#{expected}")
      assert_equal "chore(demo): release #{expected}", log.first
      git("reset", "--quiet", "--hard", "HEAD~1")
    end
  end

  def test_a_bad_label_is_reported
    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch, "pre-2") } }

    assert_includes error.message, "not a prerelease label"
  end

  def test_another_branch_or_a_dirty_tree_is_refused
    write("stray.txt", "")
    assert_equal "commit or stash your changes first", assert_raises(Bump::Failure) { bump { |c| c.next(:patch) } }.message

    FileUtils.rm(File.join(@root, "stray.txt"))
    git("switch", "--quiet", "--create", "topic")
    assert_equal "bump on trunk, not topic", assert_raises(Bump::Failure) { bump { |c| c.next(:patch) } }.message
  end

  def test_a_detached_head_at_origins_trunk_is_bumped
    with_origin
    git("switch", "--quiet", "--detach")

    bump { |current| current.next(:patch) }

    assert_equal ["chore(demo): release 0.1.0", "init"], log
  end

  def test_a_detached_head_behind_origins_trunk_is_refused
    with_origin
    git("switch", "--quiet", "--detach")
    other = Dir.mktmpdir("bump-other")
    system("git", "clone", "--quiet", "--branch", "trunk", @origin, other, exception: true, out: File::NULL, err: File::NULL)
    system("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "--quiet", "--allow-empty",
      "--message", "ahead", chdir: other, exception: true, out: File::NULL, err: File::NULL)
    system("git", "push", "--quiet", "origin", "HEAD:trunk", chdir: other, exception: true, out: File::NULL, err: File::NULL)
    FileUtils.remove_entry(other)

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch) } }

    assert_equal "bump on trunk's tip: this detached HEAD is not origin's trunk; fetch and check out origin/trunk", error.message
    assert_equal ["init"], log
  end

  def test_a_detached_head_with_no_origin_is_refused
    git("switch", "--quiet", "--detach")

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch) } }

    assert_includes error.message, "git fetch"
  end

  def test_current_releases_the_version_a_new_gem_starts_at
    with_origin

    version = release_current

    assert_equal "0.1.0.pre.1", version.to_s
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.1.0.pre.1")
    assert_includes read("gems/demo/ext/ferro_demo/Cargo.toml"), %(version = "0.1.0-pre.1")
    assert_includes read("gems/demo/CHANGELOG.md"), "## [Unreleased]\n\n## [0.1.0.pre.1] - 2026-10-25\n\n### Added\n\n- A thing.\n"
    assert_includes read("gems/demo/CHANGELOG.md"),
      "[0.1.0.pre.1]: https://github.com/setdef/Ferro/releases/tag/ferro-demo/v0.1.0.pre.1"
    assert_equal ["chore(demo): release 0.1.0.pre.1", "init"], log
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  def test_current_is_refused_once_the_version_is_tagged_here
    with_origin
    git("tag", "ferro-demo/v0.1.0.pre.1")

    error = assert_raises(Bump::Failure) { release_current }

    assert_equal "ferro-demo/v0.1.0.pre.1 already exists, so 0.1.0.pre.1 is released; bump past it", error.message
    assert_equal ["init"], log
  end

  def test_current_is_refused_once_origin_has_the_tag
    with_origin
    git("tag", "ferro-demo/v0.1.0.pre.1")
    git("push", "--quiet", "origin", "refs/tags/ferro-demo/v0.1.0.pre.1")
    git("tag", "--delete", "ferro-demo/v0.1.0.pre.1")

    error = assert_raises(Bump::Failure) { release_current }

    assert_equal "origin already has ferro-demo/v0.1.0.pre.1, so 0.1.0.pre.1 is released; bump past it", error.message
  end

  def test_current_is_refused_when_the_changelog_already_has_the_version
    with_origin
    write("gems/demo/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n\n- Another.\n\n## [0.1.0.pre.1] - 2026-10-24\n\n- A thing.\n\n" \
      "[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/demo\n")
    commit_all("released by hand")

    error = assert_raises(Bump::Failure) { release_current }

    assert_equal "gems/demo/CHANGELOG.md already has a 0.1.0.pre.1 section; bump past it", error.message
  end

  def test_current_is_refused_with_nothing_unreleased
    with_origin
    write("gems/demo/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n\n[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/demo\n")
    commit_all("empty")

    error = assert_raises(Bump::Failure) { release_current }

    assert_includes error.message, "nothing under Unreleased to release"
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  def test_current_is_refused_without_an_origin_to_ask
    error = assert_raises(Bump::Failure) { release_current }

    assert_includes error.message, "git ls-remote"
  end

  def test_current_is_refused_below_a_released_version
    with_origin
    git("tag", "ferro-demo/v0.2.0")

    error = assert_raises(Bump::Failure) { release_current }

    assert_equal "0.1.0.pre.1 is below 0.2.0, which is released; bump past it", error.message
  end

  # Releases the demo gem once, so it has a release commit and an empty
  # Unreleased section, then changes a file in its folder.
  private def released_then_changed(path: "gems/demo/lib/ferro/demo/other.rb")
    bump { |current| current.next(:patch) }
    write(path, "# changed\n") if path
    commit_all("change the gem") if path
  end

  def test_a_patch_with_no_entries_is_released_when_the_gems_folder_changed
    released_then_changed

    version = bump { |current| current.next(:patch) }

    assert_equal "0.1.1", version.to_s
    assert_includes read("gems/demo/CHANGELOG.md"), "## [Unreleased]\n\n## [0.1.1] - 2026-10-25\n\n## [0.1.0] - 2026-10-25\n"
    assert_includes read("gems/demo/CHANGELOG.md"), "[0.1.1]: https://github.com/setdef/Ferro/releases/tag/ferro-demo/v0.1.1"
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.1.1")
    assert_equal 2, read("Gemfile.lock").scan("ferro-demo (0.1.1)").size
    assert_equal "chore(demo): release 0.1.1", log.first
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  def test_a_release_with_no_entries_says_so_in_its_commit_message
    released_then_changed
    bump { |current| current.next(:patch) }

    body = IO.popen(["git", "log", "-1", "--format=%b", chdir: @root], &:read)

    assert_includes body, "has no entries"
    refute_includes body, "The entries that were under Unreleased"
  end

  def test_a_minor_or_major_with_no_entries_is_refused_and_nothing_written
    released_then_changed

    %i[minor major].each do |level|
      error = assert_raises(Bump::Failure) { bump { |current| current.next(level) } }

      assert_includes error.message, "only a patch release may have none"
    end
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.1.0")
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  def test_a_prerelease_with_no_entries_is_refused
    released_then_changed

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch, "beta") } }

    assert_includes error.message, "only a patch release may have none"
  end

  def test_a_patch_with_no_entries_is_refused_when_the_gems_folder_is_unchanged_since_its_release
    released_then_changed(path: nil)
    write("README-outside.md", "outside the gem\n")
    commit_all("change outside the gem")

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch) } }

    assert_includes error.message, "nothing under Unreleased to release"
    assert_includes error.message, "gems/demo has not changed since its release commit"
    assert_includes read("gems/demo/lib/ferro/demo/version.rb"), %(VERSION = "0.1.0")
    assert_empty IO.popen(["git", "status", "--porcelain", chdir: @root], &:read)
  end

  def test_a_patch_with_no_entries_is_refused_for_a_gem_with_no_release_commit
    write("gems/demo/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n\n[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/demo\n")
    commit_all("empty")

    error = assert_raises(Bump::Failure) { bump { |current| current.next(:patch) } }

    assert_includes error.message, "has no release commit"
  end

  def test_a_patch_with_entries_needs_no_change_since_the_last_release
    released_then_changed(path: nil)
    write("gems/demo/CHANGELOG.md", read("gems/demo/CHANGELOG.md").sub("## [Unreleased]\n", "## [Unreleased]\n\n- Again.\n"))
    commit_all("entry")

    assert_equal "0.1.1", bump { |current| current.next(:patch) }.to_s
    assert_includes read("gems/demo/CHANGELOG.md"), "## [0.1.1] - 2026-10-25\n\n- Again.\n"
  end
end
