# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"
require_relative "../../tasks/gate_part"

# Tests how one of CI's gate jobs finds its part of the gate
# (docs/contributors/design/gate.md, "Parts of the gate").
class TestGatePart < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  # A gem whose name is a capital only holds a crate's library.
  FakeGem = Data.define(:short_name) do
    def library_only?
      short_name.match?(/[A-Z]/)
    end
  end

  GEMS = %w[a b c d e].map { |name| FakeGem.new(name) }

  def test_the_parts_deal_the_repository_and_then_each_gem_in_turn
    parts = %w[0/3 1/3 2/3].map { |text| GatePart.new(text, gems: GEMS) }

    assert_equal [%w[c], %w[a d], %w[b e]], parts.map { |part| part.gems.map(&:short_name) }
    assert_equal [true, false, false], parts.map(&:repository?)
  end

  # The gems that only hold a library come after the others in the deal,
  # wherever they are among the gems, so no part gets more of the longer
  # ones than another, and adding a library moves no other kind of gem.
  def test_the_parts_deal_the_gems_that_only_hold_a_library_last
    names = lambda do |all|
      gems = all.map { |name| FakeGem.new(name) }
      %w[0/3 1/3 2/3].map { |text| GatePart.new(text, gems:).gems.map(&:short_name) }
    end

    assert_equal [%w[X c], %w[a Y d], %w[b Z e]], names.call(%w[X a Y b Z c d e])
    assert_equal names.call(%w[X a Y b Z c d e]).map { |part| part.grep(/[a-z]/) },
      names.call(%w[W X a Y b Z c d V e]).map { |part| part.grep(/[a-z]/) }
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
    # Which part takes a gem moves as gems are added.
    parts = [0, 1].partition { |part| taken[part].include?("rb_sys") }.flatten.map { |part| "#{part}/2" }
    others = taken.find { |part| !part.include?("rb_sys") }
    assert_equal ["rb_sys"], run_script(parts.first, "rb_sys", others.first)
    assert_empty run_script(parts.last, "rb_sys")
  end

  private def run_script(part, *names)
    output, status = Open3.capture2e(RbConfig.ruby, "tasks/gate_part.rb", part, *names, chdir: ROOT)
    assert_predicate status, :success?, output
    output.split
  end
end
