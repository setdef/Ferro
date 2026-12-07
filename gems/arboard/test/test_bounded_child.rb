# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "rbconfig"

# A child that outlives its limit ends, and the failure says what it was
# doing, so a hang the test watchdog cannot see into still has a cause to read.
class TestBoundedChild < Minitest::Test
  # Under `bundle exec` a Ruby child loads bundler/setup first, which takes half
  # a second on an idle machine and longer beside the option sets' builds, past
  # the two seconds these children get. They run only core Ruby, so they start
  # without it.
  RUBY_ALONE = { "RUBYOPT" => "--disable-gems" }.freeze

  def test_a_child_that_finishes_gives_its_status_and_output
    status, output = BoundedChild.run(RUBY_ALONE, RbConfig.ruby, "-e", "puts :done", limit: 30)

    assert_predicate status, :success?
    assert_equal "done\n", output
  end

  def test_a_child_that_outlives_its_limit_is_ended_and_reported
    pid = nil
    status, output = BoundedChild.run(RUBY_ALONE, RbConfig.ruby, "-e", "puts defined?(Bundler).inspect; $stdout.flush; sleep",
      limit: 2) do |child|
      pid = child
    end

    assert_nil status
    assert_includes output, "nil\n"
    assert_includes output, "did not finish within 2 s"
    assert_raises(Errno::ESRCH) { Process.kill(0, pid) } unless Gem.win_platform?
  end

  # The state letter is the scheduler's at that instant (a loaded machine
  # may still be starting the child, which then runs), so the test asks
  # for a state, not for a sleeping one.
  def test_the_report_names_each_thread_of_a_child_on_linux
    skip "reads /proc" unless RUBY_PLATFORM.include?("linux")

    pid = nil
    _status, output = BoundedChild.run(RUBY_ALONE, RbConfig.ruby, "-e", "Thread.new { sleep }; sleep", limit: 2) do |child|
      pid = child
    end

    threads = output.lines.grep(/^thread \d+ /)
    ids = threads.map { |line| line[/^thread (\d+) /, 1].to_i }

    assert_operator threads.size, :>=, 2, output
    assert_equal threads.size, ids.uniq.size, output
    assert_includes ids, pid, output
    threads.each do |line|
      assert_match(/ state=[A-Za-z] wchan=\S+ syscall=/, line)
    end
  end

  def test_the_report_holds_rubys_own_account_of_a_child_on_linux
    skip "Ruby's crash report is read on Linux only" unless RUBY_PLATFORM.include?("linux")

    _status, output = BoundedChild.run(RUBY_ALONE, RbConfig.ruby, "-e", "sleep", limit: 2)

    assert_includes output, "[BUG] Segmentation fault"
  end
end
