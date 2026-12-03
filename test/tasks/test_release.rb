# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/release"

# Tests the release task's checks and commands in a throwaway repository.
# A recorder stands in for the commands, so nothing is built, tagged, or
# pushed.
class TestRelease < Minitest::Test
  # An annotated tag needs a tagger; a CI runner has no git identity.
  IDENTITY = { "GIT_COMMITTER_NAME" => "Test", "GIT_COMMITTER_EMAIL" => "test@example.com" }.freeze

  def setup
    @root = Dir.mktmpdir("release")
    write("gems/demo/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n\n## [0.1.0] - 2026-10-24\n\n- First.\n")
    git("init", "--quiet", "--initial-branch", "trunk")
    git("add", ".")
    git("-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "--quiet", "--message", "init")
    @ran = []
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  private def write(path, content)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.write(File.join(@root, path), content)
  end

  private def git(*, chdir: @root)
    system("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *, chdir:, exception: true,
      out: File::NULL, err: File::NULL)
  end

  private def output(*)
    IO.popen(["git", *, chdir: @root], err: File::NULL, &:read)
  end

  # A release whose commands only record themselves, and succeed unless
  # +succeed+ is false or names the command's second word.
  private def release(version: "0.1.0", succeed: true)
    runner = lambda do |command, chdir:|
      @ran << [command, chdir]
      succeed == true || (succeed && succeed != command[1])
    end
    Release.new(root: @root, name: "ferro-demo", dir: "gems/demo", version:, scope: "demo", runner:)
  end

  def test_the_tag_names_the_gem
    assert_equal "ferro-demo/v0.1.0", release.tag
  end

  def test_a_ready_repository_runs_build_push_tag_and_publish_in_order
    release.run!

    assert_equal [
      ["gem", "build", "ferro-demo.gemspec", "--output", File.join(@root, "pkg/ferro-demo-0.1.0.gem")],
      %w[git push origin trunk],
      ["git", "tag", "--annotate", "ferro-demo/v0.1.0", "--message", "ferro-demo 0.1.0"],
      ["git", "push", "origin", "ferro-demo/v0.1.0"],
      ["gem", "push", File.join(@root, "pkg/ferro-demo-0.1.0.gem")],
    ], @ran.map(&:first)
    assert_equal File.join(@root, "gems/demo"), @ran.first.last
  end

  def test_a_failing_command_stops_the_release
    error = assert_raises(Release::Failure) { release(succeed: false).run! }

    assert_includes error.message, "gem build"
    assert_equal 1, @ran.size
  end

  # Pushing trunk runs the gate. Were the tag made first, a push the gate
  # refused would leave it behind, and the next try would stop at "already
  # exists".
  def test_a_branch_push_that_is_refused_leaves_no_tag
    error = assert_raises(Release::Failure) { release(succeed: "push").run! }

    assert_equal "git push origin trunk failed", error.message
    assert_equal [%w[gem build], %w[git push]], @ran.map { |command, _| command.first(2) }
  end

  def test_another_branch_is_refused
    git("switch", "--quiet", "--create", "topic")

    error = assert_raises(Release::Failure) { release.run! }

    assert_equal "release from trunk, not topic", error.message
    assert_empty @ran
  end

  def test_a_dirty_tree_is_refused
    write("gems/demo/stray.rb", "")

    error = assert_raises(Release::Failure) { release.run! }

    assert_equal "commit or stash your changes first", error.message
  end

  def test_an_existing_tag_is_refused
    git("tag", "ferro-demo/v0.1.0")

    error = assert_raises(Release::Failure) { release.run! }

    assert_equal "ferro-demo/v0.1.0 already exists", error.message
  end

  def test_a_version_without_a_changelog_section_is_refused
    error = assert_raises(Release::Failure) { release(version: "0.2.0").run! }

    assert_equal "gems/demo/CHANGELOG.md has no section for 0.2.0", error.message
  end

  # The tag-only path runs real git against a bare origin.
  private def with_origin
    @origin = Dir.mktmpdir("origin")
    git("init", "--quiet", "--bare", chdir: @origin)
    git("remote", "add", "origin", @origin)
    git("push", "--quiet", "origin", "trunk")
    yield
  ensure
    FileUtils.remove_entry(@origin)
  end

  private def tagging_release(version: "0.1.0")
    runner = lambda do |command, chdir:|
      @ran << command
      system(IDENTITY, *command, chdir:, out: File::NULL, err: File::NULL)
    end
    Release.new(root: @root, name: "ferro-demo", dir: "gems/demo", version:, scope: "demo", runner:)
  end

  private def commit_release(version = "0.1.0")
    write("gems/demo/VERSION", version)
    git("add", ".")
    git("commit", "--quiet", "--message", "chore(demo): release #{version}")
    output("rev-parse", "HEAD").strip
  end

  def test_the_tag_goes_on_the_release_commit_and_only_the_tag_is_pushed
    with_origin do
      release_commit = commit_release
      write("gems/demo/notes.md", "after the release\n")
      git("add", ".")
      git("commit", "--quiet", "--message", "docs: a later commit")
      git("push", "--quiet", "origin", "trunk")
      trunk = output("rev-parse", "HEAD").strip

      tagging_release.tag!

      assert_equal [
        ["git", "tag", "--annotate", "ferro-demo/v0.1.0", release_commit, "--message", "ferro-demo 0.1.0"],
        ["git", "push", "origin", "refs/tags/ferro-demo/v0.1.0"],
      ], @ran
      assert_equal release_commit, IO.popen(["git", "rev-parse", "ferro-demo/v0.1.0^{commit}", chdir: @origin], &:read).strip
      assert_equal trunk, IO.popen(["git", "rev-parse", "trunk", chdir: @origin], &:read).strip
    end
  end

  # A worktree's branch only names its unpushed commits (AGENTS.md,
  # Committing), so a worktree at origin's trunk may tag, whatever its
  # branch is called, and the release commit is found from its HEAD.
  def test_a_worktree_branch_at_origins_trunk_may_tag
    with_origin do
      git("switch", "--quiet", "--create", "worktree-agent")
      release_commit = commit_release
      git("push", "--quiet", "origin", "HEAD:trunk")

      tagging_release.tag!

      assert_equal ["git", "tag", "--annotate", "ferro-demo/v0.1.0", release_commit, "--message", "ferro-demo 0.1.0"],
        @ran.first
      assert_equal release_commit, IO.popen(["git", "rev-parse", "ferro-demo/v0.1.0^{commit}", chdir: @origin], &:read).strip
    end
  end

  def test_a_worktree_branch_behind_origins_trunk_may_not_tag
    with_origin do
      git("switch", "--quiet", "--create", "worktree-agent")
      commit_release

      error = assert_raises(Release::Failure) { tagging_release.tag! }

      assert_equal "trunk differs from origin's; pull or push it first", error.message
      assert_empty @ran
    end
  end

  def test_tagging_refuses_a_trunk_out_of_step_with_origin
    with_origin do
      commit_release

      error = assert_raises(Release::Failure) { tagging_release.tag! }

      assert_equal "trunk differs from origin's; pull or push it first", error.message
      assert_empty @ran
    end
  end

  def test_tagging_refuses_a_tag_origin_already_has
    with_origin do
      commit_release
      git("push", "--quiet", "origin", "trunk")
      git("push", "--quiet", "origin", "HEAD:refs/tags/ferro-demo/v0.1.0")

      error = assert_raises(Release::Failure) { tagging_release.tag! }

      assert_equal "origin already has ferro-demo/v0.1.0", error.message
    end
  end

  def test_tagging_refuses_without_a_release_commit
    with_origin do
      error = assert_raises(Release::Failure) { tagging_release.tag! }

      assert_includes error.message, %(trunk has no commit "chore(demo): release 0.1.0")
      assert_empty @ran
    end
  end

  def test_tagging_checks_what_a_full_release_checks
    with_origin do
      commit_release
      git("push", "--quiet", "origin", "trunk")
      write("gems/demo/stray.rb", "")

      assert_equal "commit or stash your changes first", assert_raises(Release::Failure) { tagging_release.tag! }.message
      FileUtils.rm(File.join(@root, "gems/demo/stray.rb"))
      assert_equal "gems/demo/CHANGELOG.md has no section for 0.2.0",
        assert_raises(Release::Failure) { tagging_release(version: "0.2.0").tag! }.message
    end
  end

  # A fix with its CHANGELOG entry, on top of a released 0.1.0 whose tag
  # origin has.
  private def commit_fix
    git("tag", "--annotate", "ferro-demo/v0.1.0", "--message", "ferro-demo 0.1.0")
    write("gems/demo/CHANGELOG.md", "# Changelog\n\n## [Unreleased]\n\n### Fixed\n\n- A fix.\n\n" \
      "## [0.1.0] - 2026-10-24\n\n- First.\n")
    git("add", ".")
    git("commit", "--quiet", "--message", "fix(demo): a fix")
    output("rev-parse", "HEAD").strip
  end

  private def later_commit
    write("gems/demo/notes.md", "after the fix\n")
    git("add", ".")
    git("commit", "--quiet", "--message", "docs: a later commit")
  end

  # The tag goes on the commit given, wherever trunk is, and the commit
  # needs no subject of its own: Cutter records the release afterwards.
  def test_a_trunk_commit_is_tagged_for_cutter_and_only_the_tag_is_pushed
    with_origin do
      fix = commit_fix
      later_commit
      git("push", "--quiet", "origin", "trunk", "refs/tags/ferro-demo/v0.1.0")
      trunk = output("rev-parse", "HEAD").strip

      tagging_release(version: "0.1.1").tag_commit!(fix[0, 10])

      assert_equal [
        ["git", "tag", "--annotate", "ferro-demo/v0.1.1", fix, "--message", "ferro-demo 0.1.1"],
        ["git", "push", "origin", "refs/tags/ferro-demo/v0.1.1"],
      ], @ran
      assert_equal fix, IO.popen(["git", "rev-parse", "ferro-demo/v0.1.1^{commit}", chdir: @origin], &:read).strip
      assert_equal trunk, IO.popen(["git", "rev-parse", "trunk", chdir: @origin], &:read).strip
    end
  end

  def test_tagging_for_cutter_refuses_a_version_cutter_does_not_release
    error = assert_raises(Release::Failure) { tagging_release(version: "0.2.0-beta.1").tag_commit!("HEAD") }

    assert_equal "Cutter releases a version of three numbers, such as 0.2.0, not 0.2.0-beta.1", error.message
    assert_empty @ran
  end

  def test_tagging_for_cutter_refuses_a_commit_origins_trunk_lacks
    with_origin do
      fix = commit_fix

      error = assert_raises(Release::Failure) { tagging_release(version: "0.1.1").tag_commit!(fix) }

      assert_equal "#{fix} is not on origin's trunk, where Cutter releases from", error.message
      assert_empty @ran
    end
  end

  def test_tagging_for_cutter_refuses_a_name_of_no_commit
    with_origin do
      error = assert_raises(Release::Failure) { tagging_release(version: "0.1.1").tag_commit!("no-such-commit") }

      assert_equal "no-such-commit names no commit here; fetch it first", error.message
    end
  end

  # A tag origin has counts though this clone lacks it, since the tag task
  # fetches origin's tags first.
  def test_tagging_for_cutter_refuses_a_version_below_a_tag_of_the_gem_here_or_on_origin
    with_origin do
      fix = commit_fix
      git("tag", "--annotate", "ferro-demo/v0.2.0", "--message", "ferro-demo 0.2.0")
      git("push", "--quiet", "origin", "trunk", "refs/tags/ferro-demo/v0.2.0")
      git("tag", "--delete", "ferro-demo/v0.2.0")

      error = assert_raises(Release::Failure) { tagging_release(version: "0.1.1").tag_commit!(fix) }

      assert_equal "ferro-demo has a tag of 0.2.0, so 0.1.1 cannot follow it", error.message
      assert_empty @ran
    end
  end

  def test_tagging_for_cutter_refuses_a_tag_origin_already_has
    with_origin do
      fix = commit_fix
      git("tag", "--annotate", "ferro-demo/v0.1.1", "--message", "ferro-demo 0.1.1")
      git("push", "--quiet", "origin", "trunk", "refs/tags/ferro-demo/v0.1.1")

      error = assert_raises(Release::Failure) { tagging_release(version: "0.1.1").tag_commit!(fix) }

      assert_equal "origin already has ferro-demo/v0.1.1", error.message
    end
  end

  # Cutter stops at a commit whose CHANGELOG lists nothing new, and the
  # tag would use the version up.
  def test_tagging_for_cutter_refuses_a_commit_whose_changelog_lists_nothing
    with_origin do
      first = output("rev-parse", "HEAD").strip
      commit_fix
      git("push", "--quiet", "origin", "trunk")

      error = assert_raises(Release::Failure) { tagging_release(version: "0.1.1").tag_commit!(first) }

      assert_equal "gems/demo/CHANGELOG.md at #{first[0, 7]} lists nothing under Unreleased, and Cutter releases only " \
        "what it lists", error.message
      assert_empty @ran
    end
  end

  def test_a_semver_version_names_the_tag_as_written_and_the_package_as_rubygems_stores_it
    release = release(version: "1.0.0-beta.1")

    assert_equal "ferro-demo/v1.0.0-beta.1", release.tag
    assert_equal File.join(@root, "pkg/ferro-demo-1.0.0.pre.beta.1.gem"), release.package
    assert_equal "chore(demo): release 1.0.0-beta.1", release.release_subject
  end

  def test_a_dotted_version_keeps_its_dotted_tag_and_package
    release = release(version: "0.1.0.pre.4")

    assert_equal "ferro-demo/v0.1.0.pre.4", release.tag
    assert_equal File.join(@root, "pkg/ferro-demo-0.1.0.pre.4.gem"), release.package
  end

  # Pushing a tagged version: the tag is on a bare origin, the working tree
  # has moved on, and only the build and the push go through the runner.
  private def pushing_release(version: "0.1.0-pre.1", published: [], build: true, push: true, package_version: nil, stamp: nil)
    runner = lambda do |command, chdir:|
      @ran << [command, chdir]
      case command.first(2)
      when %w[gem build]
        if build
          output = command[command.index("--output") + 1]
          FileUtils.mkdir_p(File.dirname(output))
          write_package(output, package_version || File.read(File.join(chdir, "VERSION")))
        end
        build
      else
        push
      end
    end
    @asked = []
    lookup = lambda do |name|
      @asked << name
      published
    end
    Release.new(root: @root, name: "ferro-demo", dir: "gems/demo", version:, scope: "demo", runner:, published_versions: lookup,
      stamp:)
  end

  # A real package, so the release reads its version back as RubyGems does.
  private def write_package(output, semver)
    spec = Gem::Specification.new do |s|
      s.name = "ferro-demo"
      s.version = GemVersion.parse(semver).rubygems
      s.summary = "demo"
      s.authors = ["Demo"]
    end
    Gem::DefaultUserInteraction.use_ui(Gem::SilentUI.new) do
      Dir.chdir(File.dirname(output)) { Gem::Package.build(spec, true, false, output) }
    end
  end

  private def tag_release(version)
    commit_release(version)
    git("tag", "--annotate", "ferro-demo/v#{version}", "--message", "ferro-demo #{version}")
    git("push", "--quiet", "origin", "trunk", "refs/tags/ferro-demo/v#{version}")
  end

  def test_push_builds_the_tag_from_a_clean_checkout_and_pushes_the_package
    with_origin do
      tag_release("0.1.0-pre.1")
      write("gems/demo/VERSION", "moved on, dirty")
      package = File.join(@root, "pkg/ferro-demo-0.1.0.pre.pre.1.gem")

      pushing_release.push!
      built_in = @ran.first.last

      assert_equal ["gem", "build", "ferro-demo.gemspec", "--output", package], @ran.first.first
      refute_equal File.join(@root, "gems/demo"), built_in
      assert_equal [["gem", "push", package], @root], @ran.last
      assert_equal ["ferro-demo"], @asked
      assert_equal "moved on, dirty", File.read(File.join(@root, "gems/demo/VERSION"))
    end
  end

  def test_push_builds_what_the_tag_holds_and_removes_its_checkout
    with_origin do
      tag_release("0.1.0-pre.1")
      write("gems/demo/VERSION", "moved on")
      git("commit", "--quiet", "--all", "--message", "later")

      pushing_release.push!

      assert_equal Gem::Version.new("0.1.0.pre.pre.1"), Gem::Package.new(File.join(@root, "pkg/ferro-demo-0.1.0.pre.pre.1.gem")).spec.version
      assert_empty Dir.glob(File.join(@root, "tmp/push/*"))
      refute_includes output("worktree", "list"), "tmp/push"
    end
  end

  def test_push_refuses_a_tag_origin_does_not_have
    with_origin do
      commit_release("0.1.0-pre.1")
      git("tag", "ferro-demo/v0.1.0-pre.1")

      error = assert_raises(Release::Failure) { pushing_release.push! }

      assert_equal "origin does not have ferro-demo/v0.1.0-pre.1; tag it with rake release:demo:tag first", error.message
      assert_empty @ran
      assert_empty @asked
    end
  end

  def test_push_refuses_a_version_rubygems_already_has
    with_origin do
      tag_release("0.1.0-pre.1")

      error = assert_raises(Release::Failure) { pushing_release(published: %w[0.1.0.pre.pre.1 0.1.0.pre.4]).push! }

      assert_equal "RubyGems.org already has ferro-demo 0.1.0.pre.pre.1", error.message
      assert_empty @ran
    end
  end

  def test_push_goes_ahead_when_rubygems_has_only_other_versions
    with_origin do
      tag_release("1.0.0-beta.1")

      pushing_release(version: "1.0.0-beta.1", published: %w[0.1.0.pre.4 1.0.0.pre.beta.2]).push!

      assert_equal 2, @ran.size
      assert_equal ["gem", "push", File.join(@root, "pkg/ferro-demo-1.0.0.pre.beta.1.gem")], @ran.last.first
    end
  end

  def test_push_stops_when_the_build_fails
    with_origin do
      tag_release("0.1.0-pre.1")

      assert_includes assert_raises(Release::Failure) { pushing_release(push: false, build: false).push! }.message, "gem build"
      assert_equal 1, @ran.size
      assert_empty Dir.glob(File.join(@root, "tmp/push/*"))
    end
  end

  def test_push_refuses_a_build_that_writes_no_package
    with_origin do
      tag_release("0.1.0-pre.1")
      package = File.join(@root, "pkg/ferro-demo-0.1.0.pre.pre.1.gem")
      FileUtils.mkdir_p(File.dirname(package))
      File.write(package, "a stale package")
      silent = -> (command, chdir:) { @ran << [command, chdir]; true }
      release = Release.new(root: @root, name: "ferro-demo", dir: "gems/demo", version: "0.1.0-pre.1", scope: "demo", runner: silent, published_versions: -> (_) { [] })

      error = assert_raises(Release::Failure) { release.push! }

      assert_equal "gem build made no #{package}", error.message
      assert_equal 1, @ran.size
      refute_includes @ran.map { |command, _| command.first(2) }, %w[gem push]
    end
  end

  def test_push_refuses_a_package_of_the_wrong_version
    with_origin do
      tag_release("0.1.0-pre.1")

      error = assert_raises(Release::Failure) { pushing_release(package_version: "0.1.0-pre.2").push! }

      assert_includes error.message, "holds version 0.1.0.pre.pre.2, not 0.1.0.pre.pre.1"
      assert_equal 1, @ran.size
      assert_empty Dir.glob(File.join(@root, "tmp/push/*"))
    end
  end

  def test_push_replaces_the_checkout_a_killed_run_left_behind
    with_origin do
      tag_release("0.1.0-pre.1")
      leftover = File.join(@root, "tmp/push/ferro-demo-0.1.0-pre.1")
      git("worktree", "add", "--quiet", "--detach", leftover, "HEAD")
      File.write(File.join(leftover, "stale"), "")

      pushing_release.push!

      assert_equal 2, @ran.size
      assert_empty Dir.glob(File.join(@root, "tmp/push/*"))
    end
  end

  def test_push_stops_when_the_push_fails
    with_origin do
      tag_release("0.1.0-pre.1")

      assert_includes assert_raises(Release::Failure) { pushing_release(push: false).push! }.message, "gem push"
    end
  end

  # Cutter raises the version after it releases, so the tag's own files
  # name the release before it; the stamp writes the tag's version into the
  # checkout before the build, as the tag's CI run did.
  def test_push_writes_the_tags_version_into_its_checkout_before_it_builds
    with_origin do
      commit_release("0.1.0")
      git("tag", "--annotate", "ferro-demo/v0.1.1", "--message", "ferro-demo 0.1.1")
      git("push", "--quiet", "origin", "trunk", "refs/tags/ferro-demo/v0.1.1")
      stamped = []
      stamp = lambda do |checkout|
        stamped << @ran.size
        File.write(File.join(checkout, "gems/demo/VERSION"), "0.1.1")
      end

      pushing_release(version: "0.1.1", stamp:).push!

      assert_equal [0], stamped
      assert_equal Gem::Version.new("0.1.1"), Gem::Package.new(File.join(@root, "pkg/ferro-demo-0.1.1.gem")).spec.version
    end
  end

  def test_push_needs_no_clean_tree_or_trunk
    with_origin do
      tag_release("0.1.0-pre.1")
      git("switch", "--quiet", "--create", "topic")
      write("gems/demo/stray.rb", "")

      pushing_release.push!

      assert_equal 2, @ran.size
    end
  end

  # The default lookup is the only code that would touch the network, so
  # these hand it a stand-in for Net::HTTP that answers from a script.
  Network = Struct.new(:response, :asked) do
    def get_response(uri)
      asked << uri.to_s
      response
    end
  end

  private def answering(response)
    network = Network.new(response, [])
    yield network
  end

  private def http_response(klass, code, body)
    klass.new("1.1", code, "").tap do |response|
      response.instance_variable_set(:@read, true)
      response.instance_variable_set(:@body, body)
    end
  end

  def test_the_default_lookup_reads_the_numbers_rubygems_lists
    answering(http_response(Net::HTTPOK, "200", %([{"number":"0.1.0.pre.4"},{"number":"1.0.0.pre.beta.1"}]))) do |network|
      assert_equal %w[0.1.0.pre.4 1.0.0.pre.beta.1], Release::PUBLISHED_VERSIONS.call("ferro-demo", network)
      assert_equal ["https://rubygems.org/api/v1/versions/ferro-demo.json"], network.asked
    end
  end

  def test_the_default_lookup_finds_nothing_for_a_gem_rubygems_has_never_seen
    answering(http_response(Net::HTTPNotFound, "404", "This rubygem could not be found.")) do |network|
      assert_empty Release::PUBLISHED_VERSIONS.call("ferro-demo", network)
    end
  end

  def test_the_default_lookup_fails_on_any_other_answer
    answering(http_response(Net::HTTPServiceUnavailable, "503", "")) do |network|
      error = assert_raises(Release::Failure) { Release::PUBLISHED_VERSIONS.call("ferro-demo", network) }

      assert_equal "RubyGems.org answered 503 when asked for ferro-demo's versions", error.message
    end
  end
end
