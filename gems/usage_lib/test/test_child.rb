# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 Kerrick Long <me@kerricklong.com>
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
end
