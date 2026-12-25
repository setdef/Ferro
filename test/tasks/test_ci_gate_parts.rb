# frozen_string_literal: true

require "test_helper"
require "yaml"
require_relative "../../tasks/ferro_gems"

# Tests that each of CI's gate jobs takes a part of the gate, and that each
# system's jobs on one Ruby take enough parts that none of them passes its
# limits on a runner 1.7 times slower than usual
# (docs/contributors/design/gate.md, "Parts of the gate").
class TestCiGateParts < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # The most units, the repository's checks or one gem, that one part of
  # each system's gate may take, from the times gate.md's "Parts of the
  # gate" gives. A gem added past them fails this test, and the system
  # takes one more part.
  MOST_UNITS = { "ubuntu-latest" => 12, "macos-latest" => 12, "windows-latest" => 8 }.freeze

  def setup
    @gate = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).dig("jobs", "gate")
    @jobs = combinations(@gate.dig("strategy", "matrix"))
  end

  def test_each_system_and_ruby_takes_the_gate_in_parts_which_between_them_are_whole
    @jobs.group_by { |job| job.values_at("os", "ruby") }.each do |(os, ruby), jobs|
      counts = jobs.map { |job| job.fetch("parts") }.uniq

      assert_equal 1, counts.size, "#{os}, Ruby #{ruby}: #{counts.inspect}"
      assert_equal Array.new(counts.first) { |index| index }, jobs.map { |job| job.fetch("part") }.sort, "#{os}, Ruby #{ruby}"
    end
    assert_equal MOST_UNITS.keys.product(%w[4.0 4.1]).sort, @jobs.map { |job| job.values_at("os", "ruby") }.uniq.sort
  end

  def test_no_part_takes_more_units_than_its_system_allows
    units = FERRO_GEMS.size + 1
    @jobs.group_by { |job| job.fetch("os") }.each do |os, jobs|
      parts = jobs.first.fetch("parts")

      assert_operator units.fdiv(parts).ceil, :<=, MOST_UNITS.fetch(os),
        "#{os}'s #{parts} parts take #{units} units: add a part (docs/contributors/design/gate.md, \"Parts of the gate\")"
    end
  end

  def test_each_precompiled_platform_builds_in_one_job
    platforms = @jobs.filter_map { |job| job["precompiled"] }

    assert_equal %w[arm64-darwin x64-mingw-ucrt x86_64-linux-gnu], platforms.sort
  end

  # The part reaches the rake task through the same argument on every
  # system.
  def test_each_gate_step_hands_its_part_to_gate_since
    gate_steps = @gate.fetch("steps").select { |step| step.dig("env", "GATE") }

    assert_equal 2, gate_steps.size
    gate_steps.each do |step|
      assert_equal "${{ format('gate:since[{0},{1}/{2}]', needs.choose_gems.outputs.bases, matrix.part, matrix.parts) }}",
        step.dig("env", "GATE")
      assert_equal 45, step.fetch("timeout-minutes")
    end
  end

  # The Wayland pass on Linux runs the tests of the gems of its part.
  def test_the_wayland_pass_takes_the_gems_of_its_part
    step = @gate.fetch("steps").find { |candidate| candidate.fetch("name", "").include?("Wayland") }

    assert_equal "${{ format('{0}/{1}', matrix.part, matrix.parts) }}", step.dig("env", "PART")
    assert step.fetch("run").start_with?(%(TESTED=$(bundle exec ruby tasks/gate_part.rb "$PART" $TESTED)\n))
  end

  def test_each_part_is_named_and_keeps_a_cargo_cache_of_its_own
    assert_includes @gate.fetch("name"), "matrix.part"
    cache = @gate.fetch("steps").find { |step| step.fetch("uses", "").start_with?("Swatinem/rust-cache") }

    assert_includes cache.dig("with", "key"), "matrix.part"
    assert_includes cache.dig("with", "key"), "matrix.parts"
  end

  # The jobs a matrix makes, as GitHub makes them: every combination of its
  # axes, less each one an exclude entry matches, then each include entry's
  # keys added to every combination whose axes it matches, or a job of its
  # own where it matches none (actions/runner, MatrixBuilder.cs).
  private def combinations(matrix)
    axes = matrix.except("include", "exclude")
    jobs = axes.values.inject([[]]) { |rows, values| rows.product(values).map { |row, value| row + [value] } }
      .map { |row| axes.keys.zip(row).to_h }
    jobs.reject! { |job| matrix.fetch("exclude", []).any? { |entry| entry <= job } }
    matrix.fetch("include", []).each do |entry|
      matching = jobs.select { |job| entry.slice(*axes.keys) <= job }
      matching.empty? ? jobs << entry : matching.each { |job| job.merge!(entry) { |_, mine, _| mine } }
    end
    jobs
  end
end
