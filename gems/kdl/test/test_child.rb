# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# The child Ruby that in_child starts. Ruby on Windows expands the braces
# of each command-line argument before it runs anything, so a program
# given as <tt>-e</tt> that holds comma-separated braces never starts
# (Ruby v4.0.10 <tt>win32/win32.c:1597-1615</tt>, <tt>dir.c:3194-3250</tt>),
# and what the child answers reaches the parent as JSON.
class TestChild < Minitest::Test
  include KdlSuite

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

  # A child that hangs is ended at its deadline, and its test fails.
  def test_a_child_that_outlives_its_deadline_is_ended
    error = assert_raises(RuntimeError) { in_child("sleep", deadline: 1) }

    assert_equal "the child Ruby did not finish within 1 s", error.message
  end
end
