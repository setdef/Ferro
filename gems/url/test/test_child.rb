# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The child Ruby that in_child starts. Ruby on Windows expands the braces
# of each command-line argument before it runs anything, so a program
# given as <tt>-e</tt> that holds comma-separated braces never starts
# (Ruby v4.0.10 <tt>win32/win32.c:1597-1615</tt>, <tt>dir.c:3194-3250</tt>),
# and what the child answers reaches the parent as JSON.
class TestChild < Minitest::Test
  include UrlSuite

  # Twenty-four brace pairs expand into sixteen million patterns.
  def test_a_child_runs_a_script_that_holds_braces
    braces = "{a,b}" * 24

    assert_equal braces.size, in_child("'#{braces}'.size")
  end

  # The child answers in JSON, so the parent loads no object from what
  # another process wrote (CONTRIBUTING.md, "Security"): an object comes
  # back as the String it prints as, where Marshal would have made one.
  def test_a_child_answers_in_json_that_loads_no_object
    value = in_child("Object.new")

    assert_instance_of String, value
    assert_match(/\A\#<Object:0x\h+>\z/, value)
  end

  # A reader thread still in a pipe when in_child's block ends has the
  # pipe closed under it, and Ruby reports its IOError on standard error
  # as the thread dies, between the dots of a passing run. A process the
  # child leaves running holds the pipe open past the child's own end and
  # makes that certain, where it is otherwise a race.
  def test_a_child_leaves_no_reader_thread_to_report_a_closed_stream
    _out, err = capture_io do
      in_child("spawn(RbConfig.ruby, '-e', 'sleep 0.3', out: File::NULL)\n1")
      sleep 0.05
    end

    assert_empty err
  end

  # What a failed child printed reaches the test, on whichever pipe the
  # parent reads last.
  def test_a_failed_child_reports_what_it_printed
    error = assert_raises(RuntimeError) { in_child("warn 'on stderr'; exit 3") }

    assert_includes error.message, "on stderr"
  end
end
