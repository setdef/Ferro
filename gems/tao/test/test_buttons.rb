# frozen_string_literal: true

#--
# SPDX-FileCopyrightText: 2026 setdef <kerrick@setdef.com>
# SPDX-License-Identifier: Apache-2.0
#++

require "test_helper"

# tao's MouseButton and TouchPhase (tao 0.38.0 src/event.rs:878-1003).
class TestButtons < Minitest::Test
  include TaoSuite

  MouseButton = Ferro::Tao::MouseButton
  TouchPhase = Ferro::Tao::TouchPhase

  def test_touch_phases_are_frozen_unit_values
    assert_equal %w[Started Moved Ended Cancelled],
      [TouchPhase::Started, TouchPhase::Moved, TouchPhase::Ended, TouchPhase::Cancelled].map(&:debug)
    assert_same TouchPhase::Moved, TouchPhase.__send__(:from_native, :Moved)
    assert_same TouchPhase::Moved, TouchPhase::Moved.dup
    assert_raises(ArgumentError) { TouchPhase::Moved.clone(freeze: false) }
    assert Ractor.shareable?(TouchPhase::Ended)
    assert_raises(ArgumentError) { TouchPhase.__send__(:from_native, :Held) }
  end

  def test_mouse_buttons_are_three_constants_and_other
    assert_same MouseButton::Left, MouseButton.__send__(:from_native, :Left)
    assert_same MouseButton::Middle, MouseButton.__send__(:from_native, :Middle)
    other = MouseButton.__send__(:from_native, [:Other, 4])

    assert_equal MouseButton::Other.new(4), other
    assert other.eql?(MouseButton::Other.new(4))
    assert_equal 1, { other => 1 }[MouseButton::Other.new(4)]
    refute_equal MouseButton::Other.new(5), other
    assert_equal "Other(4)", other.debug
    assert_equal [4], other.to_a
    assert_kind_of MouseButton, other
    assert_predicate other, :frozen?
    case other
    in MouseButton::Other[number] then assert_equal 4, number
    end
    assert_raises(ArgumentError) { MouseButton.__send__(:from_native, :Back) }
  end

  def test_other_takes_a_u16
    assert_equal [65_535], MouseButton::Other.new(65_535).to_a
    assert_raises(RangeError) { MouseButton::Other.new(65_536) }
    assert_raises(RangeError) { MouseButton::Other.new(-1) }
    error = assert_raises(TypeError) { MouseButton::Other.new(4.0) }
    assert_equal "no implicit conversion of Float into Integer", error.message
  end
end
