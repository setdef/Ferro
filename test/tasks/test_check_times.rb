# frozen_string_literal: true

require "test_helper"
require "stringio"
require_relative "../../tasks/check_times"

# Tests what a CI job prints of how long its checks took
# (docs/contributors/design/gate.md, "Parts of the gate").
class TestCheckTimes < Minitest::Test
  def setup
    @out = StringIO.new
    seconds = [0, 1.5, 1.5, 64].each
    @clock = -> { seconds.next }
  end

  def test_each_check_s_time_is_printed_in_order_once_all_have_ended
    before = nil
    CheckTimes.print(out: @out, clock: @clock) do |times|
      times.of("compile: url idna") { nil }
      times.of("test:url") { nil }
      before = @out.string.dup
    end

    assert_empty before
    assert_equal "took 1.5 s: compile: url idna\ntook 62.5 s: test:url\n", @out.string
  end

  def test_a_check_s_value_is_its_block_s
    assert_equal 5, CheckTimes.print(out: @out, clock: @clock) { |times| times.of("test:url") { 5 } }
  end

  # The time of the check that failed shows too, and its error goes on.
  def test_a_failed_check_still_has_its_time_printed
    error = assert_raises(RuntimeError) do
      CheckTimes.print(out: @out, clock: @clock) { |times| times.of("test:url") { raise "a test failed" } }
    end

    assert_equal "a test failed", error.message
    assert_equal "took 1.5 s: test:url\n", @out.string
  end
end
