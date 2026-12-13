# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"
require_relative "../../tasks/ferro_gems"

# Tests that no gem's CHANGELOG.md links a release tag that does not exist,
# so a reader of the installed gem never follows a dead link. A release that
# was never tagged links its release commit instead (CONTRIBUTING.md,
# "Writing things down", keeps its dated section as it is, so the link
# definition at the end of the file is what changes).
#
# A release is tagged after its commit's CI run completes, so for a while the
# newest release's tag is still to come, and its links, the heading's and the
# Unreleased comparison's, point to a tag the clone does not have yet. Only the
# newest release is let off. A later release moves it to an older line, and a
# tag that never came is then a dead link this test reports.
class TestChangelogLinks < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # A link definition's target: the release page of a tag, or the comparison
  # of a tag with HEAD. Captures the tag. A comparison from a release commit
  # points to a commit, not a tag, and is left alone.
  TAG_LINK = %r{\A\[[^\]]+\]:\s*https://github\.com/setdef/Ferro/(?:releases/tag/|compare/)(?![0-9a-f]{40}(?:\.|\s))(\S+?)(?:\.\.\.\S*)?\s*\z}

  # The tags a CHANGELOG's link definitions point to that are not in +tags+,
  # except the newest release's, which may still be waiting to be pushed. The
  # newest release is the first versioned definition, and it points to no tag
  # when it links its release commit.
  def self.dead_tags(changelog, tags)
    named = changelog.lines.filter_map { |line| line[TAG_LINK, 1] }
    (named - tags - [newest_release_tag(changelog)]).uniq
  end

  def self.newest_release_tag(changelog)
    changelog.lines.grep(/\A\[\d[^\]]*\]:/).first&.[](TAG_LINK, 1)
  end

  # One git call for every gem's test, so a hook run that starts everything at
  # once asks git once, not once per gem.
  def self.clone_tags
    @clone_tags ||= tags_in(ROOT)
  end

  # The tags of the repository at +root+. It raises when git cannot answer, so
  # that a run which could not list the tags says why, and is never taken for
  # a clone that has none.
  def self.tags_in(root)
    output, error, status = Open3.capture3("git", "tag", "--list", chdir: root)
    raise "git tag --list in #{root} failed (#{status.exitstatus}): #{error.strip}" unless status.success?

    output.split
  end

  # Whether a run with no tags is an error, not a skip: the pre-push hook's
  # (it fetches the tags before the tests, tasks/setup.rb) and CI's (its
  # checkout fetches them). A skip there would hide the check again.
  def self.tags_required?(env)
    env["CI"] == "true" || !env["FERRO_PRE_PUSH"].to_s.empty?
  end

  FERRO_GEMS.each do |ferro_gem|
    define_method("test_#{ferro_gem.short_name.tr('-', '_')}_changelog_links_only_tags_that_exist") do
      tags = self.class.clone_tags
      if tags.empty?
        flunk "this run has no tags to check the CHANGELOG links against, and the pre-push hook and CI have them" if self.class.tags_required?(ENV)
        skip "this clone has no tags to check the CHANGELOG links against"
      end

      changelog = File.read(File.join(ROOT, ferro_gem.dir, ferro_gem.changelog))

      assert_empty self.class.dead_tags(changelog, tags),
        "#{ferro_gem.dir}/#{ferro_gem.changelog} links tags that do not exist; a release that was never " \
          "tagged links its release commit (https://github.com/setdef/Ferro/commit/<sha>) in its link definition"
    end
  end

  UNRELEASED = "[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-demo/v0.2.0...HEAD\n"
  SECOND = "[0.2.0]: https://github.com/setdef/Ferro/releases/tag/ferro-demo/v0.2.0\n"
  FIRST = "[0.1.0]: https://github.com/setdef/Ferro/releases/tag/ferro-demo/v0.1.0\n"

  def test_a_link_to_a_tag_the_clone_has_is_alive
    assert_empty self.class.dead_tags("#{UNRELEASED}#{SECOND}#{FIRST}", %w[ferro-demo/v0.1.0 ferro-demo/v0.2.0])
  end

  def test_a_link_to_an_older_tag_the_clone_lacks_is_dead
    assert_equal ["ferro-demo/v0.1.0"], self.class.dead_tags("#{UNRELEASED}#{SECOND}#{FIRST}", %w[ferro-demo/v0.2.0])
  end

  def test_a_release_commit_link_names_no_tag
    commit = "[0.1.0]: https://github.com/setdef/Ferro/commit/#{'a' * 40}\n"

    assert_empty self.class.dead_tags("#{UNRELEASED}#{SECOND}#{commit}", %w[ferro-demo/v0.2.0])
  end

  # The release commit is pushed, then its CI run completes, then the tag.
  # Until then the newest release and the comparison from it name a tag the
  # clone does not have, and the test stays green.
  def test_the_newest_release_may_wait_for_its_tag
    assert_empty self.class.dead_tags("#{UNRELEASED}#{SECOND}#{FIRST}", %w[ferro-demo/v0.1.0])
  end

  # A release made after it that left it untagged turns it dead, as the
  # newest release is now the later one.
  def test_a_release_that_stayed_untagged_is_dead_once_a_later_release_exists
    third = "[Unreleased]: https://github.com/setdef/Ferro/compare/ferro-demo/v0.3.0...HEAD\n" \
      "[0.3.0]: https://github.com/setdef/Ferro/releases/tag/ferro-demo/v0.3.0\n"

    assert_equal ["ferro-demo/v0.2.0"], self.class.dead_tags("#{third}#{SECOND}#{FIRST}", %w[ferro-demo/v0.1.0])
  end

  # A release that stayed untagged links its commit, and Unreleased compares
  # from that commit, so the newest release has no tag to wait for, and the
  # older release before it is held to its tag.
  def test_the_newest_release_linked_by_commit_lets_no_older_tag_off
    sha = "b" * 40
    changelog = "[Unreleased]: https://github.com/setdef/Ferro/compare/#{sha}...HEAD\n" \
      "[0.2.0]: https://github.com/setdef/Ferro/commit/#{sha}\n#{FIRST}"

    assert_equal ["ferro-demo/v0.1.0"], self.class.dead_tags(changelog, [])
  end

  def test_a_run_under_the_hook_or_ci_needs_tags_and_a_clone_need_not_have_them
    assert self.class.tags_required?({ "FERRO_PRE_PUSH" => "1" })
    assert self.class.tags_required?({ "CI" => "true" })
    refute self.class.tags_required?({})
    refute self.class.tags_required?({ "CI" => "false", "FERRO_PRE_PUSH" => "" })
  end

  def test_tags_in_lists_the_tags_of_a_repository
    Dir.mktmpdir("tags") do |dir|
      git(dir, "init", "--quiet")
      git(dir, "-c", "user.name=t", "-c", "user.email=t@example.com", "commit", "--quiet", "--allow-empty", "--message", "m")
      git(dir, "tag", "ferro-demo/v0.1.0")

      assert_equal %w[ferro-demo/v0.1.0], self.class.tags_in(dir)
    end
  end

  def test_a_repository_with_no_tags_lists_none
    Dir.mktmpdir("tags") do |dir|
      git(dir, "init", "--quiet")

      assert_empty self.class.tags_in(dir)
    end
  end

  # A git that fails is not a clone with no tags. Taking it for one lets a run
  # that could not look pass or fail by chance.
  def test_tags_in_raises_with_gits_message_when_git_fails
    Dir.mktmpdir("tags") do |dir|
      File.write(File.join(dir, ".git"), "gitdir: #{File.join(dir, 'missing')}\n")

      _, gits_message, status = Open3.capture3("git", "tag", "--list", chdir: dir)
      refute status.success?
      refute_empty gits_message.strip

      error = assert_raises(RuntimeError) { self.class.tags_in(dir) }

      assert_includes error.message, "git tag --list in #{dir} failed (128)"
      assert_includes error.message, gits_message.strip
    end
  end

  def test_tags_in_raises_when_git_cannot_start_in_the_folder
    assert_raises(SystemCallError) { self.class.tags_in(File.join(ROOT, "no", "such", "folder")) }
  end

  def test_a_changelog_with_no_release_has_nothing_to_link
    assert_empty self.class.dead_tags("[Unreleased]: https://github.com/setdef/Ferro/commits/trunk/gems/demo\n", %w[x])
  end

  private def git(dir, *)
    _, error, status = Open3.capture3("git", *, chdir: dir)
    assert status.success?, error
  end
end
