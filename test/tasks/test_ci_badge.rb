# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "yaml"

# Tests that the README's CI badge reads the outcome of a trunk commit's
# whole run. The badge is badgen.net's checks badge for one check run, the
# job named CI, which passes only when every other job of the run passed
# or was skipped by its own condition, however many jobs the run has
# (docs/contributors/design/gate.md, "The README's CI badge").
class TestCiBadge < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  BADGE_URL = "https://badgen.net/github/checks/setdef/Ferro/trunk/CI?label=CI"
  RUNS_URL = "https://github.com/setdef/Ferro/actions/workflows/ci.yml?query=branch%3Atrunk"

  def setup
    @jobs = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).fetch("jobs")
    @summary = @jobs.fetch("ci")
  end

  def test_the_readmes_badge_is_badgens_badge_for_the_ci_check_of_trunk_linking_to_trunks_runs
    readme = File.read(File.join(ROOT, "README.md"))

    assert_includes readme, "[![CI](#{BADGE_URL})](#{RUNS_URL})"
    refute_includes readme, "actions/workflows/ci.yml/badge.svg"
  end

  # The badge finds the job by its name, and the job reads the result of
  # every other job, so a job added to the workflow is one it reads. It
  # runs whatever they did, unless someone canceled the run, as Cutter's
  # release job does.
  def test_the_ci_job_needs_every_other_job_and_runs_unless_the_run_was_canceled
    assert_equal "CI", @summary.fetch("name")
    assert_equal (@jobs.keys - ["ci"]).sort, Array(@summary.fetch("needs")).sort
    assert_equal "${{ !cancelled() }}", @summary.fetch("if")
  end

  def test_the_ci_job_passes_when_every_job_passed_or_was_skipped
    output, status = summarize("gate" => "success", "version" => "skipped", "release" => "skipped")

    assert_predicate status, :success?, output
    assert_includes output, %("gate")
  end

  # A job that ends at its timeout-minutes has the result cancelled, which
  # badgen counts as passing.
  def test_the_ci_job_fails_when_any_job_failed_or_was_canceled
    %w[failure cancelled].each do |result|
      output, status = summarize("gate" => "success", "options" => result)

      refute_predicate status, :success?, result
      assert_includes output, %("options")
    end
  end

  # Runs the CI job's step as GitHub would, with bash, given +results+, each
  # job's result by its name.
  private def summarize(results)
    step = @summary.fetch("steps").fetch(0)
    needs = results.transform_values { |result| { "result" => result, "outputs" => {} } }
    assert_equal "${{ toJSON(needs) }}", step.dig("env", "NEEDS")
    Open3.capture2e({ "NEEDS" => JSON.generate(needs) }, "bash", "--noprofile", "--norc", "-e", "-o", "pipefail", "-c", step.fetch("run"))
  end
end
