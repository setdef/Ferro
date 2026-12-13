# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The handle waits for the person on Windows and in macOS's default build,
# where the waits run on a thread of the gem's; the other builds have no such
# wait, so the file runs on those two and nowhere else.
return unless NotifySuite::PLATFORM == :windows || NotifySuite::NS

# NotificationHandle#wait_for_action, #wait_for_response, and #on_close wait
# for the person on macOS (the default build) and on Windows, as
# notify-rust's waits do, and a Ruby program can end each wait: by Timeout,
# by Thread#kill, and by exiting, as test_handle_action_interrupt.rb has it
# for NotifyRust.handle_action on Linux
# (wait_thread.rs). Each test runs a child Ruby, which test_helper's
# in_child kills if it cannot finish, so a wait that cannot end fails the
# test and does not hang the suite. Nobody acts on the notification, so
# only the interrupt or the exit can end the wait before macOS gives up on
# it, about two seconds on, and on Windows nothing else ends it. Where the
# machine has no desktop session, as on GitHub's Windows runners, Windows ends
# the toast at once, the wait returns of its own accord, and a Timeout has
# nothing to end, so a test that Timeout is to end accepts a wait that
# returned before it fired. A wait that outlives the Timeout still fails
# there, and test_held_wait.rb ends one held on every system.
class TestHandleWaitInterrupt < Minitest::Test
  include NotifySuite

  CALLS = {
    wait_for_action: "handle.wait_for_action { |action| action }",
    wait_for_response: "handle.wait_for_response { |response| response }",
    on_close: "handle.on_close { |reason| reason }",
  }.freeze

  # A Timeout of one second ends the wait sooner than this, which is less
  # than the two seconds after which macOS ends it by itself.
  PROMPTLY = 1.8

  # A Timeout of 1 second, which a wait ended by it outlasts, as in the
  # tests below.
  TIMEOUT = 1

  # A Timeout ended the wait, or the toast ended it first.
  private def assert_ended_by_timeout_or_before(answer, seconds)
    return assert_equal("timed out", answer, "after #{seconds} s") if seconds >= TIMEOUT

    assert_equal "returned", answer, "the wait ended before the Timeout, after #{seconds} s"
  end

  # The script's +wait+ runs on a handle of a notification nobody acts on.
  # A system that cannot show one records why, and the test skips.
  private def waiting(wait)
    <<~RUBY
      begin
        Ferro::NotifyRust::Notification.new.summary("ferro-notify_rust test").action("ok", "OK").timeout(0).show do |handle|
          #{wait}
        end
      rescue Ferro::NotifyRust::Error::Msg => e
        $not_shown = "not shown: " + e.message
      end
    RUBY
  end

  # Runs +script+ in a child, timing it there, and answers what it
  # answered and how many seconds it took.
  private def interrupted(script)
    (answer, seconds, not_shown), = in_child(<<~RUBY)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      answer = begin
        #{script}
      end
      [answer, (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started).round(2), $not_shown]
    RUBY
    skip not_shown if not_shown
    [answer, seconds]
  end

  CALLS.each do |name, wait|
    define_method(:"test_a_timeout_ends_#{name}") do
      answer, seconds = interrupted(<<~RUBY)
        require "timeout"
        begin
          Timeout.timeout(#{TIMEOUT}) { #{waiting(wait)} }
          "returned"
        rescue Timeout::Error
          "timed out"
        end
      RUBY

      assert_ended_by_timeout_or_before answer, seconds
      assert_operator seconds, :<, PROMPTLY, "the wait ended only by itself"
    end

    define_method(:"test_a_timeout_ends_#{name}_in_a_thread") do
      answer, seconds = interrupted(<<~RUBY)
        require "timeout"
        waiting = Thread.new do
          Timeout.timeout(#{TIMEOUT}) { #{waiting(wait)} }
          "returned"
        rescue Timeout::Error
          "timed out"
        end
        waiting.join(8) ? waiting.value : "waiting"
      RUBY

      assert_ended_by_timeout_or_before answer, seconds
    end

    define_method(:"test_thread_kill_ends_a_thread_waiting_in_#{name}") do
      answer, seconds = interrupted(<<~RUBY)
        waiting = Thread.new { #{waiting(wait)} }
        sleep 0.5
        waiting.kill
        waiting.join(5) ? "ended" : "waiting"
      RUBY

      assert_equal "ended", answer, "after #{seconds} s"
    end

    define_method(:"test_exit_ends_a_thread_waiting_in_#{name}") do
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      answer, = interrupted(<<~RUBY)
        Thread.new { #{waiting(wait)} }
        sleep 0.5
        "main finished"
      RUBY
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      assert_equal "main finished", answer
      assert_operator seconds, :<, 15, "the child took #{seconds.round(1)} s to exit"
    end
  end
end
