# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: MIT OR Apache-2.0
#++

require "test_helper"

# The child Ruby that in_child starts: what it answers reaches the parent as
# JSON.
class TestChild < Minitest::Test
  include UsageSuite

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
  # child leaves running holds the pipe open past the child's end and
  # makes that certain, where it is otherwise a race.
  def test_a_child_leaves_no_reader_thread_to_report_a_closed_stream
    _out, err = capture_io do
      in_child("spawn(RbConfig.ruby, '--disable-gems', '-e', 'sleep 0.3', out: File::NULL)\n1")
      sleep 0.05
    end

    assert_empty err
  end
end
