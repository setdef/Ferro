# frozen_string_literal: true

require "test_helper"
require_relative "../../tasks/late_tests"

# Tests the wait that ends a test run, on looks the test scripts, so that no
# look depends on how long a test takes.
class TestLateTests < Minitest::Test
  # A test can finish in the tick between the look that saw it late and the
  # next. A run ended then would fail without naming a test.
  def test_the_wait_goes_on_when_every_test_seen_late_has_finished_a_tick_later
    looks = [[], ["test_a"], [], ["test_b"], ["test_b", "test_c"]]

    assert_equal ["test_b", "test_c"], LateTests.await(0) { looks.shift }
  end
end
