# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: AGPL-3.0-or-later
#++

require "test_helper"
require "open3"
require "tmpdir"
require "yaml"
require_relative "../../tasks/checked_runs"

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
  # unless the run was cancelled. A pull request's run and the scheduled run
  # still skip it, since Cutter stops with an error on any event but a push
  # or a dispatch, and would turn the run red.
  def test_the_release_job_runs_after_a_failed_job_but_only_for_a_push_or_a_dispatch
    assert_equal "${{ !cancelled() && (github.event_name == 'push' || github.event_name == 'workflow_dispatch') }}",
      @release.fetch("if")
  end

  # A tag's commit passed trunk's run before the tag task accepted it, so
  # the gate and option jobs prove nothing again. They still start, since
  # Cutter counts a skipped job as a failed one, and then do nothing: every
  # gate step is skipped on a tag, and the job takes a Linux runner, so a
  # tag's run holds none of the macOS or Windows slots trunk's runs need. A
  # gate job that builds a platform's precompiled gems takes its own
  # system's runner when the tag has gems to build, and its steps for them
  # run then.
  def test_a_tags_run_does_no_gate_or_option_work
    gate = @jobs.fetch("gate")

    assert_equal "choose_gems", gate.fetch("needs")
    assert_equal "${{ github.ref_type == 'tag' && (!matrix.precompiled || needs.choose_gems.outputs.gems == '') && 'ubuntu-latest' || matrix.os }}",
      gate.fetch("runs-on")
    assert_equal "${{ matrix.precompiled && needs.choose_gems.outputs.gems || '' }}", gate.dig("env", "GEMS")
    gate.fetch("steps").each do |step|
      condition = step.fetch("if", "").to_s
      label = "gate: #{step['name'] || step['uses']} runs on a tag"

      assert(condition.include?("github.ref_type != 'tag'") || condition.start_with?("env.GEMS != ''"), label)
    end

    options = @jobs.fetch("options")
    assert_equal "${{ github.ref_type == 'tag' && 'ubuntu-latest' || matrix.os }}", options.fetch("runs-on")
    options.fetch("steps").each do |step|
      assert_includes step.fetch("if", "").to_s, "github.ref_type != 'tag'", "options: #{step['name'] || step['uses']} runs on a tag"
    end
  end

  # A gate job that builds a platform's precompiled gems stands in for the
  # job of its own that built them, so no platform is built twice, and the
  # gems of each go into the release by the name the package job reads.
  def test_each_platform_s_precompiled_gems_are_built_in_one_job
    gate_platforms = @jobs.fetch("gate").dig("strategy", "matrix", "include").filter_map { |entry| entry["precompiled"] }
    job_platforms = @jobs.fetch("precompiled").dig("strategy", "matrix", "include").map { |entry| entry.fetch("platform") }

    refute_empty gate_platforms
    assert_empty gate_platforms & job_platforms
    assert_equal gate_platforms.uniq, gate_platforms
    assert_equal ["precompiled-${{ matrix.precompiled }}"], @jobs.fetch("gate").fetch("steps").filter_map { |step| step.dig("with", "name") }
    assert_equal %w[choose_gems gate options precompiled], @jobs.fetch("package").fetch("needs").sort
  end

  # The Linux build runs a container, so the gate job that builds Linux
  # gems names the image by digest, and the build step passes it on.
  def test_the_gate_job_that_builds_linux_gems_names_the_image_by_digest
    gate = @jobs.fetch("gate")
    entry = gate.dig("strategy", "matrix", "include").find { |candidate| candidate["precompiled"].to_s.end_with?("-linux-gnu") }
    step = gate.fetch("steps").find { |candidate| candidate.fetch("run", "").include?("manylinux-gem.sh") }

    assert_match(/@sha256:\h{64}\z/, entry.fetch("image"))
    assert_equal "${{ matrix.image }}", step.dig("env", "IMAGE")
    assert_includes step.fetch("run"), '"$IMAGE"'
  end

  # The Actions caches share 10 GB, so each cache is written only where a
  # hit saves more than its size costs (docs/contributors/design/gate.md,
  # "The Actions caches"): mise-action's is off everywhere, and Cargo's
  # output is kept only by the builds a matrix entry marks cargo_cache.
  def test_only_marked_builds_keep_cargos_output_and_no_mise_cache_is_kept
    %w[gate precompiled].each do |name|
      steps = @jobs.fetch(name).fetch("steps")
      cargo = steps.select { |step| step.dig("with", "path") == "tmp/cargo-target" || step.fetch("run", "").include?("FERRO_CARGO_TARGET=") }

      assert_equal 2, cargo.size, name
      cargo.each { |step| assert_includes step.fetch("if"), "matrix.cargo_cache", "#{name}: #{step['name'] || step['uses']}" }
      steps.select { |step| step.fetch("uses", "").start_with?("jdx/mise-action") }.each do |step|
        assert_equal false, step.dig("with", "cache"), "#{name}: #{step['name'] || step['uses']} keeps mise's cache"
      end
    end
  end

  def test_cutter_is_pinned_by_commit
    assert_match %r{\Asetdef/Cutter/\.github/workflows/release\.yml@\h{40}\z}, @release.fetch("uses")
  end

  # The precompiled job builds each gem the choose_gems job lists, and a
  # release tag of a gem not listed builds nothing, so a name that is no
  # gem, or a gem with no smoke script to run against its installed
  # precompiled gem, would fail every run.
  def test_the_precompiled_job_lists_only_gems_it_can_build_and_check
    listed = choose_gems("branch", "trunk", built: FERRO_GEMS.map(&:short_name).join(" ")).split

    refute_empty listed
    listed.each do |short_name|
      ferro_gem = FERRO_GEMS.find { |candidate| candidate.short_name == short_name }

      refute_nil ferro_gem, "the precompiled job lists #{short_name}, which is no gem"
      refute_empty ferro_gem.smoke.to_s, "#{short_name} has no smoke script for its precompiled gem"
    end
  end

  def test_a_tag_of_a_gem_with_a_precompiled_build_builds_that_gem_alone
    assert_equal "url", choose_gems("tag", "ferro-url/v0.11.4")
  end

  def test_a_tag_of_a_gem_with_no_precompiled_build_builds_nothing
    assert_equal "", choose_gems("tag", "ferro-arboard/v0.3.1")
  end

  # A job's runner is fixed before its steps run, so the precompiled job
  # reads the list from a job before it, and takes a Linux runner when the
  # list is empty: a tag of a gem with no precompiled build then holds no
  # macOS or Windows runner, and the job still starts for Cutter to count.
  def test_the_precompiled_job_takes_a_linux_runner_when_it_has_no_gem_to_build
    job = @jobs.fetch("precompiled")

    assert_equal "choose_gems", job.fetch("needs")
    assert_equal "${{ needs.choose_gems.outputs.gems == '' && 'ubuntu-latest' || matrix.runner }}", job.fetch("runs-on")
  end

  # A run on trunk builds the precompiled gems of the listed gems whose
  # builds what changed can affect, which tasks/checked_runs.rb gives as
  # built, in the list's order.
  def test_a_run_on_trunk_builds_the_listed_gems_it_builds
    listed = choose_gems("branch", "trunk", built: FERRO_GEMS.map(&:short_name).join(" ")).split

    assert_equal listed.first(2), choose_gems("branch", "trunk", built: listed.first(2).reverse.join(" ")).split
    assert_equal "", choose_gems("branch", "trunk", built: "")
    assert_equal "", choose_gems("branch", "trunk", built: listed.first.chop)
  end

  # The choose_gems job reads the records of earlier runs from GitHub's
  # API, and only on a run on trunk, so a pull request's and the scheduled
  # run check every gem.
  def test_only_a_run_on_trunk_for_a_push_or_a_dispatch_reads_the_records
    job = @jobs.fetch("choose_gems")
    step = job.fetch("steps").find { |each| each["id"] == "select" }

    assert_equal "read", job.dig("permissions", "actions")
    assert_equal "${{ github.ref == 'refs/heads/trunk' && (github.event_name == 'push' || github.event_name == 'workflow_dispatch') }}",
      step.dig("env", "ON_TRUNK")
    assert_includes step.fetch("run"), "ruby tasks/checked_runs.rb"
    %w[bases checked tested].each { |name| assert_equal "${{ steps.select.outputs.#{name} }}", job.dig("outputs", name) }
  end

  # A run on trunk records the gems it checked last in the package job,
  # which starts only once every gate and precompiled job passed, under the
  # name tasks/checked_runs.rb reads; a pull request's and a tag's runs
  # record nothing.
  def test_a_run_on_trunk_records_the_gems_it_checked_once_its_checks_pass
    steps = @jobs.fetch("package").fetch("steps")
    upload = steps.last

    assert_equal "#{CheckedRuns::PREFIX} ${{ env.CHECKED }}", upload.dig("with", "name")
    assert_equal "github.ref == 'refs/heads/trunk' && env.CHECKED != ''", upload.fetch("if")
    assert_equal "${{ needs.choose_gems.outputs.checked }}", @jobs.dig("package", "env", "CHECKED")
  end

  # A push would cancel a scheduled run waiting in trunk's group, so the
  # scheduled run, which checks every gem, has a group of its own.
  def test_the_scheduled_run_has_a_group_of_its_own
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))

    refute_empty workflow.fetch(true).fetch("schedule")
    assert_includes workflow.dig("concurrency", "group"), "github.event_name == 'schedule' && 'schedule'"
  end

  private def choose_gems(ref_type, ref_name, built: "")
    script = @jobs.fetch("choose_gems").fetch("steps").find { |step| step["id"] == "choose" }.fetch("run")
    Dir.mktmpdir do |dir|
      output = File.join(dir, "output")
      File.write(output, "")
      env = { "REF_TYPE" => ref_type, "REF_NAME" => ref_name, "BUILT" => built, "GITHUB_OUTPUT" => output }
      _, status = Open3.capture2e(env, "bash", "-ec", script)

      assert_predicate status, :success?
      File.read(output)[/\Agems=(.*)$/, 1]
    end
  end
end
