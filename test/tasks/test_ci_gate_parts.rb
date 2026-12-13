# frozen_string_literal: true

require "test_helper"
require "yaml"

# Tests that CI's gate job for Windows and Ruby 4.0 takes the gate in two
# parts, as its options jobs take the option sets, so that neither part
# passes the step's 45 minutes (docs/contributors/design/gate.md, "Parts
# of the gate"), and that no other gate job does.
class TestCiGateParts < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def setup
    @gate = YAML.safe_load_file(File.join(ROOT, ".github/workflows/ci.yml")).dig("jobs", "gate")
    @matrix = @gate.dig("strategy", "matrix")
  end

  # The matrix's include entries cannot split one of its combinations in
  # two, since each entry that matches a combination adds its keys to that
  # one, so the combination is excluded and each part is an entry of its
  # own, which GitHub appends after the excludes (actions/runner,
  # MatrixBuilder.cs).
  def test_only_windows_with_ruby_4_0_takes_the_gate_in_parts_which_between_them_are_whole
    parts = @matrix.fetch("include").select { |entry| entry.key?("part") }

    assert_includes @matrix.fetch("exclude"), { "os" => "windows-latest", "ruby" => "4.0" }
    assert_equal [%w[windows-latest 4.0]], parts.map { |entry| entry.values_at("os", "ruby") }.uniq
    assert_equal Array.new(parts.size) { |index| "#{index}/#{parts.size}" }, parts.map { |entry| entry["part"] }.sort
    assert_operator parts.size, :>=, 2
  end

  # The part reaches the rake task through the same argument on every
  # system, empty where a job takes the whole gate.
  def test_each_gate_step_hands_the_part_to_gate_since
    gate_steps = @gate.fetch("steps").select { |step| step.dig("env", "GATE") }

    assert_equal 2, gate_steps.size
    gate_steps.each do |step|
      assert_equal "${{ format('gate:since[{0},{1}]', needs.choose_gems.outputs.bases, matrix.part) }}", step.dig("env", "GATE")
      assert_equal 45, step.fetch("timeout-minutes")
    end
  end

  def test_each_part_is_named_and_keeps_a_cargo_cache_of_its_own
    assert_includes @gate.fetch("name"), "matrix.part"
    cache = @gate.fetch("steps").find { |step| step.fetch("uses", "").start_with?("Swatinem/rust-cache") }

    assert_includes cache.dig("with", "key"), "matrix.part"
  end
end
