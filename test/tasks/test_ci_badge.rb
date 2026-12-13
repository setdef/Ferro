# frozen_string_literal: true

require "test_helper"
require "yaml"

# Tests that the README's CI badge can see every check run of a trunk
# commit. The badge is badgen.net's checks badge, which asks GitHub for one
# page of a commit's check runs, 30 of them, so a failure past the 30th
# would leave the badge passing (docs/contributors/design/gate.md, "The
# README's CI badge").
class TestCiBadge < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  BADGEN_PAGE = 30

  BADGE_URL = "https://badgen.net/github/checks/setdef/Ferro/trunk?label=CI"
  RUNS_URL = "https://github.com/setdef/Ferro/actions/workflows/ci.yml?query=branch%3Atrunk"

  def test_the_readmes_badge_is_badgens_checks_badge_for_trunk_linking_to_trunks_runs
    readme = File.read(File.join(ROOT, "README.md"))

    assert_includes readme, "[![CI](#{BADGE_URL})](#{RUNS_URL})"
    refute_includes readme, "actions/workflows/ci.yml/badge.svg"
  end

  def test_a_trunk_commit_has_no_more_check_runs_than_badgen_reads
    workflow = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml"))

    assert_operator check_runs(workflow), :<=, BADGEN_PAGE
  end

  def test_the_count_follows_each_jobs_matrix
    split = {
      "os" => %w[a b],
      "ruby" => %w[1 2],
      "exclude" => [{ "os" => "a", "ruby" => "1" }],
      "include" => [{ "os" => "a", "ruby" => "1", "part" => 0 }, { "os" => "a", "ruby" => "1", "part" => 1 }],
    }
    workflow = {
      "jobs" => {
        "plain" => {},
        "grid" => { "strategy" => { "matrix" => { "os" => %w[a b], "ruby" => %w[1 2 3] } } },
        "merged" => { "strategy" => { "matrix" => { "os" => %w[a b], "include" => [{ "os" => "a", "extra" => 1 }] } } },
        "added" => { "strategy" => { "matrix" => { "os" => %w[a], "include" => [{ "os" => "y" }, { "os" => "z" }] } } },
        "listed" => { "strategy" => { "matrix" => { "include" => [{ "p" => 1 }, { "p" => 2 }] } } },
        "split" => { "strategy" => { "matrix" => split } },
      },
    }

    assert_equal 1 + 6 + 2 + 3 + 2 + 5, check_runs(workflow)
  end

  # Each job is one check run for each combination its matrix makes. A job
  # that calls a reusable workflow counts as one, the one job Cutter's
  # release workflow has.
  private def check_runs(workflow)
    workflow.fetch("jobs").each_value.sum { |job| combinations(job.dig("strategy", "matrix") || {}) }
  end

  # GitHub leaves out each combination an exclude entry matches, then adds
  # an include entry's keys to each combination whose values for the
  # matrix's own axes it matches, and makes a combination of its own when
  # it matches none (actions/runner, MatrixBuilder.cs).
  private def combinations(matrix)
    axes = matrix.except("include", "exclude")
    product = axes.values.inject([[]]) { |rows, values| rows.product(values).map { |row, value| row + [value] } }
    product = [] if axes.empty?
    product.reject! { |row| matrix.fetch("exclude", []).any? { |entry| matches?(entry, axes.keys.zip(row).to_h) } }
    own = matrix.fetch("include", []).count { |entry| product.none? { |row| matches?(entry.slice(*axes.keys), axes.keys.zip(row).to_h) } }
    [product.size + own, 1].max
  end

  # Whether every key of +entry+ has +row+'s value.
  private def matches?(entry, row)
    entry.all? { |key, value| row[key] == value }
  end
end
