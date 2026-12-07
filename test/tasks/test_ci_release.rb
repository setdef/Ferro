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
# the tag's run passed (docs/contributors/design/repository.md, "Versions and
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

  # GitHub skips a job whose needs include a failed job, and a skipped
  # release job files no issue for a tag that never released. Cutter's own
  # check of the run's jobs stops the release and files it, so the job runs
  # unless the run was cancelled. A pull request's run still skips it, since
  # Cutter stops on that event.
  def test_the_release_job_runs_after_a_failed_job_but_not_for_a_pull_request
    assert_equal "${{ !cancelled() && github.event_name != 'pull_request' }}", @release.fetch("if")
  end

  # A tag's commit passed trunk's run before the tag task accepted it, so
  # the gate and option jobs prove nothing again. They still start, since
  # Cutter counts a skipped job as a failed one, and then do nothing: every
  # step is skipped on a tag, and the job takes a Linux runner, so a tag's
  # run holds none of the macOS or Windows slots trunk's runs need.
  def test_a_tags_run_does_no_gate_or_option_work
    %w[gate options].each do |name|
      job = @jobs.fetch(name)

      assert_equal "${{ github.ref_type == 'tag' && 'ubuntu-latest' || matrix.os }}", job.fetch("runs-on"), name
      job.fetch("steps").each do |step|
        assert_includes step.fetch("if", "").to_s, "github.ref_type != 'tag'", "#{name}: #{step['name'] || step['uses']} runs on a tag"
      end
    end
  end

  def test_cutter_is_pinned_by_commit
    assert_match %r{\Asetdef/Cutter/\.github/workflows/release\.yml@\h{40}\z}, @release.fetch("uses")
  end

  # The precompiled job builds each gem its Choose the gems step lists, and
  # a release tag of a gem not listed builds nothing, so a name that is no
  # gem, or a gem with no smoke script to run against its installed
  # precompiled gem, would fail every run.
  def test_the_precompiled_job_lists_only_gems_it_can_build_and_check
    step = @jobs.fetch("precompiled").fetch("steps").find { |candidate| candidate["name"] == "Choose the gems" }
    listed = step.fetch("run")[/^\s*gems="([^"]*)"$/, 1].split

    refute_empty listed
    listed.each do |short_name|
      ferro_gem = FERRO_GEMS.find { |candidate| candidate.short_name == short_name }

      refute_nil ferro_gem, "the precompiled job lists #{short_name}, which is no gem"
      refute_empty ferro_gem.smoke.to_s, "#{short_name} has no smoke script for its precompiled gem"
    end
  end
end
