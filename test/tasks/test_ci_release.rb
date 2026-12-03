# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "yaml"
require_relative "../../tasks/ferro_gems"

# Tests that CI's release job can release every gem: Cutter releases a tag
# only of a gem its packages input lists, and only when every other job of
# the tag's run passed (doc/contributors/design/repository.md, "Versions and
# releases").
class TestCiRelease < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def setup
    @jobs = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).fetch("jobs")
    @release = @jobs.fetch("release")
  end

  # Cutter's tag prefix and v start the gem's tags, so the record command
  # hands tasks/version_files.rb a tag it reads.
  def test_each_gem_is_a_package_with_its_tag_prefix_and_changelog
    listed = @release.fetch("with").fetch("packages").lines.map(&:strip).reject(&:empty?)
    expected = FERRO_GEMS.map { |ferro_gem| "#{ferro_gem.tag_prefix.delete_suffix('v')} #{ferro_gem.dir}/#{ferro_gem.changelog}" }

    assert_equal expected.sort, listed.sort
  end

  # A job left out of needs could still be running when Cutter counts the
  # run's jobs, and Cutter would stop the release.
  def test_the_release_job_needs_every_other_job
    assert_equal (@jobs.keys - ["release"]).sort, @release.fetch("needs").sort
  end

  # Cutter's release job files an issue for a stopped tag, and cannot start
  # in a job that does not grant it.
  def test_the_release_job_may_file_issues
    assert_equal "write", @release.fetch("permissions").fetch("issues")
  end

  # Ferro releases by a pushed tag, so a run for trunk only previews.
  def test_a_run_for_trunk_releases_nothing
    assert_equal false, @release.fetch("with").fetch("release-without-tag")
  end

  def test_cutter_is_pinned_by_commit
    assert_match %r{\Asetdef/Cutter/\.github/workflows/release\.yml@\h{40}\z}, @release.fetch("uses")
  end
end
