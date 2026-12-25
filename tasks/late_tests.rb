# frozen_string_literal: true

# The wait for a late test that both watchers of a test run do: the watchdog
# thread (tasks/test_watchdog.rb) and its guard process
# (tasks/test_watchdog_guard.rb).
module LateTests
  # Looks every +tick+ seconds until the block, which answers the tests past
  # their limits, answers some. Then looks once more, a tick later, and
  # returns what that look found, which includes a test that started a
  # moment after the first late one.
  def self.await(tick)
    loop do
      sleep tick
      next if yield.empty?

      sleep tick
      return yield
    end
  end
end
