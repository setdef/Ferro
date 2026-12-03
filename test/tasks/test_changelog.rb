# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "fileutils"
require "tmpdir"
require_relative "../../tasks/changelog"

# Tests how a gem's CHANGELOG.md is read: whether a release has an entry to
# publish, and whether a version has its section.
class TestChangelog < Minitest::Test
  HEAD = "# Changelog\n\nReleases are tagged `ferro-demo/vX.Y.Z`.\n\n"

  def setup
    @dir = Dir.mktmpdir("changelog")
    @path = File.join(@dir, "CHANGELOG.md")
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  def test_entries_finds_a_bullet_under_unreleased_only
    File.write(@path, "#{HEAD}## [Unreleased]\n\n### Added\n\n## [0.1.0] - 2026-10-01\n\n- First.\n")
    changelog = Changelog.new(@path)

    refute_predicate changelog, :entries?

    File.write(@path, "#{HEAD}## [Unreleased]\n\n- Second.\n\n## [0.1.0] - 2026-10-01\n\n- First.\n")

    assert_predicate changelog, :entries?
  end

  def test_entries_reads_the_text_it_is_given_in_place_of_the_file
    File.write(@path, "#{HEAD}## [Unreleased]\n\n- Second.\n")

    refute Changelog.new(@path).entries?("#{HEAD}## [Unreleased]\n\n### Added\n")
  end

  def test_a_changelog_without_an_unreleased_section_is_refused
    File.write(@path, "#{HEAD}## [0.1.0] - 2026-10-01\n\n- First.\n")

    error = assert_raises(Changelog::Failure) { Changelog.new(@path).entries? }

    assert_includes error.message, "no ## [Unreleased] section"
  end

  def test_released_finds_a_versions_section
    File.write(@path, "#{HEAD}## [Unreleased]\n\n## [0.1.0.pre.2] - 2026-10-25\n\n- A thing.\n")
    changelog = Changelog.new(@path)

    assert changelog.released?("0.1.0.pre.2")
    refute changelog.released?("0.1.0")
  end
end
