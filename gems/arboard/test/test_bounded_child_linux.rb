# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"
require "bounded_child"
require "rbconfig"

# The report reads /proc and takes Ruby's crash report, which only Linux has
# (BoundedChild.end_child), so the file runs there and nowhere else.
return unless RUBY_PLATFORM.include?("linux")

class TestBoundedChildOnLinux < Minitest::Test
  # The state letter is the scheduler's at that instant (a loaded machine
  # may still be starting the child, which then runs), so the test asks
  # for a state, not for a sleeping one.
  def test_the_report_names_each_thread_of_a_child_on_linux
    pid = nil
    _status, output = BoundedChild.run(BoundedChild::RUBY_ALONE, RbConfig.ruby, "-e", "Thread.new { sleep }; sleep", limit: 2) do |child|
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
    _status, output = BoundedChild.run(BoundedChild::RUBY_ALONE, RbConfig.ruby, "-e", "sleep", limit: 2)

    assert_includes output, "[BUG] Segmentation fault"
  end
end
