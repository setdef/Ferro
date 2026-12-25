# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require_relative "../../tasks/gate_part"

# Tests how one of CI's gate jobs finds its part of the gate
# (docs/contributors/design/gate.md, "Parts of the gate").
class TestGatePart < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  FakeGem = Data.define(:short_name)

  GEMS = %w[a b c d e].map { |name| FakeGem.new(name) }

  def test_the_parts_deal_the_repository_and_then_each_gem_in_turn
    parts = %w[0/3 1/3 2/3].map { |text| GatePart.new(text, gems: GEMS) }

    assert_equal [%w[c], %w[a d], %w[b e]], parts.map { |part| part.gems.map(&:short_name) }
    assert_equal [true, false, false], parts.map(&:repository?)
  end

  def test_no_part_is_the_whole_gate
    whole = GatePart.new("", gems: GEMS)

    assert_equal GEMS, whole.gems
    assert_predicate whole, :repository?
  end

  # The Wayland pass of a Linux gate job runs the tests of the gems the
  # run tests, of those its part takes.
  def test_the_script_names_the_gems_of_the_part_among_those_given
    names = FERRO_GEMS.map(&:short_name)
    taken = %w[0/2 1/2].map { |part| run_script(part, *names) }

    assert_equal names.sort, taken.flatten.sort
    assert_empty taken.first & taken.last
    assert_equal [names[1]], run_script("0/2", names[1], names[0])
    assert_empty run_script("1/2", names[1])
  end

  private def run_script(part, *names)
    output, status = Open3.capture2e(RbConfig.ruby, "tasks/gate_part.rb", part, *names, chdir: ROOT)
    assert_predicate status, :success?, output
    output.split
  end
end
